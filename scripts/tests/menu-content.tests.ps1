Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'NewMenuAlert.psm1') -Force
$module = Get-Module NewMenuAlert
function Assert-Equal($expected, $actual) {
    if ($expected -cne $actual) { throw "Expected [$expected], got [$actual]" }
}
$root = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-content-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
try {
    $old = Join-Path $root 'old.csv'
    $current = Join-Path $root 'current.csv'
    $copy = 'Official text, "quoted"' + "`n" + 'second line'
    @([pscustomobject]@{menuCd='1';menuNm='Sample Burger';description=$copy;imageUrl='https://mob-prd.burgerking.co.kr/old.png'}) |
        Export-Csv $old -NoTypeInformation -Encoding UTF8
    @([pscustomobject]@{menuCd='1';menuNm='SampleBurger';imageDate='2026-12-04';menuImgPath='https://mob-prd.burgerking.co.kr/new.png';description=''}) |
        Export-Csv $current -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $current -PreviousPath $old -Brand BurgerKing -Now ([datetime]'2026-12-08') -BurgerKingDetailFetcher { param($code) [pscustomobject]@{body=[pscustomobject]@{menuDesc=$copy}} }
    $saved = @(Import-Csv $current -Encoding UTF8)
    Assert-Equal 1 $saved.Count
    Assert-Equal $copy $saved[0].description
    Assert-Equal 'https://mob-prd.burgerking.co.kr/new.png' $saved[0].imageUrl
    Assert-Equal '1' $saved[0].menuCd
    # Idempotent reruns retain text, including CSV-sensitive characters.
    Merge-MenuContentCsv -Path $current -PreviousPath $old -Brand BurgerKing -Now ([datetime]'2026-12-08') -BurgerKingDetailFetcher { param($code) [pscustomobject]@{body=[pscustomobject]@{menuDesc=$copy}} }
    Assert-Equal $copy (Import-Csv $current -Encoding UTF8).description

    # Completed records also receive updates when they are no longer pending.
    $records = Join-Path $root 'menu-records.csv'
    @([pscustomobject]@{Brand='BurgerKing';Key='sampleburger';Name='Sample Burger';Status='Complete';description=$copy;imageUrl='old'}) |
        Export-Csv $records -NoTypeInformation -Encoding UTF8
    $item = [pscustomobject]@{Brand='BurgerKing';Key='sampleburger';Name='SampleBurger';description='';imageUrl='new'}
    & $module { param($p,$i) Save-MenuRecords -Path $p -Rows @() -Items @($i) -Now (Get-Date) -ActiveIds @() } $records $item
    $saved = Import-Csv $records -Encoding UTF8
    Assert-Equal $copy $saved.description
    Assert-Equal 'new' $saved.imageUrl
    Assert-Equal 'Complete' $saved.Status

    # Product IDs remain distinct even when Lotteria names are identical.
    @([pscustomobject]@{menuCd='REP_A';menuNm='Burger';description=$copy;imageUrl='a'}) |
        Export-Csv $old -NoTypeInformation -Encoding UTF8
    @([pscustomobject]@{menuCd='REP_B';menuNm='Burger';description='';imageUrl=''}) |
        Export-Csv $current -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $current -PreviousPath $old -Brand Lotteria
    Assert-Equal '' (Import-Csv $current -Encoding UTF8).description
    Assert-Equal '' (Import-Csv $current -Encoding UTF8).imageUrl
    Write-Output 'All menu content tests passed (no network requests).'
} finally {
    # Remove only this test's files, without recursive filesystem operations.
    Get-ChildItem -LiteralPath $root -File | Remove-Item -Force
    Remove-Item -LiteralPath $root
}
