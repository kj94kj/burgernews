Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'TelegramSubscribers.psm1') -Force

function Assert-Equal($Expected, $Actual, [string]$Message) {
    if ($Expected -ne $Actual) { throw "$Message Expected [$Expected], got [$Actual]" }
}
function New-Update([long]$Id, [string]$ChatId, [string]$Text) {
    return [pscustomobject]@{ update_id = $Id; message = [pscustomobject]@{
        text = $Text; chat = [pscustomobject]@{ id = [long]$ChatId; type = 'private' } } }
}

# No network: every Telegram call goes to this fake, which records what would be sent.
$script:calls = [Collections.Generic.List[object]]::new()
$script:updates = @()
$script:failChats = @{}
$fake = {
    param($Method, $Body)
    $script:calls.Add([pscustomobject]@{ Method = $Method; Body = $Body })
    if ($Method -eq 'getUpdates') {
        $offset = if ($Body.ContainsKey('offset')) { [long]$Body.offset } else { 0 }
        return [pscustomobject]@{ Ok = $true; StatusCode = 200
            Result = @($script:updates | Where-Object { $_.update_id -ge $offset }) }
    }
    if ($Method -eq 'getMe') {
        return [pscustomobject]@{ Ok = $true; StatusCode = 200; Result = [pscustomobject]@{ username = 'sample_news_bot' } }
    }
    $chat = [string]$Body.chat_id
    if ($script:failChats.ContainsKey($chat)) {
        return [pscustomobject]@{ Ok = $false; StatusCode = $script:failChats[$chat]; Result = $null }
    }
    return [pscustomobject]@{ Ok = $true; StatusCode = 200; Result = $null }
}
function Get-Sent([string]$ChatId) {
    return @($script:calls | Where-Object { $_.Method -eq 'sendMessage' -and [string]$_.Body.chat_id -eq $ChatId })
}

$state = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-subscribers-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $state | Out-Null
try {
    $now = [datetime]'2026-12-14T07:00:00'
    $common = @{ StateDirectory = $state; BotToken = 'test-token'; Invoker = $fake }

    # /start (also from the web button) subscribes and is confirmed once.
    $script:updates = @((New-Update 10 '111' '/start web'), (New-Update 11 '222' '/start'), (New-Update 12 '333' 'hello'))
    $result = Update-TelegramSubscribers @common -Now $now
    Assert-Equal 2 $result.SubscribedCount 'Two people subscribed.'
    Assert-Equal 2 $result.ConfirmedCount 'Both were confirmed.'
    Assert-Equal 1 @(Get-Sent '111').Count 'One confirmation per subscriber.'
    Assert-Equal $true (@(Get-Sent '111')[0].Body.text -like '*가입했습니다*') 'Confirmation text.'
    Assert-Equal 0 @(Get-Sent '333').Count 'Other messages are ignored.'
    $rows = @(Read-TelegramSubscribers -StateDirectory $state)
    Assert-Equal 2 $rows.Count 'Only subscribers are stored.'
    Assert-Equal 'ChatId,Status,SubscribedAt,ConfirmedAt,UpdatedAt' ($rows[0].PSObject.Properties.Name -join ',') 'No personal data beyond the chat id.'

    # The saved offset stops old updates from being handled again.
    $script:calls.Clear()
    $result = Update-TelegramSubscribers @common -Now $now.AddDays(1)
    Assert-Equal 13 ([long]$script:calls[0].Body.offset) 'Next offset follows the last update.'
    Assert-Equal 0 $result.SubscribedCount 'Nothing new.'
    Assert-Equal 0 @($script:calls | Where-Object Method -eq 'sendMessage').Count 'No repeated confirmation.'

    # A repeated /start does not create a duplicate; /stop unsubscribes.
    $script:updates += @((New-Update 13 '111' '/start'), (New-Update 14 '222' '/stop'))
    $script:calls.Clear()
    $result = Update-TelegramSubscribers @common -Now $now.AddDays(1)
    Assert-Equal 1 $result.ActiveCount 'One active subscriber remains.'
    Assert-Equal $true (@(Get-Sent '111')[0].Body.text -like '*이미 가입*') 'Duplicate start is answered.'
    Assert-Equal $true (@(Get-Sent '222')[0].Body.text -like '*해지했습니다*') 'Stop is answered.'
    Assert-Equal 2 @(Read-TelegramSubscribers -StateDirectory $state).Count 'No duplicate rows.'

    # A failed confirmation is retried on the next run.
    $script:updates += @(New-Update 15 '444' '/start')
    $script:failChats = @{ '444' = 500 }
    $null = Update-TelegramSubscribers @common -Now $now.AddDays(2)
    Assert-Equal '' (@(Read-TelegramSubscribers -StateDirectory $state | Where-Object ChatId -eq '444')[0].ConfirmedAt) 'Not confirmed yet.'
    $script:failChats = @{}
    $result = Update-TelegramSubscribers @common -Now $now.AddDays(2)
    Assert-Equal 1 $result.ConfirmedCount 'Confirmation retried.'

    # A new-menu alert goes to each active subscriber once, and not again to the owner chat.
    $script:calls.Clear()
    $queued = Add-TelegramBroadcast -StateDirectory $state -Message 'NEW MENU' -OwnerChatId '111' `
        -SiteUrl 'https://example.test/site/' -Now $now.AddDays(3)
    Assert-Equal 1 $queued 'Owner and stopped subscribers are excluded.'
    $script:failChats = @{ '444' = 500 }
    $delivery = Send-TelegramBroadcasts @common -Now $now.AddDays(3)
    Assert-Equal 1 $delivery.PendingCount 'A failed delivery stays queued.'
    $script:failChats = @{}
    $delivery = Send-TelegramBroadcasts @common -Now $now.AddDays(3)
    Assert-Equal 1 $delivery.SentCount 'Retry delivers it.'
    Assert-Equal $true (@(Get-Sent '444')[-1].Body.text -like 'NEW MENU*https://example.test/site/') 'Site link is appended.'
    $script:calls.Clear()
    $delivery = Send-TelegramBroadcasts @common -Now $now.AddDays(3)
    Assert-Equal 0 @($script:calls | Where-Object Method -eq 'sendMessage').Count 'Never delivered twice.'
    Assert-Equal 0 @(Get-Sent '111').Count 'Owner chat is not messaged by the subscriber broadcast.'

    # Someone who blocked the bot is dropped; an undelivered alert expires instead of arriving late.
    $null = Add-TelegramBroadcast -StateDirectory $state -Message 'SECOND' -OwnerChatId '111' -Now $now.AddDays(4)
    $script:failChats = @{ '444' = 403 }
    $delivery = Send-TelegramBroadcasts @common -Now $now.AddDays(4)
    Assert-Equal 0 $delivery.PendingCount 'Blocked chats are not retried.'
    Assert-Equal 'Blocked' (@(Read-TelegramSubscribers -StateDirectory $state | Where-Object ChatId -eq '444')[0].Status) 'Blocked status saved.'
    $script:failChats = @{}
    $script:updates += @(New-Update 16 '555' '/start')
    $null = Update-TelegramSubscribers @common -Now $now.AddDays(4)
    $null = Add-TelegramBroadcast -StateDirectory $state -Message 'THIRD' -OwnerChatId '111' -Now $now.AddDays(4)
    $script:calls.Clear()
    $delivery = Send-TelegramBroadcasts @common -Now $now.AddDays(9)
    Assert-Equal 1 $delivery.ExpiredCount 'Old alerts expire.'
    Assert-Equal 0 @($script:calls | Where-Object Method -eq 'sendMessage').Count 'Expired alerts are not sent.'
    Assert-Equal 0 @(Read-TelegramBroadcasts -StateDirectory $state).Count 'Queue is empty.'

    # The bot name comes from the setting, else one cached getMe call.
    Assert-Equal 'my_bot_name' (Get-TelegramBotUsername -StateDirectory $state -Configured '@my_bot_name') 'Configured name wins.'
    $script:calls.Clear()
    Assert-Equal 'sample_news_bot' (Get-TelegramBotUsername @common) 'Looked up.'
    Assert-Equal 'sample_news_bot' (Get-TelegramBotUsername @common) 'Cached.'
    Assert-Equal 1 @($script:calls | Where-Object Method -eq 'getMe').Count 'Only one lookup.'

    foreach ($file in Get-ChildItem -LiteralPath $state -File) {
        if ((Get-Content -LiteralPath $file.FullName -Raw) -match 'test-token') { throw "Token leaked into $($file.Name)" }
    }
}
finally {
    Remove-Item -LiteralPath $state -Recurse -Force
}

Write-Output 'All Telegram subscriber tests passed.'
