[CmdletBinding()]
param(
    [switch]$PrepareOnly,
    [switch]$SkipBuild,
    [string]$OutputDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$OutputEncoding = $utf8
$projectRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $projectRoot 'menu-report-generator'

function Get-OneMenuRow {
    param([string]$Path, [string]$Key)
    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8 | Where-Object {
        $_.Brand -eq 'BurgerKing' -and $_.Key -eq $Key
    })
    if ($rows.Count -ne 1) { throw "Expected exactly one BurgerKing row ($Key) in $Path; found $($rows.Count)." }
    return $rows[0]
}

# Read only existing CSVs; never run collectors, price searches, or alert modules.
$recordsPath = Join-Path $projectRoot 'state/menu-records.csv'
$representativePath = Join-Path $projectRoot 'state/representative-menus.csv'
$contentPath = Join-Path $projectRoot 'state/menu-content.csv'
$newMenu = Get-OneMenuRow -Path $recordsPath -Key '해장와퍼'
$representative = Get-OneMenuRow -Path $representativePath -Key '와퍼'
$content = Get-OneMenuRow -Path $contentPath -Key '해장와퍼'
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $projectRoot ('artifacts/reports/haejang-whopper-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
}
$OutputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)
# Use a fresh directory, so a failure cannot be mistaken for an older successful report.
if (Test-Path -LiteralPath $OutputDirectory) { throw "Output directory already exists: $OutputDirectory" }
New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
$sourcePath = Join-Path $OutputDirectory 'source.json'
$source = [ordered]@{
    newMenu = $newMenu
    representative = $representative
    content = $content
    sourceFiles = @($recordsPath, $representativePath, $contentPath)
    capturedAt = [DateTimeOffset]::Now.ToString('o')
}
[System.IO.File]::WriteAllText($sourcePath, ($source | ConvertTo-Json -Depth 10), $utf8)

if (-not $SkipBuild) {
    & (Join-Path $projectRoot 'burgerking-menu-collector/gradlew.bat') -p $moduleRoot --offline --console=plain installDist
    if ($LASTEXITCODE -ne 0) { throw 'Report generator build failed.' }
}
$runner = Join-Path $moduleRoot 'build/install/menu-report-generator/bin/menu-report-generator.bat'
if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) { throw 'Run installDist before using -SkipBuild.' }
$runArgs = @($projectRoot, $sourcePath, (Join-Path $projectRoot 'prompts/new-menu-report-system.txt'), $OutputDirectory)
if ($PrepareOnly) { $runArgs += '--prepare-only' }
& $runner @runArgs
if ($LASTEXITCODE -ne 0) { throw "Report generation failed (exit $LASTEXITCODE). See $OutputDirectory." }
