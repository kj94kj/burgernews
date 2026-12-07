[CmdletBinding()]
param(
    [ValidateSet('All', 'McDonalds', 'BurgerKing', 'Lotteria')][string]$Brand = 'All',
    [switch]$UseLatest,
    [string]$MenuDirectory,
    [string]$StateDirectory,
    [ValidateRange(1, 365)][int]$RecentDays = 45,
    [datetime]$Now = (Get-Date)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$projectRoot = Split-Path -Parent $PSScriptRoot
if (-not $MenuDirectory) { $MenuDirectory = Join-Path $projectRoot 'artifacts/latest' }
if (-not $StateDirectory) { $StateDirectory = Join-Path $projectRoot 'state' }
$startedAt = Get-Date
$refreshFailed = $false
if (-not $UseLatest) {
    # Official collection only: this switch skips both alert/price-search stages.
    & (Join-Path $PSScriptRoot 'collect-menus.ps1') -Collector $Brand `
        -ArtifactsDirectory (Split-Path -Parent $MenuDirectory) `
        -AlertStateDirectory $StateDirectory -NewMenuRecentDays $RecentDays -DisableNewMenuAlert
    $refreshFailed = $LASTEXITCODE -ne 0
}
Import-Module (Join-Path $PSScriptRoot 'NewMenuAlert.psm1') -Force
$files = @{McDonalds='mcdonalds-menu.csv'; BurgerKing='burgerking-menu.csv'; Lotteria='lotteria-menu.csv'}
$rows = [Collections.Generic.List[object]]::new()
$successfulBrands = [Collections.Generic.List[string]]::new()
$failures = [Collections.Generic.List[string]]::new()
foreach ($sourceBrand in @('McDonalds', 'BurgerKing', 'Lotteria')) {
    if ($Brand -ne 'All' -and $Brand -ne $sourceBrand) { continue }
    $path = Join-Path $MenuDirectory $files[$sourceBrand]
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        $failures.Add("$sourceBrand`: 메뉴 CSV가 없습니다.")
        continue
    }
    if (-not $UseLatest -and (Get-Item -LiteralPath $path).LastWriteTime -lt $startedAt) {
        $failures.Add("$sourceBrand`: 이번 수집에 실패했습니다. 이전 파일을 새 결과로 표시하지 않습니다.")
        continue
    }
    if ($UseLatest) {
        # Reuse list snapshots; only missing/changed details can make official requests.
        # McDonald's absent fields require a fresh list collection (the default mode).
        Merge-MenuContentCsv -Path $path -PreviousPath $path -Brand $sourceBrand -Now $Now -RecentDays $RecentDays
    }
    $brandRows = @(Get-MenuContentReport -Path $path -Brand $sourceBrand -Now $Now -RecentDays $RecentDays)
    foreach ($row in $brandRows) { $rows.Add($row) }
    $successfulBrands.Add($sourceBrand)
    if ($brandRows.Count -eq 0) { Write-Warning "$sourceBrand`: 현재 대상 메뉴가 없습니다." }
    if (@($brandRows | Where-Object Role -eq Representative).Count -eq 0) {
        $failures.Add("$sourceBrand`: 대표메뉴가 수집 결과에 없습니다.")
    }
}
if ($successfulBrands.Count -gt 0) {
    $savedPath = Save-MenuContentReport -StateDirectory $StateDirectory -Rows @($rows) -Brands @($successfulBrands)
    Write-Host "`n공식 메뉴 설명·이미지 저장 결과"
    foreach ($row in $rows) {
        $roleText = if ($row.Role -eq 'New') { '신메뉴' } else { '대표메뉴' }
        $descriptionStatus = if ($row.description) { '있음' } else { '누락' }
        $imageStatus = if ($row.imageUrl) { '있음' } else { '누락' }
        Write-Host "[$($row.Brand)][$roleText] $($row.Name) — 설명: $descriptionStatus / 이미지 URL: $imageStatus"
    }
    Write-Host "`n저장 파일: $savedPath"
    Write-Host 'description, imageUrl 컬럼에서 원문과 URL을 확인할 수 있습니다.'
    foreach ($row in @($rows | Where-Object ContentStatus -eq Missing)) {
        $failures.Add("$($row.Brand)/$($row.Name): 설명 또는 이미지 URL이 누락되었습니다. 수집 경고를 확인하세요.")
    }
}
foreach ($failure in $failures) { Write-Warning $failure }
if ($refreshFailed -or $failures.Count -gt 0) { exit 1 }
exit 0
