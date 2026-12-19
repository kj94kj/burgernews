Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-Contains([string]$Text, [string]$Expected) {
    if (-not $Text.Contains($Expected)) { throw "Expected page to contain [$Expected]" }
}
function Assert-NotContains([string]$Text, [string]$Unexpected) {
    if ($Text.Contains($Unexpected)) { throw "Expected page not to contain [$Unexpected]" }
}

$root = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-site-' + [guid]::NewGuid().ToString('N'))
$state = Join-Path $root 'state'
$reports = Join-Path $root 'reports'
$site = Join-Path $root 'docs'
$utf8 = [Text.UTF8Encoding]::new($false)
New-Item -ItemType Directory -Force -Path $state, (Join-Path $reports 'BurgerKing/a'), (Join-Path $reports 'BurgerKing/b') | Out-Null
try {
    # Sample values only; they do not describe a real menu.
    $report = [ordered]@{
        menuKey = 'BurgerKing|sample'; brand = 'BurgerKing'; menuName = '샘플 <버거>'; representativeMenuName = '기준버거'
        generatedAt = '2026-12-01T09:30:00+09:00'; status = 'success'
        newMenu = [ordered]@{ priceWon = 9100; weightG = 278; priceChannel = 'store'
            officialDescription = '첫 줄<br>둘째 <b>줄</b>'; officialImageUrl = 'https://example.test/a.png'
            priceSource = 'https://example.test/private-source' }
        representative = [ordered]@{ priceWon = 5700; weightG = 300 }
        comparison = [ordered]@{ priceDifference = 3400; priceChangePercent = 59.6; weightDifference = -22
            weightChangePercent = -7.3; newPricePer100gWon = 3273; representativePricePer100gWon = 1900
            unitPriceChangePercent = 72.3; sameSalesChannelConfirmed = $true }
        priceComparisonWarnings = @()
        menuFeatures = '특징 본문'; priceAnalysis = '가격 본문'; weightAnalysis = '중량 본문'
        valueAnalysis = '가성비 본문'; overallAssessment = '종합 본문'
    }
    [IO.File]::WriteAllText((Join-Path $reports 'BurgerKing/a/report.json'), ($report | ConvertTo-Json -Depth 6), $utf8)
    $failed = [ordered]@{ menuKey = 'BurgerKing|other'; brand = 'BurgerKing'; menuName = '검토 대상'; status = 'needs_review' }
    [IO.File]::WriteAllText((Join-Path $reports 'BurgerKing/b/report.json'), ($failed | ConvertTo-Json), $utf8)
    $index = [ordered]@{ results = @(
        [ordered]@{ menuKey = 'BurgerKing|sample'; status = 'success'; publishedReport = 'BurgerKing/a/report.json' },
        [ordered]@{ menuKey = 'BurgerKing|other'; status = 'needs_review'; publishedReport = 'BurgerKing/b/report.json' },
        [ordered]@{ menuKey = 'BurgerKing|waiting'; status = 'waiting_for_data' }) }
    [IO.File]::WriteAllText((Join-Path $reports 'index.json'), ($index | ConvertTo-Json -Depth 6), $utf8)
    '"Brand","Key","ReleaseDate"', '"BurgerKing","sample","2026-11-20T00:00:00.0000000"' |
        Set-Content -LiteralPath (Join-Path $state 'menu-records.csv') -Encoding UTF8
    $contentPath = Join-Path $state 'menu-content.csv'
    '"Brand","Key","Role"', '"BurgerKing","sample","New"', '"BurgerKing","other","New"', '"BurgerKing","base","Representative"' |
        Set-Content -LiteralPath $contentPath -Encoding UTF8

    $builder = Join-Path (Split-Path -Parent $PSScriptRoot) 'build-site.ps1'
    $arguments = @{ StateDirectory = $state; ReportDirectory = $reports; OutputDirectory = $site; SkipTelegramLookup = $true; NoSupabase = $true }
    $null = & $builder @arguments -TelegramBotUsername 'sample_news_bot'
    $html = [IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)

    Assert-Contains $html '샘플 &lt;버거&gt;'
    Assert-Contains $html 'src="https://example.test/a.png"'
    Assert-Contains $html '첫 줄<br>둘째 줄'
    Assert-Contains $html '2026-11-20 출시'
    Assert-Contains $html '가격 (매장가)'
    Assert-Contains $html '9,100원'
    Assert-Contains $html '기준버거 5,700원보다 3,400원(+59.6%) 비쌈'
    Assert-Contains $html '기준버거 300g보다 22g(-7.3%) 가벼움'
    Assert-Contains $html '기준버거 1,900원 대비 +72.3%'
    Assert-Contains $html '<h3>종합 평가</h3><p>종합 본문</p>'
    Assert-Contains $html 'href="https://t.me/sample_news_bot?start=web"'
    Assert-Contains $html "텔레그램에서 'START BOT'을 눌러 주세요. 다음 날 오전 7시에 구독 확인 메시지가 오고"
    Assert-Contains $html '마지막 보고서 작성 2026-12-01'
    Assert-NotContains $html '검토 대상'
    Assert-NotContains $html 'private-source'
    if (-not (Test-Path -LiteralPath (Join-Path $site '.nojekyll'))) { throw '.nojekyll was not created.' }

    # Same input gives the same file, and files already in the folder are left alone.
    [IO.File]::WriteAllText((Join-Path $site 'keep.txt'), 'keep', $utf8)
    $null = & $builder @arguments -TelegramBotUsername 'sample_news_bot'
    if ($html -ne [IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)) { throw 'Rebuild changed the page.' }
    if (-not (Test-Path -LiteralPath (Join-Path $site 'keep.txt'))) { throw 'Existing file was removed.' }

    # Without a bot name the page is still built, without the button.
    $null = & $builder @arguments -TelegramBotUsername '' 3>$null
    $html = [IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)
    if ($env:TELEGRAM_BOT_USERNAME -or [Environment]::GetEnvironmentVariable('TELEGRAM_BOT_USERNAME', 'User')) {
        Write-Output 'Skipped the no-button check because a bot username is configured on this machine.'
    } else {
        Assert-NotContains $html 't.me/'
    }

    # A menu that is no longer saved as new loses its card, but its report file is kept.
    '"Brand","Key","Role"', '"BurgerKing","base","Representative"' |
        Set-Content -LiteralPath $contentPath -Encoding UTF8
    $null = & $builder @arguments -TelegramBotUsername 'sample_news_bot'
    $html = [IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)
    Assert-NotContains $html '샘플 &lt;버거&gt;'
    Assert-Contains $html '아직 보여줄 신메뉴 보고서가 없습니다.'
    if (-not (Test-Path -LiteralPath (Join-Path $reports 'BurgerKing/a/report.json'))) { throw 'Report file was removed.' }
    '"Brand","Key","Role"', '"BurgerKing","sample","New"' | Set-Content -LiteralPath $contentPath -Encoding UTF8
    $null = & $builder @arguments -TelegramBotUsername 'sample_news_bot'
    Assert-Contains ([IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)) '샘플 &lt;버거&gt;'

    # Supabase: the cards are uploaded with the secret key; the page only ever gets the publishable key.
    Assert-Contains ([IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)) '})(null);'
    $captured = @{}
    $invoker = { param($Uri, $Headers, $Body) $captured.Uri = $Uri; $captured.Headers = $Headers; $captured.Body = $Body }.GetNewClosure()
    $online = @{ StateDirectory = $state; ReportDirectory = $reports; OutputDirectory = $site; SkipTelegramLookup = $true
        TelegramBotUsername = 'sample_news_bot'; SupabaseUrl = 'https://sample.supabase.co/'
        SupabasePublishableKey = 'sb_publishable_sample'; SupabaseSecretKey = 'sb_secret_sample'; SupabaseInvoker = $invoker }
    $output = @(& $builder @online)
    $html = [IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)
    Assert-Contains $html '})({"url":"https://sample.supabase.co","key":"sb_publishable_sample"});'
    Assert-NotContains $html 'sb_secret_sample'
    Assert-Contains $html '샘플 &lt;버거&gt;'
    if (($output -join "`n") -match 'sb_secret_sample') { throw 'Secret key was printed.' }
    if ($captured.Uri -ne 'https://sample.supabase.co/rest/v1/site_snapshot?on_conflict=id') { throw "Unexpected upload address: $($captured.Uri)" }
    if ($captured.Headers.apikey -ne 'sb_secret_sample') { throw 'Upload must use the secret key.' }
    if ($captured.Headers.ContainsKey('Authorization')) { throw 'New secret keys must not go in the Authorization header.' }
    $sent = @([Text.Encoding]::UTF8.GetString($captured.Body) | ConvertFrom-Json)
    if ($sent.Count -ne 1 -or $sent[0].id -ne 'current' -or $sent[0].payload.version -ne 1) { throw 'Unexpected upload body.' }
    Assert-Contains ([string]$sent[0].payload.contentHtml) '샘플 &lt;버거&gt;'
    Assert-Contains ([string]$sent[0].payload.contentHtml) '9,100원'
    Assert-Contains ([string]$sent[0].payload.updatedHtml) '마지막 보고서 작성 2026-12-01'
    Assert-NotContains ([string]$sent[0].payload.updatedHtml) '마지막 수집'

    # The collection time goes out with the snapshot and is kept for later builds that do not pass it.
    # The page file does not carry it, so the file stays the same from day to day.
    $null = & $builder @online -CollectedAt ([datetime]'2026-12-20T07:00:02')
    $sent = @([Text.Encoding]::UTF8.GetString($captured.Body) | ConvertFrom-Json)
    Assert-Contains ([string]$sent[0].payload.updatedHtml) '<p>마지막 수집: 12/20 07:00</p><p>마지막 보고서 작성 2026-12-01'
    if ($html -ne [IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)) { throw 'Collection time changed the page file.' }
    $null = & $builder @online
    $sent = @([Text.Encoding]::UTF8.GetString($captured.Body) | ConvertFrom-Json)
    Assert-Contains ([string]$sent[0].payload.updatedHtml) '마지막 수집: 12/20 07:00'
    # Without Supabase the page file is the only place to show it.
    $null = & $builder @arguments -TelegramBotUsername 'sample_news_bot'
    Assert-Contains ([IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)) '<p>마지막 수집: 12/20 07:00</p>'
    Remove-Item -LiteralPath (Join-Path $state 'site-status.json') -Force

    # A failed upload is reported without the key, and the page file is still written.
    $online.SupabaseInvoker = { throw 'refused sb_secret_sample' }
    $failure = ''
    try { $null = & $builder @online } catch { $failure = $_.Exception.Message }
    if ($failure -notlike 'Supabase upload failed*' -or $failure -match 'sb_secret_sample') { throw "Unexpected failure text: $failure" }
    $online.SupabaseInvoker = $invoker
    $online.SupabasePublishableKey = 'sb_secret_sample'
    $failure = ''
    try { $null = & $builder @online } catch { $failure = $_.Exception.Message }
    if (-not $failure) { throw 'A secret key must never be accepted as the page key.' }

    # No reports yet.
    Remove-Item -LiteralPath (Join-Path $reports 'index.json') -Force
    $null = & $builder @arguments -TelegramBotUsername 'sample_news_bot'
    Assert-Contains ([IO.File]::ReadAllText((Join-Path $site 'index.html'), $utf8)) '아직 보여줄 신메뉴 보고서가 없습니다.'
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}

Write-Output 'All site build tests passed.'
