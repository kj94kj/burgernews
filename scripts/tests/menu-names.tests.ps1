Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'NewMenuAlert.psm1') -Force
$module = Get-Module NewMenuAlert

function Assert-Equal($Expected, $Actual, [string]$Message) {
    if ($Expected -cne $Actual) { throw "$Message Expected=[$Expected] Actual=[$Actual]" }
}

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-menu-names-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null
try {
    $csv = Join-Path $testRoot 'burgerking.csv'
    @(
        [pscustomobject]@{menuNm='해장 와퍼'; imageDate='2026-12-04'},
        [pscustomobject]@{menuNm='해장와퍼'; imageDate='2026-12-04'},
        [pscustomobject]@{menuNm='해장와퍼 (L)'; imageDate='2026-12-04'}
    ) | Export-Csv -LiteralPath $csv -Encoding UTF8 -NoTypeInformation
    $items = @(& $module { param($p) Get-MenuItemsFromCsv -Path $p -Brand BurgerKing } $csv)
    Assert-Equal 2 $items.Count 'Spacing variants must merge while sizes remain distinct.'
    Assert-Equal '해장 와퍼' @($items | Where-Object Key -eq '해장와퍼')[0].Name 'Choose one source display name without changing identity.'
    $reversed = @(Import-Csv -LiteralPath $csv -Encoding UTF8)
    [array]::Reverse($reversed)
    $reversed | Export-Csv -LiteralPath $csv -Encoding UTF8 -NoTypeInformation
    $itemsAfter = @(& $module { param($p) Get-MenuItemsFromCsv -Path $p -Brand BurgerKing } $csv)
    Assert-Equal ($items.Name -join '|') ($itemsAfter.Name -join '|') 'API row order must not change display names.'
    Assert-Equal '무신사무진장 스모키치킨비프' (& $module {
        ConvertTo-MenuDisplayName -Name '무신사무진장 스모키치킨비프' -Brand Lotteria
    }) 'Source names must not require product-specific spelling overrides.'
    Assert-Equal '맥크리스피™ 버거' (& $module {
        ConvertTo-MenuDisplayName -Name '맥크리스피™   버거' -Brand McDonalds
    }) 'Display names must preserve trademarks.'

    # A previously unseen name must be normalized on write, without a migration
    # or any entry in a product-specific mapping table.
    $writePath = Join-Path $testRoot 'pending-new-menus.csv'
    & $module {
        param($p)
        Write-CsvState -Path $p -Rows @(
            [pscustomobject]@{Brand='BurgerKing';Key='한정 후추 버거';Name='한정 후추 버거';DiscoveredAt='2026-12-08'},
            [pscustomobject]@{Brand='BurgerKing';Key='한정후추버거';Name='한정후추버거';DiscoveredAt='2026-12-08'},
            [pscustomobject]@{Brand='BurgerKing';Key='한정후추버거 (L)';Name='한정후추버거 (L)';DiscoveredAt='2026-12-08'},
            [pscustomobject]@{Brand='Lotteria';Key='REP_A';Name='한정 후추 버거';DiscoveredAt='2026-12-08'},
            [pscustomobject]@{Brand='Lotteria';Key='REP_B';Name='한정후추버거';DiscoveredAt='2026-12-08'}
        )
    } $writePath
    $written = @(Import-Csv -LiteralPath $writePath -Encoding UTF8)
    Assert-Equal 4 $written.Count 'All state writes must merge spacing variants while keeping sizes, brands and product IDs distinct.'
    Assert-Equal 1 @($written | Where-Object { $_.Brand -eq 'BurgerKing' -and $_.Key -eq '한정후추버거' }).Count 'Previously unseen names must get a normalized persisted key.'

    # Same issue on consecutive collection days, using entirely new source names.
    $newState = Join-Path $testRoot 'unseen-state'
    @([pscustomobject]@{menuNm='한정 후추 버거';imageDate='2026-12-08'}) |
        Export-Csv -LiteralPath $csv -Encoding UTF8 -NoTypeInformation
    $result = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $newState -Now ([datetime]'2026-12-08') -NotifyExistingRecent -SkipTelegram -SkipExternalNutrition
    Assert-Equal 1 $result.NewCandidateCount 'An unseen product must be discovered normally.'
    @([pscustomobject]@{menuNm='한정후추버거';imageDate='2026-12-08'}) |
        Export-Csv -LiteralPath $csv -Encoding UTF8 -NoTypeInformation
    $result = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $newState -Now ([datetime]'2026-12-09') -SkipTelegram -SkipExternalNutrition
    Assert-Equal 'NoNewMenus' $result.Status 'A new spelling on a later day must not become a new product.'
    Assert-Equal 1 @(Import-Csv (Join-Path $newState 'known-menus.csv') -Encoding UTF8).Count 'The stored registry must keep only one product across source spelling changes.'

    $state = Join-Path $testRoot 'state'
    New-Item -ItemType Directory -Path $state | Out-Null
    @(
        [pscustomobject]@{Brand='BurgerKing';Key='해장 와퍼';Name='해장 와퍼';FirstSeen='2026-12-07';LastSeen='2026-12-07';ReleaseDate='2026-12-04';EverNewTag=''},
        [pscustomobject]@{Brand='BurgerKing';Key='해장와퍼';Name='해장와퍼';FirstSeen='2026-12-08';LastSeen='2026-12-08';ReleaseDate='2026-12-04';EverNewTag=''}
    ) | Export-Csv (Join-Path $state 'known-menus.csv') -Encoding UTF8 -NoTypeInformation
    @(
        [pscustomobject]@{Brand='BurgerKing';Key='해장 와퍼';Name='해장 와퍼';ReleaseDate='2026-12-04';DiscoveredAt='2026-12-07'},
        [pscustomobject]@{Brand='BurgerKing';Key='해장와퍼';Name='해장와퍼';ReleaseDate='2026-12-04';DiscoveredAt='2026-12-08'}
    ) | Export-Csv (Join-Path $state 'pending-new-menus.csv') -Encoding UTF8 -NoTypeInformation
    @(
        [pscustomobject]@{Brand='BurgerKing';Key='해장 와퍼';Name='해장 와퍼';InitialNotifiedAt='2026-12-07';PriceCompared='Y';WeightCompared='N';NewPrice='7900';NewPriceChannel='store';NewPriceSource='https://example.test/price';NewWeight='382'},
        [pscustomobject]@{Brand='BurgerKing';Key='해장와퍼';Name='해장와퍼';InitialNotifiedAt='2026-12-08';PriceCompared='N';WeightCompared='Y';NewPrice='';NewPriceChannel='';NewPriceSource='';NewWeight=''}
    ) | Export-Csv (Join-Path $state 'pending-comparisons.csv') -Encoding UTF8 -NoTypeInformation
    @(
        [pscustomobject]@{Brand='BurgerKing';Key='해장 와퍼';Name='해장 와퍼';EndDate='2026-12-10';NotifiedAt='2026-12-09'},
        [pscustomobject]@{Brand='BurgerKing';Key='해장와퍼';Name='해장와퍼';EndDate='2026-12-10';NotifiedAt='2026-12-09'},
        [pscustomobject]@{Brand='BurgerKing';Key='해장와퍼';Name='해장와퍼';EndDate='2026-12-20';NotifiedAt='2026-12-19'}
    ) | Export-Csv (Join-Path $state 'ending-alerted.csv') -Encoding UTF8 -NoTypeInformation
    & $module { param($p) Update-MenuNameState -StateDirectory $p } $state
    $known = @(Import-Csv (Join-Path $state 'known-menus.csv') -Encoding UTF8)
    Assert-Equal 1 $known.Count 'Legacy known names must merge.'
    Assert-Equal '2026-12-07' $known[0].FirstSeen 'Original discovery must be preserved.'
    Assert-Equal '2026-12-08' $known[0].LastSeen 'Latest observation must be preserved.'
    $comparison = @(Import-Csv (Join-Path $state 'pending-comparisons.csv') -Encoding UTF8)
    Assert-Equal 1 $comparison.Count 'Comparison updates must not duplicate the product.'
    Assert-Equal 'Y' $comparison[0].PriceCompared 'Already sent price flags must survive merging.'
    Assert-Equal 'Y' $comparison[0].WeightCompared 'Already sent weight flags must survive merging.'
    Assert-Equal '7900' $comparison[0].NewPrice 'Cached prices must survive merging.'
    Assert-Equal 'store' $comparison[0].NewPriceChannel 'Cached price channels must stay attached.'
    Assert-Equal 'https://example.test/price' $comparison[0].NewPriceSource 'Cached price sources must stay attached.'
    Assert-Equal '382' $comparison[0].NewWeight 'Cached weights must survive merging.'
    Assert-Equal 2 @(Import-Csv (Join-Path $state 'ending-alerted.csv') -Encoding UTF8).Count 'Different ending dates must remain distinct.'
    $backupCount = @(Get-ChildItem (Join-Path $state 'backups') -Directory).Count
    & $module { param($p) Update-MenuNameState -StateDirectory $p } $state
    Assert-Equal $backupCount @(Get-ChildItem (Join-Path $state 'backups') -Directory).Count 'Migration must be idempotent.'

    # Deliver a migrated pending product once, then change the source spelling.
    @([pscustomobject]@{menuNm='해장 와퍼';imageDate='2026-12-04'}) |
        Export-Csv -LiteralPath $csv -Encoding UTF8 -NoTypeInformation
    $result = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $state -Now ([datetime]'2026-12-08') -SkipTelegram -SkipExternalNutrition
    Assert-Equal 'Simulated' $result.Status 'Migrated pending menus must still be deliverable.'
    Assert-Equal 1 ([regex]::Matches($result.Message, '• 해장 와퍼')).Count 'A pending product must appear only once.'
    @([pscustomobject]@{menuNm='해장와퍼';imageDate='2026-12-04'}) |
        Export-Csv -LiteralPath $csv -Encoding UTF8 -NoTypeInformation
    $result = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $state -Now ([datetime]'2026-12-09') -SkipTelegram -SkipExternalNutrition
    Assert-Equal 'NoNewMenus' $result.Status 'Spacing changes must not trigger another new-menu alert.'
    Write-Output 'All menu name tests passed.'
} finally {
    $resolvedRoot = [IO.Path]::GetFullPath($testRoot)
    $resolvedTemp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if ($resolvedRoot.StartsWith($resolvedTemp, [StringComparison]::OrdinalIgnoreCase) -and
        [IO.Path]::GetFileName($resolvedRoot).StartsWith('burgernews-menu-names-')) {
        Remove-Item -LiteralPath $resolvedRoot -Recurse -Force
    }
}
