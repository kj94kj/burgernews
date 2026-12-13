Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'ReportMaintenance.psm1') -Force
function Assert-Equal($Expected,$Actual) { if($Expected -ne $Actual){throw "Expected [$Expected], got [$Actual]"} }
$root=Join-Path ([IO.Path]::GetTempPath()) ('burger-report-cleanup-'+[guid]::NewGuid().ToString('N'))
try {
    foreach($path in @('runs/old/mcd','runs/old/bk','runs/current/mcd','McDonalds/mcd')) {
        New-Item -ItemType Directory -Path (Join-Path $root $path) -Force | Out-Null
    }
    $old=Join-Path $root 'runs/old/mcd'
    '{"menuKey":"McDonalds|new","status":"success","reportText":"old body"}' | Set-Content (Join-Path $old 'report.json')
    'old body' | Set-Content (Join-Path $old 'report.txt')
    'old raw response' | Set-Content (Join-Path $old 'response.json')
    $bk=Join-Path $root 'runs/old/bk/report.json'
    '{"menuKey":"BurgerKing|new","status":"success","reportText":"preserve me"}' | Set-Content $bk
    $bkHash=(Get-FileHash $bk).Hash
    $current=Join-Path $root 'runs/current/mcd/report.json'
    '{"menuKey":"McDonalds|new","status":"success","reportText":"new body"}' | Set-Content $current
    Copy-Item $current (Join-Path $root 'McDonalds/mcd/report.json')
    $row=[pscustomobject]@{menuKey='McDonalds|new';status='failed';publishedReport='McDonalds/mcd/report.json'}
    $summary=[pscustomobject]@{runId='current';dryRun=$false;results=@($row)}
    Assert-Equal 0 (Remove-PreviousReportBodies -OutputDirectory $root -Summary $summary)
    Assert-Equal $true (Test-Path (Join-Path $old 'report.txt'))
    $row.status='success'
    Assert-Equal 1 (Remove-PreviousReportBodies -OutputDirectory $root -Summary $summary)
    Assert-Equal $false (Test-Path (Join-Path $old 'report.txt'))
    Assert-Equal $false (Test-Path (Join-Path $old 'response.json'))
    $pointer=Get-Content (Join-Path $old 'report.json') -Raw | ConvertFrom-Json
    Assert-Equal 'superseded' $pointer.status
    Assert-Equal $false ([bool]$pointer.PSObject.Properties['reportText'])
    Assert-Equal $bkHash (Get-FileHash $bk).Hash
    Assert-Equal 'new body' (Get-Content $current -Raw | ConvertFrom-Json).reportText
    Assert-Equal 0 (Remove-PreviousReportBodies -OutputDirectory $root -Summary $summary)
} finally {
    $absolute=[IO.Path]::GetFullPath($root)
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if(-not $absolute.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe test cleanup path'}
    if(Test-Path -LiteralPath $absolute){Remove-Item -LiteralPath $absolute -Recurse -Force}
}
Write-Output 'All report maintenance tests passed.'
