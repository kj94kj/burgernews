Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'NewMenuAlert.psm1') -Force
$module = Get-Module NewMenuAlert
function Assert-Equal($expected, $actual) {
    if ($expected -cne $actual) { throw "Expected [$expected], got [$actual]" }
}
$root = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-bk-content-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
try {
    $current = Join-Path $root 'current.csv'
    $previous = Join-Path $root 'previous.csv'
    $name = '오리지널스 브리티쉬 체다 에그'
    $description = '150g 패티와 오버이지 에그, 베이컨 & 체다 치즈를 버거킹 스타일로 조합한 브리티쉬 컨셉의 버거'
    $image = 'https://mob-prd.burgerking.co.kr/images/menu/web/main/2026/11/12/a145fc6f-0069-4d8c-9ef3-92c903ae7fd1.png'
    $calls = [Collections.Generic.List[string]]::new()
    # The first sample's content is the official response supplied by the user.
    $fetcher = {
        param($code)
        $calls.Add($code)
        if ($code -eq '1100956') {
            return [pscustomobject]@{body=[pscustomobject]@{menuCd=$code;cover_name=$name;menuDesc=$description;menuImgPath=$image}}
        }
        return [pscustomobject]@{body=[pscustomobject]@{menuCd=$code;cover_name='와퍼';menuDesc='Representative test text';menuImgPath=$image}}
    }.GetNewClosure()
    @(
        [pscustomobject]@{menuCd='1100956';menuNm=$name;menuImgPath=$image;imageDate='2026-11-12';description='';imageUrl=$image},
        [pscustomobject]@{menuCd='1080013';menuNm='와퍼';menuImgPath=$image;imageDate='2025-01-06';description='';imageUrl=$image},
        [pscustomobject]@{menuCd='old';menuNm='Other old burger';menuImgPath=$image;imageDate='2025-01-06';description='';imageUrl=$image}
    ) | Export-Csv $current -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $current -PreviousPath $previous -Brand BurgerKing -Now ([datetime]'2026-12-08') -BurgerKingDetailFetcher $fetcher
    Assert-Equal 2 $calls.Count
    $saved = @(Import-Csv $current -Encoding UTF8)
    Assert-Equal $description $saved[0].description
    Assert-Equal $image $saved[0].imageUrl
    Assert-Equal '' $saved[2].description

    # Cache reuse does not request either target again, including spacing changes.
    Copy-Item $current $previous
    $saved[0].menuNm = $name.Replace(' ', '')
    $saved[0].description = ''
    $saved[1].description = ''
    $saved | Export-Csv $current -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $current -PreviousPath $previous -Brand BurgerKing -Now ([datetime]'2026-12-08') -BurgerKingDetailFetcher $fetcher
    Assert-Equal 2 $calls.Count
    Assert-Equal $description @(Import-Csv $current -Encoding UTF8)[0].description

    # An image change triggers one refresh, and a failed refresh keeps cached text.
    $saved = @(Import-Csv $current -Encoding UTF8)
    $saved[0].imageUrl = $image + '?updated=1'
    $saved | Export-Csv $current -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $current -PreviousPath $previous -Brand BurgerKing -Now ([datetime]'2026-12-08') -BurgerKingDetailFetcher { throw 'Simulated network failure' } -WarningVariable warnings -WarningAction SilentlyContinue
    Assert-Equal 1 $warnings.Count
    Assert-Equal $description @(Import-Csv $current -Encoding UTF8)[0].description

    # Reject missing descriptions and responses for a different product.
    foreach ($response in @(
        '{"body":{"menuDesc":null}}',
        '{"body":{"menuCd":"wrong","menuDesc":"Wrong menu"}}'
    )) {
        $rejected = $false
        try { & $module { param($r) Get-BurgerKingMenuContent -MenuCode '1100956' -MenuName 'Sample' -Fetcher { param($code) $r }.GetNewClosure() } $response } catch { $rejected = $true }
        Assert-Equal $true $rejected
    }
    Write-Output 'All Burger King content tests passed (no network requests).'
} finally {
    Get-ChildItem -LiteralPath $root -File | Remove-Item -Force
    Remove-Item -LiteralPath $root
}
