[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$SkipBuild,
    [switch]$RemovePreviousReports,
    [ValidateSet('All', 'McDonalds', 'BurgerKing', 'Lotteria')]
    [string[]]$Brand = @('All'),
    [string]$StateDirectory,
    [string]$OutputDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$OutputEncoding = $utf8
$projectRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($StateDirectory)) { $StateDirectory = Join-Path $projectRoot 'state' }
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) { $OutputDirectory = Join-Path $projectRoot 'artifacts/reports/menus' }
$OutputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)

function Read-SavedRows {
    param([string]$Name, [switch]$Required)
    $path = Join-Path $StateDirectory $Name
    if (Test-Path -LiteralPath $path -PathType Leaf) { return @(Import-Csv -LiteralPath $path -Encoding UTF8) }
    if ($Required) { throw "Saved classification file not found: $path" }
    return @()
}

# Role=New is the saved classification result. Never reclassify, recollect, search, or send alerts here.
$content = @(Read-SavedRows 'menu-content.csv' -Required)
$records = @(Read-SavedRows 'menu-records.csv')
$representatives = @(Read-SavedRows 'representative-menus.csv')
$brands = if ('All' -in $Brand) { @('McDonalds', 'BurgerKing', 'Lotteria') } else { $Brand }
$representativeIds = @{}
foreach ($row in @($representatives) + @($content | Where-Object Role -eq 'Representative')) {
    $representativeIds[('{0}|{1}' -f $row.Brand, $row.Key)] = $true
}
$seen = @{}
$menus = @()
foreach ($row in @($content | Where-Object { $_.Role -eq 'New' -and $_.Brand -in $brands } | Sort-Object Brand, Key)) {
    $id = '{0}|{1}' -f $row.Brand, $row.Key
    if ($representativeIds.ContainsKey($id) -or $seen.ContainsKey($id)) { continue }
    $seen[$id] = $true
    $matches = @($records | Where-Object { $_.Brand -eq $row.Brand -and $_.Key -eq $row.Key })
    $newMenu = if ($matches.Count -eq 1) { $matches[0] } else { $row }
    $rep = @($representatives | Where-Object Brand -eq $row.Brand)
    $repRow = if ($rep.Count -eq 1) { $rep[0] } else {
        $savedContent = @($content | Where-Object { $_.Brand -eq $row.Brand -and $_.Role -eq 'Representative' })
        if ($savedContent.Count -eq 1) { $savedContent[0] } else { $null }
    }
    $source = [ordered]@{ newMenu=$newMenu; representative=$repRow; content=$row }
    if ($matches.Count -gt 1 -or $rep.Count -gt 1) {
        $source['inputError'] = 'Ambiguous duplicate source or representative rows in saved CSV.'
    }
    $menus += [pscustomobject]$source
}

$moduleRoot = Join-Path $projectRoot 'menu-report-generator'
if (-not $SkipBuild) {
    & (Join-Path $projectRoot 'burgerking-menu-collector/gradlew.bat') -p $moduleRoot --offline --console=plain installDist
    if ($LASTEXITCODE -ne 0) { throw 'Report generator build failed.' }
}
$runner = Join-Path $moduleRoot 'build/install/menu-report-generator/bin/menu-report-generator.bat'
if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) { throw 'Run installDist before using -SkipBuild.' }
$temporaryDirectory = Join-Path $projectRoot 'target/report-inputs'
New-Item -ItemType Directory -Force -Path $temporaryDirectory | Out-Null
$sourcePath = Join-Path $temporaryDirectory (([guid]::NewGuid().ToString('N')) + '.json')
$snapshot = [ordered]@{ menus=@($menus); capturedAt=[DateTimeOffset]::Now.ToString('o') }
[System.IO.File]::WriteAllText($sourcePath, ($snapshot | ConvertTo-Json -Depth 12), $utf8)
Write-Host ('Saved new-menu targets: {0}; DryRun: {1}' -f $menus.Count, $DryRun.IsPresent)
try {
    $runArgs = @($projectRoot, $sourcePath, (Join-Path $projectRoot 'prompts/new-menu-report-system.txt'), $OutputDirectory)
    if ($DryRun) { $runArgs += '--dry-run' }
    & $runner @runArgs
    if ($LASTEXITCODE -ne 0) { throw "Some reports failed or need review. See $OutputDirectory/runs for per-menu results." }
    if ($RemovePreviousReports -and -not $DryRun) {
        $index = Get-Content -LiteralPath (Join-Path $OutputDirectory 'index.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        Import-Module (Join-Path $PSScriptRoot 'ReportMaintenance.psm1') -Force
        $removed = Remove-PreviousReportBodies -OutputDirectory $OutputDirectory -Summary $index.lastRun
        Write-Host ("Previous report bodies removed: {0}" -f $removed)
    }
} finally {
    Remove-Item -LiteralPath $sourcePath -Force
}
