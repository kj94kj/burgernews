Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptsDirectory = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $scriptsDirectory 'MenuComparison.psm1') -Force
function Assert-Equal($Expected, $Actual) {
    if ($Expected -ne $Actual) { throw "Expected [$Expected], actual [$Actual]" }
}
function Assert-Throws([scriptblock]$Action) {
    $threw = $false
    try { & $Action } catch { $threw = $true }
    if (-not $threw) { throw 'Expected rejection of invalid nutrition response.' }
}
$json = Get-Content (Join-Path $PSScriptRoot 'fixtures/mcdonalds-nutrition.json') -Raw -Encoding UTF8
$weights = Get-McDonaldsWeights -Json $json
Assert-Equal 3 $weights.Count
Assert-Equal 223 $weights['빅맥']
Assert-Equal 268 $weights['크리스마스트러플치즈버거']
Assert-Equal 278 $weights['크리스마스핫트러플치즈버거']

# Synthetic adversarial rows: category is authoritative even when names are identical.
$data = $json | ConvertFrom-Json
$data.resultObject.list += @(
    [pscustomobject]@{menuGroup='세트메뉴';menuName='빅맥®';nutritionFacts='중량;999g,열량;999Kcal'},
    [pscustomobject]@{menuGroup='해피밀';menuName='크리스마스 트러플 치즈 버거';nutritionFacts='중량;888g'},
    [pscustomobject]@{menuGroup='단품';menuName='빅맥®';nutritionFacts='중량;777g'},
    [pscustomobject]@{menuGroup='버거';menuName='단위 오류';nutritionFacts='중량;425ml,단백질;27g'},
    [pscustomobject]@{menuGroup='버거';menuName='중량 없음';nutritionFacts='열량;582Kcal,단백질;27g'},
    [pscustomobject]@{menuGroup='버거';menuName='잘못된 중량';nutritionFacts='중량;0g'},
    [pscustomobject]@{menuGroup='버거';menuName='중복 중량';nutritionFacts='중량;200g,중량;300g'},
    [pscustomobject]@{menuGroup='버거';menuName='소수 중량';nutritionFacts='중량;123.5g,열량;200Kcal'}
)
$weights = Get-McDonaldsWeights -Json ($data | ConvertTo-Json -Depth 10)
Assert-Equal 4 $weights.Count
Assert-Equal 223 $weights['빅맥']
Assert-Equal 268 $weights['크리스마스트러플치즈버거']
Assert-Equal 123.5 $weights['소수중량']
$data.resultObject.list += [pscustomobject]@{menuGroup='버거';menuName='빅 맥';nutritionFacts='중량;224g'}
$weights = Get-McDonaldsWeights -Json ($data | ConvertTo-Json -Depth 10) -WarningAction SilentlyContinue
Assert-Equal $false $weights.ContainsKey('빅맥')
Assert-Throws { Get-McDonaldsWeights -Json '{"resultCode":500,"resultObject":{"list":[]}}' }
Assert-Throws { Get-McDonaldsWeights -Json '{"resultCode":100,"resultObject":{}}' }
Assert-Throws { Get-McDonaldsWeights -Json '{"resultCode":100,"resultObject":{"totalCount":2,"list":[{}]}}' }

# Exercise the real request branch using an HTTP stub, not the injected-JSON branch.
$comparisonModule = Get-Module MenuComparison
& $comparisonModule {
    param($responseJson)
    $script:TestNutritionJson = $responseJson
    $script:TestRequestCount = 0
    function script:Invoke-WebRequest {
        param($Uri, [switch]$UseBasicParsing, $Headers, $TimeoutSec, $ErrorAction)
        if ($Uri -ne 'https://www.mcdonalds.co.kr/api/v1/kor/product/nutrition') { throw "Wrong API: $Uri" }
        $script:TestRequestCount++
        [pscustomobject]@{Content=$script:TestNutritionJson}
    }
} $json
$rep = [pscustomobject]@{Brand='McDonalds';Key='rep';Name='빅맥®';Weight=$null;Price=5700;PriceChannel='unknown'}
$new = [pscustomobject]@{Brand='McDonalds';Key='new';Name='크리스마스 트러플 치즈 버거';Weight=$null;Price=8500;PriceChannel='unknown'}
$pending = @([pscustomobject]@{Brand='McDonalds';Key='new';Name=$new.Name})
$details = Get-ComparisonDetails -PendingItems $pending -CurrentItems @($rep,$new) -Kind Weight
Assert-Equal 268 $new.Weight
Assert-Equal 223 $rep.Weight
Assert-Equal $true (($details['McDonalds|new'] -join ' ').Contains('+45g, +20.2%'))
Assert-Equal 1 (& $comparisonModule { $script:TestRequestCount })
& $comparisonModule { Remove-Item Function:Invoke-WebRequest }

Import-Module (Join-Path $scriptsDirectory 'NewMenuAlert.psm1') -Force
$alertModule = Get-Module NewMenuAlert
& $alertModule {
    function script:Get-NaverCredentials { @{Id='';Secret=''} }
    function script:Send-TelegramMessage { throw 'Collection must not send notifications.' }
}
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('burger-news-mcd-nutrition-' + [guid]::NewGuid().ToString('N'))
try {
    [IO.Directory]::CreateDirectory($testRoot) | Out-Null
    $csv = Join-Path $testRoot 'mcdonalds.csv'
    $state = Join-Path $testRoot 'state'
    @(
        [pscustomobject]@{'메뉴 이름'='빅맥®';openTimeStart='2020.January.1st 00:00';openTimeEnd='';price=5700;priceChannel='unknown'},
        [pscustomobject]@{'메뉴 이름'='크리스마스 트러플 치즈 버거';openTimeStart='2026.November.26th 00:12';openTimeEnd='2026.December.27th 23:11';price=8500;priceChannel='unknown'},
        [pscustomobject]@{'메뉴 이름'='크리스마스 핫 트러플 치즈 버거';openTimeStart='2026.November.26th 00:12';openTimeEnd='2026.December.27th 23:11';price=9100;priceChannel='unknown'}
    ) | Export-Csv $csv -NoTypeInformation -Encoding UTF8
    # Reproduce Pending records from standalone collection with no pending alert queue.
    $arguments = @{McDonaldsCsv=$csv;StateDirectory=$state;CollectOnly=$true;SkipExternalNutrition=$true;Now=[datetime]'2026-12-14'}
    $null = Invoke-PriceComparisonAlert @arguments
    Assert-Equal 2 @(Import-Csv (Join-Path $state 'menu-records.csv') | Where-Object Status -eq Pending).Count
    Assert-Equal $false (Test-Path (Join-Path $state 'pending-comparisons.csv'))
    $result = Invoke-PriceComparisonAlert @arguments -NutritionJsonByBrand @{McDonalds=$json}
    Assert-Equal 'Collected' $result.Status
    Assert-Equal $false $result.Sent
    $records = @(Import-Csv (Join-Path $state 'menu-records.csv'))
    Assert-Equal 2 $records.Count
    Assert-Equal 2 @($records | Where-Object Status -eq Complete).Count
    $normal = @($records | Where-Object Name -eq '크리스마스 트러플 치즈 버거')[0]
    $hot = @($records | Where-Object Name -eq '크리스마스 핫 트러플 치즈 버거')[0]
    Assert-Equal 268 $normal.NewWeightG
    Assert-Equal 278 $hot.NewWeightG
    Assert-Equal 223 $normal.RepresentativeWeightG
    Assert-Equal 3172 $normal.NewPricePer100g
    Assert-Equal 3273 $hot.NewPricePer100g
    Assert-Equal 2556 $normal.RepresentativePricePer100g
    Assert-Equal $false (Test-Path (Join-Path $state 'notification.json'))
    Assert-Equal $false (Test-Path (Join-Path $state 'pending-comparisons.csv'))
    $null = Invoke-PriceComparisonAlert @arguments
    Assert-Equal 2 @(Import-Csv (Join-Path $state 'menu-records.csv') | Where-Object Status -eq Complete).Count

    # A missing price is searched once per day, even without pending notifications.
    $missingCsv = Join-Path $testRoot 'missing-prices.csv'
    Import-Csv $csv | Select-Object * -ExcludeProperty price | Export-Csv $missingCsv -NoTypeInformation -Encoding UTF8
    $retryState = Join-Path $testRoot 'price-retry'
    & $alertModule {
        $script:PriceProbeCalls = 0
        $script:PricesAvailable = $false
        function script:Get-NaverCredentials { @{Id='test';Secret='test'} }
        function script:Search-NaverBlogSinglePrice {
            param($MenuName,$ClientId,$ClientSecret)
            $script:PriceProbeCalls++
            if (-not $script:PricesAvailable) { return $null }
            $price = switch ($MenuName) {
                '빅맥®' { 5700 }
                '크리스마스 트러플 치즈 버거' { 8500 }
                '크리스마스 핫 트러플 치즈 버거' { 9100 }
            }
            [pscustomobject]@{Price=$price;Channel='unknown';Sources=@('https://example.com/test-price')}
        }
    }
    $retryArguments = @{McDonaldsCsv=$missingCsv;StateDirectory=$retryState;CollectOnly=$true;
        SkipExternalNutrition=$true;NutritionJsonByBrand=@{McDonalds=$json};Now=[datetime]'2026-12-14'}
    $null = Invoke-PriceComparisonAlert @retryArguments
    Assert-Equal 3 (& $alertModule { $script:PriceProbeCalls })
    Assert-Equal 2 @(Import-Csv (Join-Path $retryState 'menu-records.csv') | Where-Object Status -eq Pending).Count
    $null = Invoke-PriceComparisonAlert @retryArguments
    Assert-Equal 3 (& $alertModule { $script:PriceProbeCalls })
    & $alertModule { $script:PricesAvailable=$true }
    $retryArguments.Now = [datetime]'2026-12-15'
    $null = Invoke-PriceComparisonAlert @retryArguments
    Assert-Equal 6 (& $alertModule { $script:PriceProbeCalls })
    Assert-Equal 2 @(Import-Csv (Join-Path $retryState 'menu-records.csv') | Where-Object Status -eq Complete).Count
    Assert-Equal $false (Test-Path (Join-Path $retryState 'pending-comparisons.csv'))
} finally {
    if ([IO.Directory]::Exists($testRoot)) { [IO.Directory]::Delete($testRoot, $true) }
}
Write-Output 'All McDonalds burger nutrition tests passed.'
