Set-StrictMode -Version Latest

function Remove-PreviousReportBodies {
    param([Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter(Mandatory)][object]$Summary)
    if ($Summary.dryRun) { return 0 }
    $root = [IO.Path]::GetFullPath($OutputDirectory)
    $runs = Join-Path $root 'runs'
    $replacements = @{}
    foreach ($row in $Summary.results) {
        if ($row.status -in @('success','skipped') -and $row.PSObject.Properties['publishedReport']) {
            $file = [IO.Path]::GetFullPath((Join-Path $root $row.publishedReport))
            if (-not $file.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
                throw 'Published report path is outside the output directory.'
            }
            $published = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($published.status -ne 'success' -or $published.menuKey -ne $row.menuKey) {
                throw 'Previous reports can only be removed after a matching successful report is published.'
            }
            $replacements[$row.menuKey] = $row.publishedReport
        }
    }
    $removed = 0
    foreach ($file in @(Get-ChildItem -LiteralPath $runs -Recurse -Filter report.json -File)) {
        $relative = $file.FullName.Substring($runs.Length).TrimStart([char[]]@('\','/'))
        if (($relative -split '[\\/]')[0] -eq $Summary.runId) { continue }
        $document = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $document.PSObject.Properties['menuKey'] -or -not $replacements.ContainsKey($document.menuKey)) { continue }
        if ($document.status -eq 'superseded') { continue }
        $directory = [IO.Path]::GetFullPath($file.DirectoryName)
        if (-not $directory.StartsWith($runs + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Old report path is outside the runs directory.'
        }
        foreach ($name in @('report.txt','response.json')) {
            $oldPath = Join-Path $directory $name
            if (Test-Path -LiteralPath $oldPath -PathType Leaf) { Remove-Item -LiteralPath $oldPath -Force }
        }
        # Keep a pointer so historical summary links remain valid, without the old report text.
        $pointer = [ordered]@{menuKey=$document.menuKey;status='superseded';publishedReport=$replacements[$document.menuKey]}
        [IO.File]::WriteAllText($file.FullName, ($pointer | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
        $removed++
    }
    return $removed
}

Export-ModuleMember -Function Remove-PreviousReportBodies
