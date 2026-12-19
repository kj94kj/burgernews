Set-StrictMode -Version Latest

# Health of the daily run: which step failed, a sudden drop in the number of collected menus,
# and one Telegram message about it to the owner's chat only. Subscribers never get these.
# Nothing here throws into the daily run; a problem with the alert itself is returned as a status.

$script:StepLabels = @{
    McDonalds = '맥도날드 수집'; BurgerKing = '버거킹 수집'; Lotteria = '롯데리아 수집'
    Subscription = '구독 처리'; MenuAlert = '신메뉴 알림'; Comparison = '가격·중량 수집'
    PriceAlert = '가격 알림'; Content = '메뉴 설명 저장'; Report = '보고서 생성'
    Site = '웹 업로드'; Script = '실행 전체'
}
$script:BrandLabels = @{ McDonalds = '맥도날드'; BurgerKing = '버거킹'; Lotteria = '롯데리아' }

function Read-RunHealthState {
    param([Parameter(Mandatory = $true)][string]$StateDirectory)

    $state = @{ AlertDate = ''; Alerted = @(); Counts = @{} }
    $path = Join-Path $StateDirectory 'run-health.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $state }
    try {
        $saved = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $saved.PSObject.Properties['alertDate']) { $state.AlertDate = [string]$saved.alertDate }
        if ($null -ne $saved.PSObject.Properties['alerted']) { $state.Alerted = @($saved.alerted | ForEach-Object { [string]$_ }) }
        if ($null -ne $saved.PSObject.Properties['counts'] -and $null -ne $saved.counts) {
            foreach ($property in $saved.counts.PSObject.Properties) {
                $dropSince = ''
                if ($null -ne $property.Value.PSObject.Properties['dropSince']) { $dropSince = [string]$property.Value.dropSince }
                $state.Counts[$property.Name] = @{ Count = [int]$property.Value.count; DropSince = $dropSince }
            }
        }
    }
    catch {
        # An unreadable file only costs the saved baseline and today's duplicate check.
        $state = @{ AlertDate = ''; Alerted = @(); Counts = @{} }
    }
    return $state
}

function Write-RunHealthState {
    param([Parameter(Mandatory = $true)][string]$StateDirectory, [Parameter(Mandatory = $true)][hashtable]$State)

    $counts = [ordered]@{}
    foreach ($brand in @($State.Counts.Keys | Sort-Object)) {
        $counts[$brand] = [ordered]@{ count = [int]$State.Counts[$brand].Count; dropSince = [string]$State.Counts[$brand].DropSince }
    }
    $json = [ordered]@{ alertDate = [string]$State.AlertDate; alerted = @($State.Alerted); counts = $counts } |
        ConvertTo-Json -Depth 5
    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    $path = Join-Path $StateDirectory 'run-health.json'
    $temporaryPath = '{0}.{1}.tmp' -f $path, ([guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($temporaryPath, $json, [Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath $temporaryPath -Destination $path -Force
    Remove-Item -LiteralPath $temporaryPath -Force
}

function Get-MenuRowCount {
    # Menu rows in a collected CSV, or $null when the file cannot be read.
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return @(Import-Csv -LiteralPath $Path -Encoding UTF8).Count } catch { return $null }
}

function Get-CollectorFailureDetail {
    # The collectors report the reason (for example an HTTP status) on their console, not in the exit code.
    param([AllowNull()][AllowEmptyCollection()][object[]]$ConsoleLines)

    $lines = @($ConsoleLines | Where-Object { $null -ne $_ } | ForEach-Object { $_.ToString().TrimEnd() } |
        Where-Object { $_ -and $_ -notmatch '^\s+(at |\.\.\. \d+ more)' })
    if ($lines.Count -eq 0) { return '' }
    $found = @($lines | Where-Object { $_ -match '^(SEVERE|ERROR|WARNING: .*(fail|실패)|Exception in thread|Caused by)' -or $_ -match 'Exception:' })
    $line = if ($found.Count -gt 0) { $found[0] } else { $lines[-1] }
    $line = $line -replace '^Exception in thread "[^"]*"\s*', '' -replace '^(SEVERE|ERROR):\s*', ''
    if ($line.Length -gt 200) { $line = $line.Substring(0, 200) + '...' }
    return $line.Trim()
}

function Test-MenuCountDrop {
    # Compares today's menu count with the last normal count. Half or less counts as a drop even
    # though the collector reported success, which is what a changed site layout looks like.
    # The baseline is kept while the drop lasts, so the warning repeats daily until the count
    # recovers; after AcceptAfterDays the smaller count is taken as the new normal.
    param(
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [Parameter(Mandatory = $true)][string]$Brand,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$PreviousPath,
        [datetime]$Now = (Get-Date),
        [ValidateRange(1, 365)][int]$AcceptAfterDays = 7
    )

    $result = [pscustomobject]@{ Dropped = $false; Baseline = $null; Current = $null; Message = '' }
    try {
        $current = Get-MenuRowCount -Path $Path
        if ($null -eq $current) { return $result }
        $result.Current = $current
        $state = Read-RunHealthState -StateDirectory $StateDirectory
        $entry = if ($state.Counts.ContainsKey($Brand)) { $state.Counts[$Brand] } else { $null }
        $baseline = if ($null -ne $entry) { [int]$entry.Count } else { Get-MenuRowCount -Path $PreviousPath }
        $result.Baseline = $baseline
        $today = $Now.ToString('yyyy-MM-dd')
        $newEntry = @{ Count = $current; DropSince = '' }
        if ($null -ne $baseline -and $baseline -gt 0 -and ($current * 2) -le $baseline) {
            $since = $today
            if ($null -ne $entry -and $entry.DropSince) { $since = [string]$entry.DropSince }
            $sinceDate = [datetime]::MinValue
            $parsed = [datetime]::TryParseExact($since, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::None, [ref]$sinceDate)
            if (-not $parsed) { $since = $today; $sinceDate = $Now.Date }
            if (($Now.Date - $sinceDate).Days -lt $AcceptAfterDays) {
                $newEntry = @{ Count = $baseline; DropSince = $since }
                $label = if ($script:BrandLabels.ContainsKey($Brand)) { $script:BrandLabels[$Brand] } else { $Brand }
                $result.Dropped = $true
                $result.Message = '{0} 메뉴 수가 {1}개에서 {2}개로 줄었습니다. 사이트 구조가 바뀌었는지 확인해 주세요.' -f $label, $baseline, $current
            }
        }
        $state.Counts[$Brand] = $newEntry
        Write-RunHealthState -StateDirectory $StateDirectory -State $state
    }
    catch {
        $result.Dropped = $false
        $result.Message = ''
    }
    return $result
}

function New-RunIssue {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Failure', 'Warning')][string]$Kind,
        [Parameter(Mandatory = $true)][string]$Step,
        [string]$Detail
    )
    return [pscustomobject]@{ Kind = $Kind; Step = $Step; Detail = [string]$Detail }
}

function Format-RunIssue {
    param([Parameter(Mandatory = $true)][object]$Issue, [string]$ProjectRoot, [string[]]$Secrets = @())

    $detail = [string]$Issue.Detail
    foreach ($secret in @($Secrets)) {
        if (-not [string]::IsNullOrWhiteSpace($secret) -and $secret.Length -ge 6) { $detail = $detail.Replace($secret, '***') }
    }
    $detail = $detail -replace 'bot\d+:[A-Za-z0-9_-]+', 'bot***'
    if (-not [string]::IsNullOrWhiteSpace($ProjectRoot)) { $detail = $detail.Replace($ProjectRoot.TrimEnd('\', '/'), '.') }
    # "X collector exited with code 1: reason" reads better as just the reason.
    $detail = $detail -replace '^\w+ collector exited with code \d+: (?=\S)', ''
    $detail = ($detail -replace '\s+', ' ').Trim()
    if ($detail.Length -gt 300) { $detail = $detail.Substring(0, 300) + '...' }
    if ($Issue.Kind -eq 'Warning') { return '경고: ' + $detail }
    $label = if ($script:StepLabels.ContainsKey([string]$Issue.Step)) { $script:StepLabels[[string]$Issue.Step] } else { [string]$Issue.Step }
    if (-not $detail) { return "$label 실패" }
    return "$label 실패: $detail"
}

function Send-RunHealthAlert {
    # Sends the issues not yet reported today to the owner's chat. The same step is reported
    # once per day; it is only recorded as reported after Telegram accepted the message.
    param(
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [AllowEmptyCollection()][object[]]$Issues = @(),
        [datetime]$Now = (Get-Date),
        [string]$BotToken,
        [string]$ChatId,
        [string]$ProjectRoot,
        [string[]]$Secrets = @(),
        [string]$ApiBaseUrl = 'https://api.telegram.org',
        [scriptblock]$Sender
    )

    $result = [pscustomobject]@{ Status = 'NoIssues'; SentCount = 0; SkippedCount = 0; Message = '' }
    try {
        $issues = @($Issues | Where-Object { $null -ne $_ })
        if ($issues.Count -eq 0) { return $result }
        $state = Read-RunHealthState -StateDirectory $StateDirectory
        $today = $Now.ToString('yyyy-MM-dd')
        if ($state.AlertDate -ne $today) { $state.AlertDate = $today; $state.Alerted = @() }

        $new = @()
        $keys = @()
        foreach ($issue in $issues) {
            $key = '{0}|{1}' -f $issue.Kind, $issue.Step
            if ($key -in $state.Alerted -or $key -in $keys) { continue }
            $keys += $key
            $new += $issue
        }
        $result.SkippedCount = $issues.Count - $new.Count
        if ($new.Count -eq 0) { $result.Status = 'AlreadySentToday'; return $result }

        $lines = @('[버거뉴스] 오늘 실행에 문제가 있습니다 ({0})' -f $Now.ToString('MM\/dd HH:mm'))
        foreach ($issue in $new) {
            $lines += '- ' + (Format-RunIssue -Issue $issue -ProjectRoot $ProjectRoot -Secrets (@($Secrets) + @($BotToken)))
        }
        $message = $lines -join "`n"
        if ($message.Length -gt 3500) { $message = $message.Substring(0, 3500) + '...' }
        $result.Message = $message

        if ($null -ne $Sender) {
            & $Sender $message
        }
        else {
            if ([string]::IsNullOrWhiteSpace($BotToken) -or [string]::IsNullOrWhiteSpace($ChatId)) {
                $result.Status = 'NotConfigured'
                return $result
            }
            $uri = '{0}/bot{1}/sendMessage' -f $ApiBaseUrl.TrimEnd('/'), $BotToken
            $response = Invoke-RestMethod -Method Post -Uri $uri -TimeoutSec 20 -ErrorAction Stop -Body @{
                chat_id = $ChatId; text = $message; disable_web_page_preview = 'true'
            }
            if ($null -ne $response -and $null -ne $response.PSObject.Properties['ok'] -and -not $response.ok) {
                throw 'unsuccessful response'
            }
        }
        $state.Alerted = @($state.Alerted) + $keys
        Write-RunHealthState -StateDirectory $StateDirectory -State $state
        $result.Status = 'Sent'
        $result.SentCount = $new.Count
    }
    catch {
        # The exception text can carry the request address, which contains the bot token.
        $result.Status = 'SendFailed'
    }
    return $result
}

Export-ModuleMember -Function Get-MenuRowCount, Get-CollectorFailureDetail, Test-MenuCountDrop, New-RunIssue,
    Format-RunIssue, Send-RunHealthAlert, Read-RunHealthState
