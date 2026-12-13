Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'NewMenuAlert.psm1') -Force
$module = Get-Module NewMenuAlert
& $module {
    function script:Get-NaverCredentials { @{Id=''; Secret=''} }
    function script:Send-TelegramMessage { throw 'Collection must never send Telegram messages.' }
}
function Assert-Equal($Expected, $Actual) {
    if ($Expected -ne $Actual) { throw "Expected [$Expected], actual [$Actual]" }
}
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('burger-news-collection-' + [guid]::NewGuid().ToString('N'))
try {
    [IO.Directory]::CreateDirectory($testRoot) | Out-Null
    $mc = Join-Path $testRoot 'mcdonalds.csv'
    $bk = Join-Path $testRoot 'burgerking.csv'
    $lot = Join-Path $testRoot 'lotteria.csv'
    $state = Join-Path $testRoot 'state'
    @(
        [pscustomobject]@{'메뉴 이름'='빅맥®';openTimeStart='2020.January.1st 00:00';openTimeEnd='';price=5000;priceChannel='store';weightG=200},
        [pscustomobject]@{'메뉴 이름'='신제품 버거';openTimeStart='2026.December.1st 00:00';openTimeEnd='';price=6100;priceChannel='store';weightG=220},
        [pscustomobject]@{'메뉴 이름'='오래된 버거';openTimeStart='2020.January.1st 00:00';openTimeEnd='';price=4000;priceChannel='store';weightG=150},
        [pscustomobject]@{'메뉴 이름'='종료된 버거';openTimeStart='2026.December.1st 00:00';openTimeEnd='2026.December.2nd 00:00';price=4000;priceChannel='store';weightG=150}
    ) | Export-Csv $mc -NoTypeInformation -Encoding UTF8
    @(
        [pscustomobject]@{menuNm='와퍼';imageDate='2020-01-01';price='';priceChannel='';weightG=''},
        [pscustomobject]@{menuNm='신제품 와퍼';imageDate='2026-12-01';price=6100;priceChannel='store';weightG=''},
        [pscustomobject]@{menuNm='신제품 와퍼(L)';imageDate='2026-12-01';price=8000;priceChannel='store';weightG=400}
    ) | Export-Csv $bk -NoTypeInformation -Encoding UTF8
    @([pscustomobject]@{menuCd='rep';menuNm='불고기버거';price=5000;newTag='N';weightG=200}) |
        Export-Csv $lot -NoTypeInformation -Encoding UTF8
    $nutrition = '{"body":{"allNutrientList":[{"menuNm":"와퍼","weight":"286"},{"menuNm":"신제품 와퍼","weight":"320"}]}}'
    $arguments = @{
        McDonaldsCsv=$mc; BurgerKingCsv=$bk; LotteriaCsv=$lot; StateDirectory=$state
        Now=[datetime]'2026-12-08'; CollectOnly=$true; SkipExternalNutrition=$true
        NutritionJsonByBrand=@{BurgerKing=$nutrition}
        BlogItemsByMenu=@{'와퍼'=@([pscustomobject]@{title='와퍼버거';description='단품 가격 5,000원';link='https://example.com/rep'})}
    }
    $result = Invoke-PriceComparisonAlert @arguments
    Assert-Equal 'Collected' $result.Status
    Assert-Equal $false $result.Sent
    Assert-Equal 2 $result.NewMenuCount
    Assert-Equal 3 $result.RepresentativeCount
    Assert-Equal $false (Test-Path (Join-Path $state 'pending-comparisons.csv'))
    Assert-Equal $false (Test-Path (Join-Path $state 'known-menus.csv'))
    Assert-Equal $false (Test-Path (Join-Path $state 'notification.json'))
    $records = @(Import-Csv (Join-Path $state 'menu-records.csv'))
    $new = @($records | Where-Object Brand -eq 'McDonalds')[0]
    Assert-Equal 1100 $new.PriceDifference
    Assert-Equal 22 ([decimal]$new.PriceChangePercent)
    Assert-Equal 20 $new.WeightDifferenceG
    Assert-Equal 10 ([decimal]$new.WeightChangePercent)
    Assert-Equal 2773 $new.NewPricePer100g
    Assert-Equal 'Complete' $new.Status
    Assert-Equal '' $new.InitialNotifiedAt
    $new = @($records | Where-Object Brand -eq 'BurgerKing')[0]
    # The unlabelled search price of the representative is a standard store price.
    Assert-Equal 1100 $new.PriceDifference
    Assert-Equal 'store' $new.RepresentativePriceChannel
    Assert-Equal 320 $new.NewWeightG
    Assert-Equal 286 $new.RepresentativeWeightG
    Assert-Equal 'https://example.com/rep' $new.RepresentativePriceSource
    Assert-Equal 3 @(Import-Csv (Join-Path $state 'representative-menus.csv')).Count

    # A repeat with unavailable nutrition/search retains cached facts, without duplicate rows.
    $arguments.NutritionJsonByBrand = @{}
    $arguments.BlogItemsByMenu = @{}
    $result = Invoke-PriceComparisonAlert @arguments
    $records = @(Import-Csv (Join-Path $state 'menu-records.csv'))
    Assert-Equal 2 $records.Count
    $new = @($records | Where-Object Brand -eq 'BurgerKing')[0]
    Assert-Equal 320 $new.NewWeightG
    Assert-Equal 'https://example.com/rep' $new.RepresentativePriceSource

    # Registering a new alert after independent collection must preserve collected facts.
    $null = Invoke-NewMenuAlert -McDonaldsCsv $mc -StateDirectory $state -NotifyExistingRecent `
        -Now ([datetime]'2026-12-08') -SkipTelegram -SkipExternalNutrition
    $new = @(Import-Csv (Join-Path $state 'menu-records.csv') | Where-Object Name -eq '신제품 버거')[0]
    Assert-Equal '6100' $new.NewPrice
    Assert-Equal '220' $new.NewWeightG

    # A failed request must not prevent a successful retry on the same day.
    & $module {
        function script:Get-NaverCredentials { @{Id='test'; Secret='test'} }
        function script:Search-NaverBlogSinglePrice { throw 'Simulated connection failure' }
    }
    $arguments.StateDirectory = Join-Path $testRoot 'connection-state'
    $null = Invoke-PriceComparisonAlert @arguments -WarningAction SilentlyContinue
    Assert-Equal 0 @(Import-Csv (Join-Path $arguments.StateDirectory 'naver-price-attempts.csv')).Count
    # Earlier ten-result attempts must not suppress today's expanded search.
    [pscustomobject]@{Date='2026-12-08';Brand='BurgerKing';MenuName='와퍼'} |
        Export-Csv (Join-Path $arguments.StateDirectory 'naver-price-attempts.csv') -NoTypeInformation -Encoding UTF8
    & $module { function script:Get-NaverCredentials { @{Id=''; Secret=''} } }
    $arguments.BlogItemsByMenu = @{'와퍼'=@([pscustomobject]@{title='와퍼버거';description='단품 가격 5,000원';link='https://example.com/retry'})}
    $null = Invoke-PriceComparisonAlert @arguments
    $rep = @(Import-Csv (Join-Path $arguments.StateDirectory 'representative-menus.csv') | Where-Object Brand -eq 'BurgerKing')[0]
    Assert-Equal '5000' $rep.Price

    # Collection leaves pending notification state intact; the alert still sends cached values later.
    $alertState = Join-Path $testRoot 'alert-state'
    $null = Invoke-NewMenuAlert -McDonaldsCsv $mc -StateDirectory $alertState -NotifyExistingRecent `
        -Now ([datetime]'2026-12-08') -SkipTelegram -SkipExternalNutrition
    $pendingPath = Join-Path $alertState 'pending-comparisons.csv'
    $before = [IO.File]::ReadAllText($pendingPath)
    $null = Invoke-PriceComparisonAlert -McDonaldsCsv $mc -StateDirectory $alertState -CollectOnly `
        -Now ([datetime]'2026-12-08') -SkipExternalNutrition
    Assert-Equal $before ([IO.File]::ReadAllText($pendingPath))
    $result = Invoke-PriceComparisonAlert -McDonaldsCsv $mc -StateDirectory $alertState `
        -Now ([datetime]'2026-12-08') -SkipTelegram -SkipExternalNutrition
    Assert-Equal $true $result.Sent
    Assert-Equal $true $result.Message.Contains('1,100')
    Write-Output 'All standalone comparison collection tests passed.'
} finally {
    if ([IO.Directory]::Exists($testRoot)) { [IO.Directory]::Delete($testRoot, $true) }
}
