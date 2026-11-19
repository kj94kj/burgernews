[CmdletBinding()]
param(
    [string]$McDonaldsCsv,
    [string]$BurgerKingCsv,
    [string]$StateDirectory,
    [ValidateRange(1, 365)][int]$RecentDays = 45,
    [ValidateRange(0, 30)][int]$FutureToleranceDays = 7,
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
    Now = $Now
    TelegramBotToken = $TelegramBotToken
    TelegramChatId = $TelegramChatId
    NotifyExistingRecent = $NotifyExistingRecent
    SkipTelegram = $SkipTelegram
}
if (-not [string]::IsNullOrWhiteSpace($McDonaldsCsv)) {
    $arguments.McDonaldsCsv = $McDonaldsCsv
}
if (-not [string]::IsNullOrWhiteSpace($BurgerKingCsv)) {
    $arguments.BurgerKingCsv = $BurgerKingCsv
}

$result = Invoke-NewMenuAlert @arguments
Write-Output ("New-menu alert status: {0}; new candidates: {1}; pending: {2}" -f `
    $result.Status, $result.NewCandidateCount, $result.PendingCount)
if (-not [string]::IsNullOrWhiteSpace($result.Message)) {
    Write-Output $result.Message
}
