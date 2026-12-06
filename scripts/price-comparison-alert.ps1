[CmdletBinding()]
param(
    [string]$McDonaldsCsv,
    [string]$BurgerKingCsv,
    [string]$LotteriaCsv,
    [string]$StateDirectory,
    [datetime]$Now = (Get-Date),
    [string]$TelegramBotToken = $env:TELEGRAM_BOT_TOKEN,
    [string]$TelegramChatId = $env:TELEGRAM_CHAT_ID,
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
    Now = $Now
    TelegramBotToken = $TelegramBotToken
    TelegramChatId = $TelegramChatId
    SkipTelegram = $SkipTelegram
}
if ($McDonaldsCsv) { $arguments.McDonaldsCsv = $McDonaldsCsv }
if ($BurgerKingCsv) { $arguments.BurgerKingCsv = $BurgerKingCsv }
if ($LotteriaCsv) { $arguments.LotteriaCsv = $LotteriaCsv }
$result = Invoke-PriceComparisonAlert @arguments
Write-Output ("Price comparison status: {0}" -f $result.Status)
if ($result.Message) { Write-Output $result.Message }
