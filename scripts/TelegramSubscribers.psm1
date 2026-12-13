Set-StrictMode -Version Latest

# Subscribers are people who sent /start to the bot. Only the chat id is stored.
# The bot token never appears in a returned value, a thrown message, or a state file.

$script:SubscriberColumns = @('ChatId', 'Status', 'SubscribedAt', 'ConfirmedAt', 'UpdatedAt')

function Get-TelegramSettings {
    param([string]$ProjectRoot, [switch]$DoNotReadUserEnvironment)

    $names = @{
        Token = 'TELEGRAM_BOT_TOKEN'; ChatId = 'TELEGRAM_CHAT_ID'
        BotUsername = 'TELEGRAM_BOT_USERNAME'; SiteUrl = 'BURGERNEWS_SITE_URL'
    }
    $values = @{}
    foreach ($field in $names.Keys) {
        $value = [Environment]::GetEnvironmentVariable($names[$field], 'Process')
        if ([string]::IsNullOrWhiteSpace($value) -and -not $DoNotReadUserEnvironment) {
            $value = [Environment]::GetEnvironmentVariable($names[$field], 'User')
        }
        $values[$field] = [string]$value
    }
    if (-not [string]::IsNullOrWhiteSpace($ProjectRoot)) {
        $path = Join-Path $ProjectRoot '.env'
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            foreach ($line in Get-Content -LiteralPath $path -Encoding UTF8) {
                if ($line -match '^\s*(?:export\s+)?([A-Z_]+)\s*=\s*(.*?)\s*$') {
                    $name = $matches[1]
                    $value = $matches[2].Trim().Trim('"').Trim("'")
                    foreach ($field in @($names.Keys)) {
                        if ($names[$field] -eq $name -and [string]::IsNullOrWhiteSpace($values[$field])) {
                            $values[$field] = $value
                        }
                    }
                }
            }
        }
    }
    return [pscustomobject]@{
        Token = $values.Token; ChatId = $values.ChatId
        BotUsername = $values.BotUsername.TrimStart('@'); SiteUrl = $values.SiteUrl
    }
}

function Invoke-TelegramApi {
    # Never throws. Returns Ok, StatusCode (0 when there was no HTTP response) and Result.
    param(
        [Parameter(Mandatory = $true)][string]$BotToken,
        [Parameter(Mandatory = $true)][string]$Method,
        [hashtable]$Body = @{},
        [string]$ApiBaseUrl = 'https://api.telegram.org',
        [scriptblock]$Invoker
    )

    if ($null -ne $Invoker) {
        return (& $Invoker $Method $Body)
    }
    $uri = '{0}/bot{1}/{2}' -f $ApiBaseUrl.TrimEnd('/'), $BotToken, $Method
    try {
        $response = Invoke-RestMethod -Method Post -Uri $uri -Body $Body -TimeoutSec 20 -ErrorAction Stop
        $ok = $null -ne $response -and $null -ne $response.PSObject.Properties['ok'] -and [bool]$response.ok
        $result = if ($ok -and $null -ne $response.PSObject.Properties['result']) { $response.result } else { $null }
        return [pscustomobject]@{ Ok = $ok; StatusCode = 200; Result = $result }
    }
    catch {
        $status = 0
        $exception = $_.Exception
        if ($null -ne $exception.PSObject.Properties['Response'] -and $null -ne $exception.Response) {
            try { $status = [int]$exception.Response.StatusCode } catch { $status = 0 }
        }
        return [pscustomobject]@{ Ok = $false; StatusCode = $status; Result = $null }
    }
}

function Write-TextFileAtomically {
    param([Parameter(Mandatory = $true)][string]$Path, [string]$Text)

    $temporaryPath = '{0}.{1}.tmp' -f $Path, ([guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($temporaryPath, $Text, [Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath $temporaryPath -Destination $Path -Force
    Remove-Item -LiteralPath $temporaryPath -Force
}

function Open-TelegramStateLock {
    # Subscriber files are shared by the daily run and the stand-alone subscriber script.
    param([Parameter(Mandatory = $true)][string]$StateDirectory, [ValidateRange(0, 300)][int]$WaitSeconds = 0)

    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    $path = Join-Path $StateDirectory 'telegram-subscribers.lock'
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    while ($true) {
        try {
            return [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        }
        catch {
            if ((Get-Date) -ge $deadline) { throw 'Another Telegram subscriber process is already running.' }
            Start-Sleep -Milliseconds 500
        }
    }
}

function Read-TelegramSubscribers {
    param([Parameter(Mandatory = $true)][string]$StateDirectory)

    $path = Join-Path $StateDirectory 'telegram-subscribers.csv'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @() }
    return @(Import-Csv -LiteralPath $path -Encoding UTF8 | Where-Object {
        -not [string]::IsNullOrWhiteSpace($_.ChatId)
    })
}

function Write-TelegramSubscribers {
    param([Parameter(Mandatory = $true)][string]$StateDirectory, [AllowEmptyCollection()][object[]]$Rows)

    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add(($script:SubscriberColumns | ForEach-Object { '"{0}"' -f $_ }) -join ',')
    foreach ($row in @($Rows | Sort-Object SubscribedAt, ChatId)) {
        $lines.Add(($script:SubscriberColumns | ForEach-Object {
            '"{0}"' -f ([string]$row.$_).Replace('"', '""')
        }) -join ',')
    }
    Write-TextFileAtomically -Path (Join-Path $StateDirectory 'telegram-subscribers.csv') `
        -Text (($lines -join "`r`n") + "`r`n")
}

function Read-TelegramBroadcasts {
    param([Parameter(Mandatory = $true)][string]$StateDirectory)

    $path = Join-Path $StateDirectory 'telegram-broadcasts.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @() }
    $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    $document = $raw | ConvertFrom-Json
    if ($null -eq $document -or $null -eq $document.PSObject.Properties['broadcasts']) { return @() }
    return @($document.broadcasts | Where-Object { $null -ne $_ } | ForEach-Object {
        [pscustomobject]@{
            Id = [string]$_.Id; CreatedAt = [string]$_.CreatedAt; Text = [string]$_.Text
            Recipients = @($_.Recipients | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
        }
    })
}

function Write-TelegramBroadcasts {
    param([Parameter(Mandatory = $true)][string]$StateDirectory, [AllowEmptyCollection()][object[]]$Broadcasts)

    $document = [ordered]@{ broadcasts = @($Broadcasts) }
    Write-TextFileAtomically -Path (Join-Path $StateDirectory 'telegram-broadcasts.json') `
        -Text (ConvertTo-Json -InputObject $document -Depth 6)
}

function Get-TelegramSiteLine {
    param([string]$SiteUrl)
    if ($SiteUrl -match '^https://\S+$') { return "`n`n자세한 비교는 웹에서 볼 수 있습니다: $SiteUrl" }
    return ''
}

function Update-TelegramSubscribers {
    # Reads new bot messages once, records /start and /stop, and sends the confirmation.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [string]$BotToken,
        [string]$SiteUrl,
        [datetime]$Now = (Get-Date),
        [string]$ApiBaseUrl = 'https://api.telegram.org',
        [scriptblock]$Invoker
    )

    if ([string]::IsNullOrWhiteSpace($BotToken)) {
        throw 'TELEGRAM_BOT_TOKEN is not configured. Subscriptions were not checked.'
    }
    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    $offsetPath = Join-Path $StateDirectory 'telegram-updates.json'
    $offset = $null
    if (Test-Path -LiteralPath $offsetPath -PathType Leaf) {
        $saved = Get-Content -LiteralPath $offsetPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $saved -and $null -ne $saved.PSObject.Properties['nextOffset']) { $offset = [long]$saved.nextOffset }
    }

    $byChat = [ordered]@{}
    foreach ($row in @(Read-TelegramSubscribers -StateDirectory $StateDirectory)) { $byChat[[string]$row.ChatId] = $row }
    $api = @{ BotToken = $BotToken; ApiBaseUrl = $ApiBaseUrl; Invoker = $Invoker }
    $stamp = $Now.ToString('o')
    $replies = [ordered]@{}
    $counts = @{ Subscribed = 0; Stopped = 0; Confirmed = 0; Updates = 0 }

    for ($page = 0; $page -lt 10; $page++) {
        $body = @{ timeout = 0; limit = 100; allowed_updates = '["message"]' }
        if ($null -ne $offset) { $body.offset = $offset }
        $response = Invoke-TelegramApi @api -Method 'getUpdates' -Body $body
        if (-not $response.Ok) {
            throw "Telegram getUpdates request failed with HTTP status $($response.StatusCode) (credentials hidden)."
        }
        $updates = @($response.Result | Where-Object { $null -ne $_ })
        foreach ($update in $updates) {
            $counts.Updates++
            $offset = [long]$update.update_id + 1
            if ($null -eq $update.PSObject.Properties['message'] -or $null -eq $update.message) { continue }
            $message = $update.message
            if ($null -eq $message.PSObject.Properties['text'] -or $null -eq $message.PSObject.Properties['chat']) { continue }
            $chatId = [string]$message.chat.id
            $text = ([string]$message.text).Trim()
            if ($text -match '^/start(?:@\w+)?(?:\s|$)') {
                if ($byChat.Contains($chatId) -and $byChat[$chatId].Status -eq 'Active' -and $byChat[$chatId].ConfirmedAt) {
                    $replies[$chatId] = 'Already'
                    continue
                }
                $byChat[$chatId] = [pscustomobject]@{
                    ChatId = $chatId; Status = 'Active'; SubscribedAt = $stamp; ConfirmedAt = ''; UpdatedAt = $stamp
                }
                $replies.Remove($chatId)
                $counts.Subscribed++
            }
            elseif ($text -match '^/stop(?:@\w+)?(?:\s|$)') {
                if ($byChat.Contains($chatId) -and $byChat[$chatId].Status -eq 'Active') {
                    $byChat[$chatId].Status = 'Stopped'
                    $byChat[$chatId].UpdatedAt = $stamp
                    $replies[$chatId] = 'Stopped'
                    $counts.Stopped++
                }
            }
        }
        if ($updates.Count -lt 100) { break }
    }

    # Save before sending so a crash never loses a subscriber; unconfirmed rows are retried next run.
    Write-TelegramSubscribers -StateDirectory $StateDirectory -Rows @($byChat.Values)
    if ($null -ne $offset) {
        Write-TextFileAtomically -Path $offsetPath -Text (ConvertTo-Json -InputObject ([ordered]@{ nextOffset = $offset }))
    }

    $siteLine = Get-TelegramSiteLine -SiteUrl $SiteUrl
    foreach ($row in @($byChat.Values | Where-Object { $_.Status -eq 'Active' -and -not $_.ConfirmedAt })) {
        $text = "✅ 버거뉴스 신메뉴 알림에 가입했습니다.`n맥도날드·버거킹·롯데리아에 신메뉴가 나오면 알려드립니다.`n해지하려면 /stop 을 보내주세요.$siteLine"
        $sent = Invoke-TelegramApi @api -Method 'sendMessage' -Body @{
            chat_id = $row.ChatId; text = $text; disable_web_page_preview = 'true'
        }
        if ($sent.Ok) {
            $row.ConfirmedAt = $stamp
            $counts.Confirmed++
        }
        elseif ($sent.StatusCode -eq 403) {
            $row.Status = 'Blocked'
        }
        $row.UpdatedAt = $stamp
    }
    foreach ($chatId in @($replies.Keys)) {
        $text = if ($replies[$chatId] -eq 'Stopped') {
            '알림을 해지했습니다. 다시 받으려면 /start 를 보내주세요.'
        } else {
            '이미 가입되어 있습니다. 해지하려면 /stop 을 보내주세요.'
        }
        $null = Invoke-TelegramApi @api -Method 'sendMessage' -Body @{ chat_id = $chatId; text = $text }
    }
    Write-TelegramSubscribers -StateDirectory $StateDirectory -Rows @($byChat.Values)

    return [pscustomobject]@{
        UpdateCount = $counts.Updates; SubscribedCount = $counts.Subscribed
        StoppedCount = $counts.Stopped; ConfirmedCount = $counts.Confirmed
        ActiveCount = @($byChat.Values | Where-Object { $_.Status -eq 'Active' }).Count
    }
}

function Add-TelegramBroadcast {
    # Queues one message for everyone subscribed right now. The owner chat already got it.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$OwnerChatId,
        [string]$SiteUrl,
        [datetime]$Now = (Get-Date)
    )

    $recipients = @(Read-TelegramSubscribers -StateDirectory $StateDirectory | Where-Object {
        $_.Status -eq 'Active' -and [string]$_.ChatId -ne [string]$OwnerChatId
    } | ForEach-Object { [string]$_.ChatId } | Select-Object -Unique)
    if ($recipients.Count -eq 0) { return 0 }
    $broadcasts = @(Read-TelegramBroadcasts -StateDirectory $StateDirectory)
    $broadcasts += [pscustomobject]@{
        Id = [guid]::NewGuid().ToString('N'); CreatedAt = $Now.ToString('o')
        Text = $Message + (Get-TelegramSiteLine -SiteUrl $SiteUrl); Recipients = $recipients
    }
    Write-TelegramBroadcasts -StateDirectory $StateDirectory -Broadcasts $broadcasts
    return $recipients.Count
}

function Send-TelegramBroadcasts {
    # Each recipient leaves the queue once the message is delivered, so nobody gets it twice.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [string]$BotToken,
        [datetime]$Now = (Get-Date),
        [ValidateRange(1, 30)][int]$MaxAgeDays = 3,
        [string]$ApiBaseUrl = 'https://api.telegram.org',
        [scriptblock]$Invoker
    )

    $broadcasts = @(Read-TelegramBroadcasts -StateDirectory $StateDirectory)
    $result = [pscustomobject]@{ SentCount = 0; FailedCount = 0; PendingCount = 0; ExpiredCount = 0 }
    if ($broadcasts.Count -eq 0) { return $result }
    if ([string]::IsNullOrWhiteSpace($BotToken)) {
        throw 'TELEGRAM_BOT_TOKEN is not configured. Subscriber alerts were kept for retry.'
    }
    $subscribers = @(Read-TelegramSubscribers -StateDirectory $StateDirectory)
    $byChat = @{}
    foreach ($row in $subscribers) { $byChat[[string]$row.ChatId] = $row }
    $api = @{ BotToken = $BotToken; ApiBaseUrl = $ApiBaseUrl; Invoker = $Invoker }
    $remaining = @()
    foreach ($broadcast in $broadcasts) {
        if ($Now -gt ([datetime]$broadcast.CreatedAt).AddDays($MaxAgeDays)) {
            $result.ExpiredCount += $broadcast.Recipients.Count
            continue
        }
        $waiting = @()
        foreach ($chatId in $broadcast.Recipients) {
            if (-not $byChat.ContainsKey($chatId) -or $byChat[$chatId].Status -ne 'Active') { continue }
            $sent = Invoke-TelegramApi @api -Method 'sendMessage' -Body @{
                chat_id = $chatId; text = $broadcast.Text; disable_web_page_preview = 'true'
            }
            if ($sent.Ok) {
                $result.SentCount++
            }
            elseif ($sent.StatusCode -eq 403) {
                # The person blocked the bot or deleted the chat.
                $byChat[$chatId].Status = 'Blocked'
                $byChat[$chatId].UpdatedAt = $Now.ToString('o')
                $result.FailedCount++
            }
            else {
                $waiting += $chatId
                $result.FailedCount++
            }
            if ($null -eq $Invoker) { Start-Sleep -Milliseconds 50 }
        }
        if ($waiting.Count -gt 0) {
            $broadcast.Recipients = $waiting
            $remaining += $broadcast
            $result.PendingCount += $waiting.Count
        }
    }
    Write-TelegramBroadcasts -StateDirectory $StateDirectory -Broadcasts $remaining
    Write-TelegramSubscribers -StateDirectory $StateDirectory -Rows $subscribers
    return $result
}

function Get-TelegramBotUsername {
    # Setting first, then the cached answer, then one getMe call. Returns '' when unknown.
    param(
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [string]$Configured,
        [string]$BotToken,
        [switch]$SkipLookup,
        [string]$ApiBaseUrl = 'https://api.telegram.org',
        [scriptblock]$Invoker
    )

    $pattern = '^[A-Za-z0-9_]{5,32}$'
    $name = ([string]$Configured).Trim().TrimStart('@')
    if ($name -match $pattern) { return $name }
    $cachePath = Join-Path $StateDirectory 'telegram-bot.json'
    if (Test-Path -LiteralPath $cachePath -PathType Leaf) {
        $cached = Get-Content -LiteralPath $cachePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $cached -and $null -ne $cached.PSObject.Properties['username'] -and
            [string]$cached.username -match $pattern) {
            return [string]$cached.username
        }
    }
    if ($SkipLookup -or [string]::IsNullOrWhiteSpace($BotToken)) { return '' }
    $response = Invoke-TelegramApi -BotToken $BotToken -Method 'getMe' -ApiBaseUrl $ApiBaseUrl -Invoker $Invoker
    if (-not $response.Ok -or $null -eq $response.Result -or
        $null -eq $response.Result.PSObject.Properties['username'] -or
        [string]$response.Result.username -notmatch $pattern) {
        return ''
    }
    $name = [string]$response.Result.username
    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    Write-TextFileAtomically -Path $cachePath -Text (ConvertTo-Json -InputObject ([ordered]@{ username = $name }))
    return $name
}

Export-ModuleMember -Function Get-TelegramSettings, Update-TelegramSubscribers, Add-TelegramBroadcast,
    Send-TelegramBroadcasts, Get-TelegramBotUsername, Read-TelegramSubscribers, Read-TelegramBroadcasts,
    Open-TelegramStateLock
