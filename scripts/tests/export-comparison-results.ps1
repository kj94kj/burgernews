[CmdletBinding()]
param([string]$LiveMenuName)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

& (Join-Path $PSScriptRoot 'naver-blog-price.tests.ps1')
& (Join-Path $PSScriptRoot 'menu-comparison.tests.ps1')

$scriptsDirectory = Split-Path -Parent $PSScriptRoot
$projectRoot = Split-Path -Parent $scriptsDirectory
Import-Module (Join-Path $scriptsDirectory 'NaverBlogPrice.psm1') -Force
Import-Module (Join-Path $scriptsDirectory 'MenuComparison.psm1') -Force

# These snippets and menu values are test fixtures, not current selling prices.
$menuName = '신제품 버거'
$blogItems = @(
    [pscustomobject]@{ title='신제품 버거'; description='매장 단품 가격 6,100원, 세트 8,200원'; link='https://example.test/blog/1' },
    [pscustomobject]@{ title='신제품 버거'; description='매장 단품 가격 6,100원'; link='https://example.test/blog/2' },
    [pscustomobject]@{ title='신제품 버거'; description='세트 가격 8,200원'; link='https://example.test/blog/3' }
)
$price = Get-NaverSinglePrice -Items $blogItems -MenuName $menuName
if ($null -eq $price) { throw 'The test snippet price could not be extracted.' }

$representative = [pscustomobject]@{
    Brand='Lotteria'; Key='rep'; Name='리아 불고기'
    Price=5000; Weight=200; PriceChannel='store'
}
$newMenu = [pscustomobject]@{
    Brand='Lotteria'; Key='new'; Name=$menuName
    Price=$price.Price; Weight=220; PriceChannel=$price.Channel
}
$pending = [pscustomobject]@{ Brand='Lotteria'; Key='new'; Name=$menuName }
$comparison = Get-ComparisonDetails -PendingItems @($pending) `
    -CurrentItems @($representative, $newMenu) -SkipExternalNutrition
$details = @($comparison['Lotteria|new'])
if ($details.Count -ne 3) { throw 'The expected price, weight, and unit-price lines were not produced.' }

$outputDirectory = Join-Path $projectRoot 'artifacts\test-results'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$checkedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
$pricePath = Join-Path $outputDirectory 'naver-blog-price.txt'
$comparisonPath = Join-Path $outputDirectory 'menu-comparison.txt'
@(
    '테스트용 검색 요약문 결과 (실제 Naver API 요청 없음)'
    "실행 시각: $checkedAt"
    ('검색어: {0}' -f (Get-NaverBlogPriceQuery -MenuName $menuName))
    ('첫 페이지 모의 검색 결과: {0}건' -f $blogItems.Count)
    ('선택된 단품 가격: {0:N0}원' -f $price.Price)
    ('같은 가격이 나온 결과: {0}건' -f $price.Count)
    ('판매 채널: {0}' -f $price.Channel)
    '출처: 테스트용 example.test URL'
) | Set-Content -LiteralPath $pricePath -Encoding UTF8
@(
    '테스트용 메뉴 비교 결과 (실제 판매 가격 아님)'
    "실행 시각: $checkedAt"
    ('대표 메뉴: {0}, 단품 {1:N0}원, {2}g' -f $representative.Name, $representative.Price, $representative.Weight)
    ('신메뉴: {0}, 단품 {1:N0}원, {2}g' -f $newMenu.Name, $newMenu.Price, $newMenu.Weight)
    $details
) | Set-Content -LiteralPath $comparisonPath -Encoding UTF8

Write-Output "Saved: $pricePath"
Write-Output "Saved: $comparisonPath"

if (-not [string]::IsNullOrWhiteSpace($LiveMenuName)) {
    $credentials = Get-NaverCredentials -ProjectRoot $projectRoot
    if (-not $credentials.Id -or -not $credentials.Secret) {
        throw 'NAVER_CLIENT_ID and NAVER_CLIENT_SECRET are required for the live result.'
    }
    $livePrice = Search-NaverBlogSinglePrice -MenuName $LiveMenuName `
        -ClientId $credentials.Id -ClientSecret $credentials.Secret
    $livePath = Join-Path $outputDirectory 'naver-blog-price-live.txt'
    $liveLines = @(
        '실제 NAVER API HUB 블로그 검색 요약문 추출 결과'
        '검색 요약문에서 추출한 값이며 현재 매장 판매가를 보증하지 않음'
        "실행 시각: $checkedAt"
        ('검색어: {0}' -f (Get-NaverBlogPriceQuery -MenuName $LiveMenuName))
        '탐색 범위: 첫 페이지 최대 10건'
    )
    if ($null -eq $livePrice) {
        $liveLines += '단품 가격: 확인되지 않음'
    } else {
        $liveLines += ('선택된 단품 가격: {0:N0}원' -f $livePrice.Price)
        $liveLines += ('같은 가격이 나온 결과: {0}건' -f $livePrice.Count)
        $liveLines += ('판매 채널: {0}' -f $livePrice.Channel)
        $liveLines += @($livePrice.Sources | ForEach-Object { "출처 URL: $_" })
    }
    $liveLines | Set-Content -LiteralPath $livePath -Encoding UTF8
    Write-Output "Saved: $livePath"
}
