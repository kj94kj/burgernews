Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'MenuComparison.psm1') -Force

function Assert-Contains([string]$Text, [string]$Expected) {
    if (-not $Text.Contains($Expected)) { throw "Missing [$Expected] in [$Text]" }
}
function Assert-Equal($Expected, $Actual) {
    if ($Expected -ne $Actual) { throw "Expected [$Expected], actual [$Actual]" }
}
function New-TestMenu([string]$Brand, [string]$Key, [string]$Name, $Price, $Weight, [string]$PriceChannel) {
    [pscustomobject]@{
        Brand = $Brand; Key = $Key; Name = $Name; Price = $Price
        Weight = $Weight; PriceChannel = $PriceChannel
    }
}

$nutrition = @'
<table><tr><th>구분</th><th>제품명</th><th>알레르기</th><th>중량(g)</th></tr>
<tr><td rowspan="2">버거메뉴</td><td>리아 불고기</td><td>밀, 대두</td><td>200</td></tr>
<tr><td>신제품 버거</td><td>밀, 대두</td><td>220</td></tr></table>
'@
$reference = New-TestMenu 'Lotteria' 'rep' '리아 불고기' 5000 $null 'lotteeatz-brand-page'
$new = New-TestMenu 'Lotteria' 'new' '신제품 버거' 6100 $null 'lotteeatz-brand-page'
$pending = @([pscustomobject]@{Brand='Lotteria'; Key='new'; Name='신제품 버거'})
$details = Get-ComparisonDetails -PendingItems $pending -CurrentItems @($reference, $new) `
    -NutritionHtmlByBrand @{Lotteria=$nutrition} -SkipExternalNutrition
$text = $details['Lotteria|new'] -join "`n"
Assert-Contains $text '+1,100원, +22.0%'
Assert-Contains $text '리아 불고기 5,000원 대비'
Assert-Contains $text '리아 불고기 200g 대비'
Assert-Contains $text '리아 불고기 2,500원 대비'
Assert-Contains $text '+20g, +10.0%'
Assert-Contains $text '100g당 2,773원'
Assert-Contains $text '+10.9%'

$new.Price = 4900
$new.Weight = 199
$details = Get-ComparisonDetails -PendingItems $pending -CurrentItems @($reference, $new) -SkipExternalNutrition
$text = $details['Lotteria|new'] -join "`n"
Assert-Contains $text '-100원, -2.0%'
$reference.Weight = 200
$text = (Get-ComparisonDetails -PendingItems $pending -CurrentItems @($reference, $new) -SkipExternalNutrition)['Lotteria|new'] -join "`n"
Assert-Contains $text '-1g, -0.5%'
$new.Price = 6100
$new.Weight = $null
$reference.Weight = $null

# An unavailable weight removes only weight-dependent comparisons.
$details = Get-ComparisonDetails -PendingItems $pending -CurrentItems @($reference, $new) -SkipExternalNutrition
$text = $details['Lotteria|new'] -join "`n"
Assert-Contains $text '+1,100원, +22.0%'
Assert-Equal $false ($text.Contains('중량'))
Assert-Equal $false ($text.Contains('100g당'))

# Missing price leaves the weight comparison, and nothing is fabricated.
$new.Price = $null
$details = Get-ComparisonDetails -PendingItems $pending -CurrentItems @($reference, $new) `
    -NutritionHtmlByBrand @{Lotteria=$nutrition} -SkipExternalNutrition
$text = $details['Lotteria|new'] -join "`n"
Assert-Contains $text '+20g, +10.0%'
Assert-Equal $false ($text.Contains('가격'))

Assert-Equal $false ($text.Contains('100g당'))
$new.Weight = $null
$reference.Weight = $null
$details = Get-ComparisonDetails -PendingItems $pending -CurrentItems @($reference, $new) -SkipExternalNutrition
Assert-Equal $false $details.ContainsKey('Lotteria|new')

# A price from another channel must never be compared.
$mcdReference = New-TestMenu 'McDonalds' 'rep' '빅맥®' 5000 200 'store'
$mcdNew = New-TestMenu 'McDonalds' 'new' '신제품 버거' 6100 220 'delivery'
$mcdPending = @([pscustomobject]@{Brand='McDonalds'; Key='new'; Name='신제품 버거'})
$details = Get-ComparisonDetails -PendingItems $mcdPending -CurrentItems @($mcdReference, $mcdNew) -SkipExternalNutrition
$text = $details['McDonalds|new'] -join "`n"
Assert-Contains $text '+20g, +10.0%'
Assert-Contains $text '가격 6,100원'
Assert-Contains $text '빅맥 200g 대비'
Assert-Equal $false ($text.Contains('대비 +1,100원'))

# An unlabelled search price can be shown without implying a matching sales channel.
$mcdNew.PriceChannel = 'unknown'
$details = Get-ComparisonDetails -PendingItems $mcdPending -CurrentItems @($mcdReference, $mcdNew) -SkipExternalNutrition
$text = $details['McDonalds|new'] -join "`n"
Assert-Contains $text '가격 6,100원'
Assert-Equal $false ($text.Contains('대비 +1,100원'))
$mcdNew.PriceChannel = 'delivery'

# A manually entered Lotteria price must also match the official page channel.
$reference.Price = 5000
$reference.PriceChannel = 'lotteeatz-brand-page'
$new.Price = 6100
$new.PriceChannel = 'delivery'
$new.Weight = 220
$reference.Weight = 200
$details = Get-ComparisonDetails -PendingItems $pending -CurrentItems @($reference, $new) -SkipExternalNutrition
$text = $details['Lotteria|new'] -join "`n"
Assert-Contains $text '가격 6,100원'
Assert-Equal $false ($text.Contains('대비 +1,100원'))
$new.Price = $null
$new.Weight = $null
$reference.Weight = $null

# Burger King's official menu popup uses BKR0347 allNutrientList.
$burgerKingNutrition = @'
{"header":{"result":true},"body":{"allNutrientList":[
  {"menuNm":"와퍼","weight":"286"},
  {"menuNm":"신제품 와퍼","weight":"320"},
  {"menuNm":"와퍼 세트","weight":"-"}
]}}
'@
$bkReference = New-TestMenu 'BurgerKing' 'rep' '와퍼' $null $null ''
$bkNew = New-TestMenu 'BurgerKing' 'new' '신제품 와퍼' $null $null ''
$bkPending = @([pscustomobject]@{Brand='BurgerKing'; Key='new'; Name='신제품 와퍼'})
$details = Get-ComparisonDetails -PendingItems $bkPending -CurrentItems @($bkReference, $bkNew) `
    -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition} -SkipExternalNutrition
$text = $details['BurgerKing|new'] -join "`n"
Assert-Contains $text '중량 320g'
Assert-Contains $text '와퍼 286g 대비'
Assert-Contains $text '+34g, +11.9%'
Assert-Equal $false ($text.Contains('가격'))
$bkNew.Weight = $null
$bkReference.Weight = $null
$details = Get-ComparisonDetails -PendingItems $bkPending -CurrentItems @($bkReference, $bkNew) -SkipExternalNutrition
Assert-Equal $false $details.ContainsKey('BurgerKing|new')

# The actual alert path includes comparisons without altering candidate detection.
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'NewMenuAlert.psm1') -Force
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('burger-news-comparison-tests-' + [guid]::NewGuid().ToString('N'))
try {
    [IO.Directory]::CreateDirectory($testRoot) | Out-Null
    $csvPath = Join-Path $testRoot 'lotteria.csv'
    $statePath = Join-Path $testRoot 'state'
    @([pscustomobject]@{menuCd='rep';menuNm='리아 불고기';price='5,000원';newTag='N'}) |
        Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding UTF8
    $null = Invoke-NewMenuAlert -LotteriaCsv $csvPath -StateDirectory $statePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition
    @(
        [pscustomobject]@{menuCd='rep';menuNm='리아 불고기';price='5,000원';newTag='N'},
        [pscustomobject]@{menuCd='new';menuNm='신제품 버거';price='6,100원';newTag='Y'}
    ) | Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding UTF8
    $result = Invoke-NewMenuAlert -LotteriaCsv $csvPath -StateDirectory $statePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -NutritionHtmlByBrand @{Lotteria=$nutrition}
    Assert-Equal 1 $result.NewCandidateCount
    Assert-Contains $result.Message '+20g, +10.0%'
    Assert-Equal $false ($result.Message.Contains('가격'))
    $result = Invoke-PriceComparisonAlert -LotteriaCsv $csvPath -StateDirectory $statePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -NutritionHtmlByBrand @{Lotteria=$nutrition}
    Assert-Contains $result.Message '+1,100원, +22.0%'
    Assert-Contains $result.Message '+10.9%'
    $result = Invoke-PriceComparisonAlert -LotteriaCsv $csvPath -StateDirectory $statePath `
        -Now ([datetime]'2026-12-07') -SkipTelegram -SkipExternalNutrition
    Assert-Equal 'NoPendingComparisons' $result.Status
    $record = @(Import-Csv (Join-Path $statePath 'menu-records.csv') | Where-Object Key -eq 'new')[0]
    Assert-Equal 'Complete' $record.Status
    Assert-Equal '6100' $record.NewPrice
    Assert-Equal '220' $record.NewWeightG
    Assert-Equal '1100' $record.PriceDifference
    Assert-Equal '22.0' ('{0:0.0}' -f [decimal]$record.PriceChangePercent)
    Assert-Equal '2773' $record.NewPricePer100g
    Assert-Equal '10.9' ('{0:0.0}' -f [decimal]$record.UnitPriceChangePercent)

    $bkCsvPath = Join-Path $testRoot 'burgerking.csv'
    $bkStatePath = Join-Path $testRoot 'bk-state'
    @([pscustomobject]@{menuCd='rep';menuNm='와퍼';imageDate='2026-11-01';newTag='N'}) |
        Export-Csv -LiteralPath $bkCsvPath -NoTypeInformation -Encoding UTF8
    $null = Invoke-NewMenuAlert -BurgerKingCsv $bkCsvPath -StateDirectory $bkStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition
    @(
        [pscustomobject]@{menuCd='rep';menuNm='와퍼';imageDate='2026-11-01';newTag='N'},
        [pscustomobject]@{menuCd='new';menuNm='신제품 와퍼';imageDate='2026-12-06';newTag='Y'}
    ) | Export-Csv -LiteralPath $bkCsvPath -NoTypeInformation -Encoding UTF8
    $result = Invoke-NewMenuAlert -BurgerKingCsv $bkCsvPath -StateDirectory $bkStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition}
    Assert-Equal 1 $result.NewCandidateCount
    Assert-Contains $result.Message '+34g, +11.9%'
    Assert-Equal $false ($result.Message.Contains('100g당'))
    $record = @(Import-Csv (Join-Path $bkStatePath 'menu-records.csv') | Where-Object Key -eq '신제품와퍼')[0]
    Assert-Equal 'Pending' $record.Status
    Assert-Equal '' $record.NewPrice
    Assert-Equal '320' $record.NewWeightG

    # Search immediately after the new-menu alert, then wait a day after a miss.
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $bkStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition} `
        -BlogItemsByMenu @{'와퍼'=@();'신제품 와퍼'=@()}
    Assert-Equal $false $result.Sent

    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $bkStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition} `
        -BlogItemsByMenu @{'와퍼'=@();'신제품 와퍼'=@()}
    Assert-Equal $false $result.Sent

    $blogItems = @{
        '와퍼' = @([pscustomobject]@{title='와퍼버거';description='매장 단품 가격 5,000원';link='https://example.com/whopper'})
        '신제품 와퍼' = @([pscustomobject]@{title='신제품 와퍼버거';description='매장 단품 가격 6,100원';link='https://example.com/new'})
    }
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $bkStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -BlogItemsByMenu $blogItems
    Assert-Equal $false $result.Sent
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $bkStatePath `
        -Now ([datetime]'2026-12-07') -SkipTelegram -SkipExternalNutrition `
        -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition} -BlogItemsByMenu $blogItems
    Assert-Contains $result.Message '비교 정보 업데이트'
    Assert-Contains $result.Message '+1,100원, +22.0%'
    Assert-Contains $result.Message '100g당 1,906원'
    Assert-Contains $result.Message '+9.0%'
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $bkStatePath `
        -Now ([datetime]'2026-12-08') -SkipTelegram -SkipExternalNutrition `
        -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition} -BlogItemsByMenu $blogItems
    Assert-Equal 'NoPendingComparisons' $result.Status
    $record = @(Import-Csv (Join-Path $bkStatePath 'menu-records.csv') | Where-Object Key -eq '신제품와퍼')[0]
    Assert-Equal 'Complete' $record.Status
    Assert-Equal '6100' $record.NewPrice
    Assert-Equal '320' $record.NewWeightG
    Assert-Equal '1906' $record.NewPricePer100g

    # A found price is cached while weight is missing; only weight is retried tomorrow.
    $weightStatePath = Join-Path $testRoot 'weight-state'
    @([pscustomobject]@{menuCd='rep';menuNm='와퍼';imageDate='2026-11-01';newTag='N'}) |
        Export-Csv -LiteralPath $bkCsvPath -NoTypeInformation -Encoding UTF8
    $null = Invoke-NewMenuAlert -BurgerKingCsv $bkCsvPath -StateDirectory $weightStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition
    @(
        [pscustomobject]@{menuCd='rep';menuNm='와퍼';imageDate='2026-11-01';newTag='N'},
        [pscustomobject]@{menuCd='new';menuNm='신제품 와퍼';imageDate='2026-12-06';newTag='Y'}
    ) | Export-Csv -LiteralPath $bkCsvPath -NoTypeInformation -Encoding UTF8
    $null = Invoke-NewMenuAlert -BurgerKingCsv $bkCsvPath -StateDirectory $weightStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $weightStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -BlogItemsByMenu $blogItems
    # Price alone does not send a follow-up; it waits for the weight and goes out as one message.
    Assert-Equal $false $result.Sent
    Assert-Equal 'WaitingForMissingData' $result.Status
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $weightStatePath `
        -Now ([datetime]'2026-12-07') -SkipTelegram -SkipExternalNutrition `
        -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition} `
        -BlogItemsByMenu @{'와퍼'=@();'신제품 와퍼'=@()}
    Assert-Contains $result.Message '+1,100원, +22.0%'
    Assert-Contains $result.Message '+34g, +11.9%'
    Assert-Contains $result.Message '100g당 1,906원'
    Assert-Equal '' ((Get-Content (Join-Path $weightStatePath 'naver-price-attempts.csv') -Raw).Trim())
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $weightStatePath `
        -Now ([datetime]'2026-12-08') -SkipTelegram -SkipExternalNutrition
    Assert-Equal 'NoPendingComparisons' $result.Status

    # Search prices without a channel label are standard store prices and are compared.
    $unknownStatePath = Join-Path $testRoot 'unknown-channel-state'
    @([pscustomobject]@{menuCd='rep';menuNm='와퍼';imageDate='2026-11-01';newTag='N'}) |
        Export-Csv -LiteralPath $bkCsvPath -NoTypeInformation -Encoding UTF8
    $null = Invoke-NewMenuAlert -BurgerKingCsv $bkCsvPath -StateDirectory $unknownStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition
    @(
        [pscustomobject]@{menuCd='rep';menuNm='와퍼';imageDate='2026-11-01';newTag='N'},
        [pscustomobject]@{menuCd='new';menuNm='신제품 와퍼';imageDate='2026-12-06';newTag='Y'}
    ) | Export-Csv -LiteralPath $bkCsvPath -NoTypeInformation -Encoding UTF8
    $null = Invoke-NewMenuAlert -BurgerKingCsv $bkCsvPath -StateDirectory $unknownStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -NutritionJsonByBrand @{BurgerKing=$burgerKingNutrition}
    $unknownNew = [pscustomobject]@{title='신제품 와퍼버거';description='단품 가격 6,100원';link='https://example.com/new'}
    $unknownRep = [pscustomobject]@{title='와퍼버거';description='단품 가격 5,000원';link='https://example.com/rep'}
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $unknownStatePath `
        -Now ([datetime]'2026-12-06') -SkipTelegram -SkipExternalNutrition `
        -BlogItemsByMenu @{'신제품 와퍼'=@($unknownNew);'와퍼'=@()}
    Assert-Contains $result.Message '가격 6,100원'
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $unknownStatePath `
        -Now ([datetime]'2026-12-07') -SkipTelegram -SkipExternalNutrition `
        -BlogItemsByMenu @{'신제품 와퍼'=@();'와퍼'=@($unknownRep)}
    Assert-Equal 'Simulated' $result.Status
    Assert-Contains $result.Message '와퍼 5,000원 대비 +1,100원, +22.0%'
    $storeRecord = @(Import-Csv (Join-Path $unknownStatePath 'menu-records.csv') | Where-Object Name -eq '신제품 와퍼')[0]
    Assert-Equal 'store' $storeRecord.NewPriceChannel
    Assert-Equal 'store' $storeRecord.RepresentativePriceChannel
    Assert-Equal '1100' $storeRecord.PriceDifference
    $result = Invoke-PriceComparisonAlert -BurgerKingCsv $bkCsvPath -StateDirectory $unknownStatePath `
        -Now ([datetime]'2026-12-08') -SkipTelegram -SkipExternalNutrition
    Assert-Equal 'NoPendingComparisons' $result.Status
} finally {
    if ([IO.Directory]::Exists($testRoot)) { [IO.Directory]::Delete($testRoot, $true) }
}

Write-Output 'All menu comparison tests passed.'
