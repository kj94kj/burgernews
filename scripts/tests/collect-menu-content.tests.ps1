Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'collect-menu-content.ps1'
function Assert-Equal($expected, $actual) {
    if ($expected -cne $actual) { throw "Expected [$expected], got [$actual]" }
}
$root = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-content-script-' + [guid]::NewGuid().ToString('N'))
$menus = Join-Path $root 'menus'
$state = Join-Path $root 'state'
New-Item -ItemType Directory -Path $menus,$state -Force | Out-Null
try {
    # Complete cached descriptions avoid all HTTP calls in this integration test.
    @(
        [pscustomobject]@{'메뉴 이름'='새 버거';openTimeStart='2026.December.4th 00:12';openTimeEnd='2026.December.27th 23:11';description='공식 신메뉴 설명';imageUrl='https://www.mcdonalds.co.kr/new.png'},
        [pscustomobject]@{'메뉴 이름'='빅맥®';openTimeStart='2025.August.3rd 00:12';openTimeEnd='2099.August.31st 23:11';description='공식 대표메뉴 설명';imageUrl='https://www.mcdonalds.co.kr/rep.png'},
        [pscustomobject]@{'메뉴 이름'='다른 기존 버거';openTimeStart='2020.January.1st 00:12';openTimeEnd='2099.August.31st 23:11';description='대상 밖 설명';imageUrl='https://www.mcdonalds.co.kr/old.png'}
    ) | Export-Csv (Join-Path $menus 'mcdonalds-menu.csv') -NoTypeInformation -Encoding UTF8
    @(
        [pscustomobject]@{menuCd='1';menuNm='새 와퍼';imageDate='2026-12-04';description='공식 설명';imageUrl='https://mob-prd.burgerking.co.kr/new.png'},
        [pscustomobject]@{menuCd='2';menuNm='와퍼';imageDate='2025-01-06';description='공식 대표 설명';imageUrl='https://mob-prd.burgerking.co.kr/rep.png'},
        [pscustomobject]@{menuCd='3';menuNm='기존 버거';imageDate='2025-01-06';description='대상 밖';imageUrl='https://mob-prd.burgerking.co.kr/old.png'}
    ) | Export-Csv (Join-Path $menus 'burgerking-menu.csv') -NoTypeInformation -Encoding UTF8
    @(
        [pscustomobject]@{menuCd='REP_001063';menuNm='새 버거';newTag='Y';description='공식 설명';imageUrl='https://img.lotteeatz.com/new.png'},
        [pscustomobject]@{menuCd='REP_000075';menuNm='리아 불고기';newTag='N';description='공식 대표 설명';imageUrl='https://img.lotteeatz.com/rep.png'},
        [pscustomobject]@{menuCd='REP_123456';menuNm='기존 버거';newTag='N';description='대상 밖';imageUrl='https://img.lotteeatz.com/old.png'}
    ) | Export-Csv (Join-Path $menus 'lotteria-menu.csv') -NoTypeInformation -Encoding UTF8
    @([pscustomobject]@{Brand='McDonalds';Key='새버거';Name='새 버거';NewPrice='6500';Status='Complete'}) |
        Export-Csv (Join-Path $state 'menu-records.csv') -NoTypeInformation -Encoding UTF8
    @([pscustomobject]@{Brand='Lotteria';Key='REP_000075';Name='리아 불고기';Price='5100'}) |
        Export-Csv (Join-Path $state 'representative-menus.csv') -NoTypeInformation -Encoding UTF8

    & $scriptPath -UseLatest -MenuDirectory $menus -StateDirectory $state -Now ([datetime]'2026-12-08')
    Assert-Equal 0 $LASTEXITCODE
    $result = @(Import-Csv (Join-Path $state 'menu-content.csv') -Encoding UTF8)
    Assert-Equal 6 $result.Count
    Assert-Equal 3 @($result | Where-Object Role -eq New).Count
    Assert-Equal 3 @($result | Where-Object Role -eq Representative).Count
    Assert-Equal 0 @($result | Where-Object ContentStatus -ne Complete).Count
    $record = Import-Csv (Join-Path $state 'menu-records.csv') -Encoding UTF8
    Assert-Equal '6500' $record.NewPrice
    Assert-Equal 'Complete' $record.Status
    Assert-Equal '공식 신메뉴 설명' $record.description
    $rep = Import-Csv (Join-Path $state 'representative-menus.csv') -Encoding UTF8
    Assert-Equal '5100' $rep.Price
    Assert-Equal '공식 대표 설명' $rep.description
    foreach ($file in @('mcdonalds-menu.csv', 'burgerking-menu.csv', 'lotteria-menu.csv')) {
        $source = @(Import-Csv (Join-Path $menus $file) -Encoding UTF8)
        Assert-Equal 3 $source.Count
        Assert-Equal '' $source[2].description
        Assert-Equal '' $source[2].imageUrl
    }
    # Missing data must fail visibly; a brand-specific run retains other brands.
    $mcPath = Join-Path $menus 'mcdonalds-menu.csv'
    $mc = @(Import-Csv $mcPath -Encoding UTF8)
    $mc[0].description = ''
    $mc | Export-Csv $mcPath -NoTypeInformation -Encoding UTF8
    & $scriptPath -Brand McDonalds -UseLatest -MenuDirectory $menus -StateDirectory $state -Now ([datetime]'2026-12-08') -WarningAction SilentlyContinue
    Assert-Equal 1 $LASTEXITCODE
    $result = @(Import-Csv (Join-Path $state 'menu-content.csv') -Encoding UTF8)
    Assert-Equal 6 $result.Count
    Assert-Equal 1 @($result | Where-Object ContentStatus -eq Missing).Count
    Write-Output 'All content collection script tests passed (no network requests).'
} finally {
    # Only this test's known directories and files are removed.
    foreach ($dir in @($menus, $state)) {
        Get-ChildItem -LiteralPath $dir -File | Remove-Item -Force
        Remove-Item -LiteralPath $dir
    }
    Remove-Item -LiteralPath $root
}
