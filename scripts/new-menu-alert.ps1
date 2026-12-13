[CmdletBinding()]
param(
    [string]$McDonaldsCsv,
    [string]$BurgerKingCsv,
    [string]$LotteriaCsv,
    [string]$StateDirectory,
    [ValidateRange(1, 365)][int]$RecentDays = 45,
    [ValidateRange(0, 30)][int]$FutureToleranceDays = 7,
    [ValidateRange(1, 30)][int]$EndingSoonDays = 5,
    [string]$EndingSoonCsv,
    [datetime]$Now = (Get-Date),
    [string]$TelegramBotToken = $env:TELEGRAM_BOT_TOKEN,
    [string]$TelegramChatId = $env:TELEGRAM_CHAT_ID,
    [switch]$NotifyExistingRecent,
    [switch]$SkipTelegram
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($StateDirectory)) {
    $StateDirectory = Join-Path $projectRoot 'state'
}

Import-Module (Join-Path $PSScriptRoot 'NewMenuAlert.psm1') -Force
$arguments = @{
    StateDirectory = $StateDirectory
    RecentDays = $RecentDays
    FutureToleranceDays = $FutureToleranceDays
    EndingSoonDays = $EndingSoonDays
    Now = $Now
    TelegramBotToken = $TelegramBotToken
    TelegramChatId = $TelegramChatId
    NotifyExistingRecent = $NotifyExistingRecent
    SkipTelegram = $SkipTelegram
}
if (-not [string]::IsNullOrWhiteSpace($EndingSoonCsv)) {
    $arguments.EndingSoonCsv = $EndingSoonCsv
}
if (-not [string]::IsNullOrWhiteSpace($McDonaldsCsv)) {
    $arguments.McDonaldsCsv = $McDonaldsCsv
}
if (-not [string]::IsNullOrWhiteSpace($BurgerKingCsv)) {
    $arguments.BurgerKingCsv = $BurgerKingCsv
}
if (-not [string]::IsNullOrWhiteSpace($LotteriaCsv)) {
    $arguments.LotteriaCsv = $LotteriaCsv
}

$result = Invoke-NewMenuAlert @arguments
Write-Output ("Menu alert status: {0}; new candidates: {1}; pending: {2}; ending soon: {3}; ending alerts: {4}" -f `
    $result.Status, $result.NewCandidateCount, $result.PendingCount, `
    $result.EndingSoonCount, $result.EndingAlertCount)
if (-not [string]::IsNullOrWhiteSpace($result.Message)) {
    Write-Output $result.Message
}

# The alert above is already recorded as sent. Subscribers get the same new-menu message once;
# a delivery problem here must not fail the alert or cause it to be sent again.
if ($result.Status -eq 'Sent' -and -not [string]::IsNullOrWhiteSpace($result.NewMenuMessage)) {
    try {
        Import-Module (Join-Path $PSScriptRoot 'TelegramSubscribers.psm1') -Force
        $settings = Get-TelegramSettings -ProjectRoot $projectRoot
        $token = if ([string]::IsNullOrWhiteSpace($TelegramBotToken)) { $settings.Token } else { $TelegramBotToken }
        $ownerChatId = if ([string]::IsNullOrWhiteSpace($TelegramChatId)) { $settings.ChatId } else { $TelegramChatId }
        $lock = Open-TelegramStateLock -StateDirectory $StateDirectory -WaitSeconds 30
        try {
            $queued = Add-TelegramBroadcast -StateDirectory $StateDirectory -Message $result.NewMenuMessage `
                -OwnerChatId $ownerChatId -SiteUrl $settings.SiteUrl -Now $Now
            $delivery = Send-TelegramBroadcasts -StateDirectory $StateDirectory -BotToken $token -Now $Now
            Write-Output ("Subscriber alerts: queued {0}; sent {1}; waiting {2}" -f `
                $queued, $delivery.SentCount, $delivery.PendingCount)
        }
        finally {
            $lock.Dispose()
        }
    }
    catch {
        Write-Warning "Subscriber alerts were not completed: $($_.Exception.Message)"
    }
}
