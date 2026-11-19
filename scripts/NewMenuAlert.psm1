Set-StrictMode -Version Latest

function ConvertFrom-Utf8Literal {
    param([Parameter(Mandatory = $true)][string]$Base64)

    return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Base64))
}

function ConvertTo-MenuKey {
    param([Parameter(Mandatory = $true)][string]$Name)

    $normalized = $Name.Normalize([Text.NormalizationForm]::FormKC).Trim()
    $normalized = [regex]::Replace($normalized, '\s+', ' ')
    return $normalized.ToLowerInvariant()
}

function ConvertFrom-MenuDate {
    param(
        [AllowNull()][AllowEmptyString()][string]$Value,
        [ValidateSet('McDonalds', 'BurgerKing')][string]$Brand
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $null
    }

    $parsed = [datetime]::MinValue
    $culture = [Globalization.CultureInfo]::InvariantCulture
    if ($Brand -eq 'BurgerKing') {
        if ([datetime]::TryParseExact(
                $Value.Trim(),
                'yyyy-MM-dd',
                $culture,
                [Globalization.DateTimeStyles]::None,
                [ref]$parsed)) {
            return $parsed
        }
        return $null
    }

    $match = [regex]::Match(
        $Value.Trim(),
        '^(?<year>\d{4})\.(?<month>[A-Za-z]+)\.(?<day>\d{1,2})(?:st|nd|rd|th)\s+(?<time>\d{1,2}:\d{2})$'
    )
    if (-not $match.Success) {
        return $null
    }

    $withoutOrdinal = '{0}.{1}.{2} {3}' -f `
        $match.Groups['year'].Value,
        $match.Groups['month'].Value,
        $match.Groups['day'].Value,
        $match.Groups['time'].Value

    if ([datetime]::TryParseExact(
            $withoutOrdinal,
            'yyyy.MMMM.d H:mm',
            $culture,
            [Globalization.DateTimeStyles]::None,
            [ref]$parsed)) {
        return $parsed
    }
    return $null
}

function Get-MenuItemsFromCsv {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]
        [ValidateSet('McDonalds', 'BurgerKing')][string]$Brand
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Menu CSV was not found: $Path"
    }

    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
    $byKey = @{}
    foreach ($row in $rows) {
        if ($Brand -eq 'McDonalds') {
            $nameColumn = ConvertFrom-Utf8Literal '66mU64m0IOydtOumhA=='
            $name = [string]$row.$nameColumn
            $releaseDate = ConvertFrom-MenuDate -Value ([string]$row.openTimeStart) -Brand $Brand
        }
        else {
            $name = [string]$row.menuNm
            $releaseDate = ConvertFrom-MenuDate -Value ([string]$row.imageDate) -Brand $Brand
        }

        if ([string]::IsNullOrWhiteSpace($name)) {
            continue
        }

        $name = [regex]::Replace($name.Trim(), '\s+', ' ')
        $key = ConvertTo-MenuKey -Name $name
        if (-not $byKey.ContainsKey($key)) {
            $byKey[$key] = [pscustomobject]@{
                Brand       = $Brand
                Key         = $key
                Name        = $name
                ReleaseDate = $releaseDate
            }
        }
        elseif ($null -ne $releaseDate) {
            $existingDate = $byKey[$key].ReleaseDate
            if ($null -eq $existingDate -or $releaseDate -gt $existingDate) {
                $byKey[$key].ReleaseDate = $releaseDate
            }
        }
    }

    if ($byKey.Count -eq 0) {
        throw "Menu CSV contains no usable menu names: $Path"
    }

    return @($byKey.Values | Sort-Object Name)
}

function Import-CsvState {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return @()
    }
    return @(Import-Csv -LiteralPath $Path -Encoding UTF8)
}

function Write-CsvState {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowEmptyCollection()][object[]]$Rows
    )

    $temporaryPath = '{0}.{1}.tmp' -f $Path, ([guid]::NewGuid().ToString('N'))
    if ($null -eq $Rows -or $Rows.Count -eq 0) {
        Set-Content -LiteralPath $temporaryPath -Value '' -Encoding UTF8
    }
    else {
        $Rows | Export-Csv -LiteralPath $temporaryPath -NoTypeInformation -Encoding UTF8
    }
    Copy-Item -LiteralPath $temporaryPath -Destination $Path -Force
    Remove-Item -LiteralPath $temporaryPath -Force
}

function Read-AlertMetadata {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{ lastNotificationDate = $null }
    }

    $content = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($content)) {
        return [pscustomobject]@{ lastNotificationDate = $null }
    }
    return ($content | ConvertFrom-Json)
}

function Write-AlertMetadata {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowNull()][string]$LastNotificationDate
    )

    $temporaryPath = '{0}.{1}.tmp' -f $Path, ([guid]::NewGuid().ToString('N'))
    [pscustomobject]@{
        lastNotificationDate = $LastNotificationDate
    } | ConvertTo-Json | Set-Content -LiteralPath $temporaryPath -Encoding UTF8
    Copy-Item -LiteralPath $temporaryPath -Destination $Path -Force
    Remove-Item -LiteralPath $temporaryPath -Force
}

function Format-NewMenuMessage {
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][datetime]$Now
    )

    $labels = @{
        McDonalds = ConvertFrom-Utf8Literal '66el64+E64Kg65Oc'
        BurgerKing = ConvertFrom-Utf8Literal '67KE6rGw7YK5'
    }
    $lines = [Collections.Generic.List[string]]::new()
    $title = ConvertFrom-Utf8Literal '8J+NlCDrsoTqsbDribTsiqQg7Iug66mU64m0IOyVjOumvCAoezB9KQ=='
    $countLine = ConvertFrom-Utf8Literal '7IOI66GcIO2ZleyduO2VnCDrqZTribQgezB96rCc'
    $releaseLabel = ConvertFrom-Utf8Literal '7Lac7Iuc7J28'
    $omittedLine = ConvertFrom-Utf8Literal '7Jm4IHswfeqwnCAo66mU7Iuc7KeAIOq4uOydtCDsoJztlZzsnLzroZwg7IOd6561KQ=='
    $bullet = [char]0x2022
    $lines.Add(($title -f $Now.ToString('yyyy-MM-dd')))
    $lines.Add(($countLine -f $Items.Count))

    foreach ($brand in @('McDonalds', 'BurgerKing')) {
        $brandItems = @($Items | Where-Object { $_.Brand -eq $brand } | Sort-Object Name)
        if ($brandItems.Count -eq 0) {
            continue
        }
        $lines.Add('')
        $lines.Add(('[{0}]' -f $labels[$brand]))
        foreach ($item in $brandItems) {
            $suffix = ''
            if (-not [string]::IsNullOrWhiteSpace([string]$item.ReleaseDate)) {
                $suffix = ' ({0} {1})' -f $releaseLabel, ([datetime]$item.ReleaseDate).ToString('yyyy-MM-dd')
            }
            $candidateLine = '{0} {1}{2}' -f $bullet, $item.Name, $suffix
            $currentLength = (($lines -join "`n").Length + $candidateLine.Length + 1)
            if ($currentLength -gt 3800) {
                $remaining = $Items.Count - (@($lines | Where-Object { $_.StartsWith([string]$bullet) }).Count)
                $lines.Add(('{0} {1}' -f $bullet, ($omittedLine -f $remaining)))
                return ($lines -join "`n")
            }
            $lines.Add($candidateLine)
        }
    }
    return ($lines -join "`n")
}

function Send-TelegramMessage {
    param(
        [Parameter(Mandatory = $true)][string]$BotToken,
        [Parameter(Mandatory = $true)][string]$ChatId,
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$ApiBaseUrl = 'https://api.telegram.org'
    )

    $uri = '{0}/bot{1}/sendMessage' -f $ApiBaseUrl.TrimEnd('/'), $BotToken
    try {
        $response = Invoke-RestMethod -Method Post -Uri $uri -Body @{
            chat_id                  = $ChatId
            text                     = $Message
            disable_web_page_preview = 'true'
        } -ErrorAction Stop
        if ($null -ne $response.ok -and -not $response.ok) {
            throw 'Telegram returned an unsuccessful response.'
        }
    }
    catch {
        $status = $null
        if ($null -ne $_.Exception.Response) {
            $status = [string]$_.Exception.Response.StatusCode
        }
        if ([string]::IsNullOrWhiteSpace($status)) {
            throw 'Telegram sendMessage request failed (credentials hidden).'
        }
        throw "Telegram sendMessage request failed with HTTP status $status (credentials hidden)."
    }
}

function Invoke-NewMenuAlert {
    [CmdletBinding()]
    param(
        [string]$McDonaldsCsv,
        [string]$BurgerKingCsv,
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [ValidateRange(1, 365)][int]$RecentDays = 45,
        [ValidateRange(0, 30)][int]$FutureToleranceDays = 7,
        [datetime]$Now = (Get-Date),
        [string]$TelegramBotToken = $env:TELEGRAM_BOT_TOKEN,
        [string]$TelegramChatId = $env:TELEGRAM_CHAT_ID,
        [string]$TelegramApiBaseUrl = 'https://api.telegram.org',
        [switch]$NotifyExistingRecent,
        [switch]$SkipTelegram,
        [switch]$DoNotReadUserEnvironment
    )

    if ([string]::IsNullOrWhiteSpace($McDonaldsCsv) -and
        [string]::IsNullOrWhiteSpace($BurgerKingCsv)) {
        throw 'At least one menu CSV path is required.'
    }

    if (-not $DoNotReadUserEnvironment -and [string]::IsNullOrWhiteSpace($TelegramBotToken)) {
        $TelegramBotToken = [Environment]::GetEnvironmentVariable('TELEGRAM_BOT_TOKEN', 'User')
    }
    if (-not $DoNotReadUserEnvironment -and [string]::IsNullOrWhiteSpace($TelegramChatId)) {
        $TelegramChatId = [Environment]::GetEnvironmentVariable('TELEGRAM_CHAT_ID', 'User')
    }

    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    $lockPath = Join-Path $StateDirectory 'new-menu-alert.lock'
    try {
        $lock = [IO.File]::Open(
            $lockPath,
            [IO.FileMode]::OpenOrCreate,
            [IO.FileAccess]::ReadWrite,
            [IO.FileShare]::None
        )
    }
    catch {
        throw 'Another new-menu alert process is already running.'
    }

    try {
        $knownPath = Join-Path $StateDirectory 'known-menus.csv'
        $pendingPath = Join-Path $StateDirectory 'pending-new-menus.csv'
        $metadataPath = Join-Path $StateDirectory 'notification.json'
        $knownRows = @(Import-CsvState -Path $knownPath)
        $pendingRows = @(Import-CsvState -Path $pendingPath)
        $metadata = Read-AlertMetadata -Path $metadataPath

        $knownById = @{}
        foreach ($row in $knownRows) {
            $knownById['{0}|{1}' -f $row.Brand, $row.Key] = $row
        }
        $pendingById = @{}
        foreach ($row in $pendingRows) {
            $pendingById['{0}|{1}' -f $row.Brand, $row.Key] = $row
        }

        $sources = [Collections.Generic.List[object]]::new()
        if (-not [string]::IsNullOrWhiteSpace($McDonaldsCsv)) {
            $sources.Add([pscustomobject]@{ Brand = 'McDonalds'; Path = $McDonaldsCsv })
        }
        if (-not [string]::IsNullOrWhiteSpace($BurgerKingCsv)) {
            $sources.Add([pscustomobject]@{ Brand = 'BurgerKing'; Path = $BurgerKingCsv })
        }

        $newCandidateCount = 0
        foreach ($source in $sources) {
            $brandWasKnown = @($knownRows | Where-Object { $_.Brand -eq $source.Brand }).Count -gt 0
            $items = @(Get-MenuItemsFromCsv -Path $source.Path -Brand $source.Brand)
            foreach ($item in $items) {
                $id = '{0}|{1}' -f $item.Brand, $item.Key
                $releaseText = if ($null -eq $item.ReleaseDate) { '' } else { $item.ReleaseDate.ToString('o') }
                if ($knownById.ContainsKey($id)) {
                    $known = $knownById[$id]
                    $known.Name = $item.Name
                    $known.LastSeen = $Now.ToString('o')
                    if (-not [string]::IsNullOrWhiteSpace($releaseText)) {
                        $known.ReleaseDate = $releaseText
                    }
                    continue
                }

                $known = [pscustomobject]@{
                    Brand       = $item.Brand
                    Key         = $item.Key
                    Name        = $item.Name
                    FirstSeen   = $Now.ToString('o')
                    LastSeen    = $Now.ToString('o')
                    ReleaseDate = $releaseText
                }
                $knownById[$id] = $known

                $shouldEvaluate = $brandWasKnown -or $NotifyExistingRecent
                $isRecent = $null -eq $item.ReleaseDate -or (
                    $item.ReleaseDate.Date -ge $Now.Date.AddDays(-$RecentDays) -and
                    $item.ReleaseDate.Date -le $Now.Date.AddDays($FutureToleranceDays)
                )
                if ($shouldEvaluate -and $isRecent -and -not $pendingById.ContainsKey($id)) {
                    $pendingById[$id] = [pscustomobject]@{
                        Brand       = $item.Brand
                        Key         = $item.Key
                        Name        = $item.Name
                        ReleaseDate = $releaseText
                        DiscoveredAt = $Now.ToString('o')
                    }
                    $newCandidateCount++
                }
            }
        }

        $knownOutput = @($knownById.Values | Sort-Object Brand, Key)
        $pendingOutput = @($pendingById.Values | Sort-Object Brand, Key)
        Write-CsvState -Path $knownPath -Rows $knownOutput
        Write-CsvState -Path $pendingPath -Rows $pendingOutput

        $today = $Now.ToString('yyyy-MM-dd')
        if ($pendingOutput.Count -eq 0) {
            return [pscustomobject]@{
                Status = 'NoNewMenus'
                NewCandidateCount = $newCandidateCount
                PendingCount = 0
                Sent = $false
                Message = ''
            }
        }
        if ([string]$metadata.lastNotificationDate -eq $today) {
            return [pscustomobject]@{
                Status = 'DeferredUntilNextDay'
                NewCandidateCount = $newCandidateCount
                PendingCount = $pendingOutput.Count
                Sent = $false
                Message = ''
            }
        }

        $message = Format-NewMenuMessage -Items $pendingOutput -Now $Now
        if (-not $SkipTelegram) {
            if ([string]::IsNullOrWhiteSpace($TelegramBotToken)) {
                throw 'TELEGRAM_BOT_TOKEN is not configured. Pending menus were kept for retry.'
            }
            if ([string]::IsNullOrWhiteSpace($TelegramChatId)) {
                throw 'TELEGRAM_CHAT_ID is not configured. Pending menus were kept for retry.'
            }
            Send-TelegramMessage `
                -BotToken $TelegramBotToken `
                -ChatId $TelegramChatId `
                -Message $message `
                -ApiBaseUrl $TelegramApiBaseUrl
        }

        Write-CsvState -Path $pendingPath -Rows @()
        Write-AlertMetadata -Path $metadataPath -LastNotificationDate $today
        return [pscustomobject]@{
            Status = if ($SkipTelegram) { 'Simulated' } else { 'Sent' }
            NewCandidateCount = $newCandidateCount
            PendingCount = 0
            Sent = $true
            Message = $message
        }
    }
    finally {
        if ($null -ne $lock) {
            $lock.Dispose()
        }
    }
}

Export-ModuleMember -Function Invoke-NewMenuAlert
