Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'NaverBlogPrice.psm1') -Force

function Assert-Equal($Expected, $Actual) {
    if ($Expected -ne $Actual) { throw "Expected [$Expected], actual [$Actual]" }
}
function New-Result([string]$Title, [string]$Description) {
    [pscustomobject]@{ title=$Title; description=$Description; link='https://example.com/post' }
}

Assert-Equal '빅아치버거 단품 가격' (Get-NaverBlogPriceQuery -MenuName '빅아치™')
Assert-Equal '불고기버거 단품 가격' (Get-NaverBlogPriceQuery -MenuName '불고기버거')
$items = @(
    (New-Result '<b>빅아치버거</b>' '매장 <b>단품</b> 가격 8,900원, 세트 11,200원'),
    (New-Result '빅아치버거' '매장 단품 가격 8,900원'),
    (New-Result '빅아치버거' '매장 단품 가격 9,900원'),
    (New-Result '다른 버거' '단품 가격 8,900원')
)
$found = Get-NaverSinglePrice -Items $items -MenuName '빅아치'
Assert-Equal 8900 $found.Price
Assert-Equal 2 $found.Count
Assert-Equal 'store' $found.Channel
Assert-Equal $null (Get-NaverSinglePrice -Items @() -MenuName '빅아치')
Assert-Equal $null (Get-NaverSinglePrice -Items @($items[0], $items[2]) -MenuName '빅아치')
Assert-Equal $null (Get-NaverSinglePrice -Items @((New-Result '빅아치버거' '세트 가격 10,900원')) -MenuName '빅아치')

$whopper = @(
    (New-Result '초콜릿 와퍼 후기' '초콜릿 와퍼 단품 가격 9,800원'),
    (New-Result '와퍼 가격' '버거킹 와퍼 단품 가격 7,400원')
)
Assert-Equal 7400 (Get-NaverSinglePrice -Items $whopper -MenuName '와퍼').Price

$eleven = @((1..10 | ForEach-Object { New-Result '빅아치버거' '단품 가격 8,900원' })) +
    @((New-Result '빅아치버거' '단품 가격 9,900원'))
Assert-Equal 10 (Get-NaverSinglePrice -Items $eleven -MenuName '빅아치').Count
Write-Output 'All Naver blog price tests passed.'
