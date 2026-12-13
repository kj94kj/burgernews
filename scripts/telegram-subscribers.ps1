[CmdletBinding()]
param(
    [string]$StateDirectory,
    [datetime]$Now = (Get-Date)
)

# Records /start and /stop sent to the bot, confirms new subscriptions, and retries
# subscriber alerts that could not be delivered earlier. Safe to run on its own schedule.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($StateDirectory)) {
    $StateDirectory = Join-Path $projectRoot 'state'
}
Import-Module (Join-Path $PSScriptRoot 'TelegramSubscribers.psm1') -Force
$settings = Get-TelegramSettings -ProjectRoot $projectRoot

$lock = Open-TelegramStateLock -StateDirectory $StateDirectory
try {
    $updated = Update-TelegramSubscribers -StateDirectory $StateDirectory `
        -BotToken $settings.Token -SiteUrl $settings.SiteUrl -Now $Now
    $delivery = Send-TelegramBroadcasts -StateDirectory $StateDirectory -BotToken $settings.Token -Now $Now
    Write-Output ("Telegram subscribers: active {0}; new {1}; stopped {2}; confirmed {3}; alerts sent {4}; alerts waiting {5}" -f `
        $updated.ActiveCount, $updated.SubscribedCount, $updated.StoppedCount, $updated.ConfirmedCount, `
        $delivery.SentCount, $delivery.PendingCount)
}
finally {
    $lock.Dispose()
}
