[CmdletBinding()]
param(
    [ValidateSet('All', 'McDonalds', 'BurgerKing', 'Lotteria')][string]$Brand = 'All',
    [string]$MenuDirectory,
    [string]$StateDirectory,
    [ValidateRange(1, 365)][int]$RecentDays = 45,
    [datetime]$Now = (Get-Date)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
if (-not $MenuDirectory) { $MenuDirectory = Join-Path $projectRoot 'artifacts/latest' }
if (-not $StateDirectory) { $StateDirectory = Join-Path $projectRoot 'state' }
Import-Module (Join-Path $PSScriptRoot 'NewMenuAlert.psm1') -Force
$arguments = @{
    StateDirectory = $StateDirectory
    Now = $Now
    RecentDays = $RecentDays
    CollectOnly = $true
    DoNotReadUserEnvironment = $true
}
$files = @{ McDonalds='mcdonalds-menu.csv'; BurgerKing='burgerking-menu.csv'; Lotteria='lotteria-menu.csv' }
foreach ($sourceBrand in @('McDonalds', 'BurgerKing', 'Lotteria')) {
    if ($Brand -ne 'All' -and $Brand -ne $sourceBrand) { continue }
    $path = Join-Path $MenuDirectory $files[$sourceBrand]
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Menu CSV was not found: $path. Run collect-menus.ps1 first or provide -MenuDirectory."
    }
    $arguments[($sourceBrand + 'Csv')] = $path
}
$result = Invoke-PriceComparisonAlert @arguments
Write-Output ("Comparison collection status: {0}" -f $result.Status)
if ($result.Status -eq 'Collected') {
    Write-Output ("New menus: {0}; representatives: {1}" -f $result.NewMenuCount, $result.RepresentativeCount)
    Write-Output ("New-menu comparisons: {0}" -f $result.MenuRecordsCsv)
    Write-Output ("Representative menus: {0}" -f $result.RepresentativeCsv)
}
