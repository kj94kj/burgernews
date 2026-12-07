Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptsDirectory = Split-Path -Parent $PSScriptRoot
foreach ($file in Get-ChildItem -LiteralPath $scriptsDirectory -Recurse -File |
        Where-Object { $_.Extension -in @('.ps1', '.psm1') }) {
    $bytes = [IO.File]::ReadAllBytes($file.FullName)
    $hasNonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count -gt 0
    $hasUtf8Bom = $bytes.Length -ge 3 -and
        $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
    if ($hasNonAscii -and -not $hasUtf8Bom) {
        throw "Windows PowerShell requires UTF-8 with BOM for this script: $($file.FullName)"
    }

    $tokens = $null
    $parseErrors = $null
    $null = [Management.Automation.Language.Parser]::ParseFile(
        $file.FullName, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        throw "PowerShell parse failed for $($file.FullName): $($parseErrors.Message -join '; ')"
    }
}

Write-Output 'All PowerShell compatibility tests passed.'
