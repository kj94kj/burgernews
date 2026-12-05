[CmdletBinding()]
param(
  [ValidatePattern('^([01]\d|2[0-3]):[0-5]\d$')]
  [string]$At = '07:00'
)

$script = Join-Path $PSScriptRoot 'collect-menus.ps1'

$action = New-ScheduledTaskAction `
  -Execute 'powershell.exe' `
  -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$script`""

$trigger = New-ScheduledTaskTrigger -Daily -At $At

$settings = New-ScheduledTaskSettingsSet `
  -StartWhenAvailable `
  -MultipleInstances IgnoreNew `
  -ExecutionTimeLimit (New-TimeSpan -Minutes 30) `
  -RestartCount 3 `
  -RestartInterval (New-TimeSpan -Minutes 5)

Register-ScheduledTask `
  -TaskName 'BurgerNews-Menu-Collection' `
  -Description '맥도날드, 버거킹, 롯데리아 메뉴 수집 및 신메뉴/판매종료 텔레그램 알림' `
  -Action $action `
  -Trigger $trigger `
  -Settings $settings `
  -Force
