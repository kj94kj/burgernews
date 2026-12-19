[CmdletBinding()]
param(
    [string]$StateDirectory,
    [string]$ReportDirectory,
    [string]$OutputDirectory,
    [string]$TelegramBotUsername,
    [switch]$SkipTelegramLookup,
    [string]$SupabaseUrl,
    [string]$SupabasePublishableKey,
    [string]$SupabaseSecretKey,
    [switch]$NoSupabase,
    [scriptblock]$SupabaseInvoker,
    # When menus were last collected. The daily run passes it; without it the saved time is kept.
    [Nullable[datetime]]$CollectedAt
)

# Builds one static page from the saved reports. It only reads what earlier steps stored:
# no collecting, no searching, no recalculating, and no text generation happen here.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)

$projectRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($StateDirectory)) { $StateDirectory = Join-Path $projectRoot 'state' }
if ([string]::IsNullOrWhiteSpace($ReportDirectory)) { $ReportDirectory = Join-Path $projectRoot 'artifacts/reports/menus' }
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) { $OutputDirectory = Join-Path $projectRoot 'docs' }
Import-Module (Join-Path $PSScriptRoot 'TelegramSubscribers.psm1') -Force

function Get-ProjectSetting([string[]]$Names) {
    # First name wins. Process environment, then the user's environment, then the project .env file.
    foreach ($name in $Names) {
        foreach ($scope in @('Process', 'User')) {
            $value = [Environment]::GetEnvironmentVariable($name, $scope)
            if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
        }
    }
    $path = Join-Path $projectRoot '.env'
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $lines = @(Get-Content -LiteralPath $path -Encoding UTF8)
        foreach ($name in $Names) {
            foreach ($line in $lines) {
                if ($line -match ('^\s*(?:export\s+)?' + [regex]::Escape($name) + '\s*=\s*(.*?)\s*$')) {
                    $value = $matches[1].Trim().Trim('"').Trim("'")
                    if ($value) { return $value }
                }
            }
        }
    }
    return ''
}

function ConvertTo-Html([object]$Value) {
    return [Net.WebUtility]::HtmlEncode([string]$Value)
}

function ConvertTo-PlainText([object]$Value) {
    # Official descriptions carry markup such as <br> and <sub>; show them as plain text.
    $text = [string]$Value -replace '(?i)<br\s*/?>', "`n" -replace '<[^>]+>', ''
    $text = [Net.WebUtility]::HtmlDecode($text) -replace '[ \t]+', ' '
    return (@($text -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join "`n")
}

function Get-Field([object]$Object, [string]$Name) {
    if ($null -eq $Object -or $null -eq $Object.PSObject.Properties[$Name]) { return $null }
    return $Object.$Name
}

function Format-Number([object]$Value) {
    return ([decimal]$Value).ToString('#,##0.##', [Globalization.CultureInfo]::InvariantCulture)
}

function Format-Percent([object]$Value) {
    $number = [decimal]$Value
    $sign = if ($number -gt 0) { '+' } else { '' }
    return $sign + $number.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture) + '%'
}

function Get-DifferenceText([string]$RepName, [object]$RepValue, [string]$Unit, [object]$Difference,
    [object]$Percent, [string]$More, [string]$Less) {
    if ($null -eq $RepValue) { return '' }
    $base = '{0} {1}{2}' -f $RepName, (Format-Number $RepValue), $Unit
    if ($null -eq $Difference -or $null -eq $Percent) { return $base }
    $amount = [decimal]$Difference
    if ($amount -eq 0) { return $base + '과 같음' }
    $word = if ($amount -gt 0) { $More } else { $Less }
    return '{0}보다 {1}{2}({3}) {4}' -f $base, (Format-Number ([Math]::Abs($amount))), $Unit, (Format-Percent $Percent), $word
}

$brandLabels = [ordered]@{ McDonalds = '맥도날드'; BurgerKing = '버거킹'; Lotteria = '롯데리아' }
$channelLabels = @{ store = '매장가'; delivery = '배달가' }
$sections = [ordered]@{
    menuFeatures = '메뉴 특징'; priceAnalysis = '가격 비교'; weightAnalysis = '중량 비교'
    valueAnalysis = '가성비 분석'; overallAssessment = '종합 평가'
}

$indexPath = Join-Path $ReportDirectory 'index.json'
$results = @()
if (Test-Path -LiteralPath $indexPath -PathType Leaf) {
    $index = Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $results = @(Get-Field $index 'results')
}
$releaseDates = @{}
$recordPath = Join-Path $StateDirectory 'menu-records.csv'
if (Test-Path -LiteralPath $recordPath -PathType Leaf) {
    foreach ($row in @(Import-Csv -LiteralPath $recordPath -Encoding UTF8)) {
        $parsed = [datetime]::MinValue
        if ([datetime]::TryParse([string]$row.ReleaseDate, [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::None, [ref]$parsed)) {
            $releaseDates[('{0}|{1}' -f $row.Brand, $row.Key)] = $parsed
        }
    }
}

# Only menus the daily run currently has saved as new are shown. A menu that leaves
# menu-content.csv loses its card; its report files stay where they are.
$currentNew = @{}
$contentPath = Join-Path $StateDirectory 'menu-content.csv'
if (Test-Path -LiteralPath $contentPath -PathType Leaf) {
    foreach ($row in @(Import-Csv -LiteralPath $contentPath -Encoding UTF8 | Where-Object Role -eq 'New')) {
        $currentNew[('{0}|{1}' -f $row.Brand, $row.Key)] = $true
    }
}
else {
    Write-Warning "Saved new-menu list not found, so no menu is shown: $contentPath"
}

$menus = @()
$latestReport = [datetime]::MinValue
foreach ($entry in $results) {
    if (-not $currentNew.ContainsKey([string](Get-Field $entry 'menuKey'))) { continue }
    $relative =[string](Get-Field $entry 'publishedReport')
    if ([string]::IsNullOrWhiteSpace($relative)) { continue }
    $reportPath = Join-Path $ReportDirectory $relative
    if (-not (Test-Path -LiteralPath $reportPath -PathType Leaf)) { continue }
    $report = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ([string](Get-Field $report 'status') -ne 'success') { continue }
    $menuKey = [string](Get-Field $report 'menuKey')
    # The page date is the newest report, so rebuilding unchanged data produces the same file.
    $generated = Get-Field $report 'generatedAt'
    if ($null -ne $generated) {
        $generatedAt = if ($generated -is [datetime]) { $generated.ToLocalTime() } else { ([datetimeoffset]::Parse([string]$generated, [Globalization.CultureInfo]::InvariantCulture)).LocalDateTime }
        if ($generatedAt -gt $latestReport) { $latestReport = $generatedAt }
    }
    $menus += [pscustomobject]@{
        Report = $report
        ReleaseDate = if ($releaseDates.ContainsKey($menuKey)) { $releaseDates[$menuKey] } else { $null }
    }
}
$menus = @($menus | Sort-Object `
    @{ Expression = { if ($null -eq $_.ReleaseDate) { [datetime]::MinValue } else { $_.ReleaseDate } }; Descending = $true },
    @{ Expression = { [string]$_.Report.brand } }, @{ Expression = { [string]$_.Report.menuName } })

$cards = [Text.StringBuilder]::new()
foreach ($menu in $menus) {
    $report = $menu.Report
    $new = Get-Field $report 'newMenu'
    $rep = Get-Field $report 'representative'
    $comparison = Get-Field $report 'comparison'
    $brand = [string]$report.brand
    $brandLabel = if ($brandLabels.Contains($brand)) { $brandLabels[$brand] } else { $brand }
    $name = [string]$report.menuName
    $repName = [string]$report.representativeMenuName

    $null = $cards.AppendLine(('<article class="card" data-brand="{0}">' -f (ConvertTo-Html $brand)))
    $imageUrl = [string](Get-Field $new 'officialImageUrl')
    if ($imageUrl -match '^https://[^\s"<>]+$') {
        $null = $cards.AppendLine(('  <div class="photo"><img src="{0}" alt="{1}" loading="lazy" referrerpolicy="no-referrer"></div>' -f
            (ConvertTo-Html $imageUrl), (ConvertTo-Html $name)))
    }
    $null = $cards.AppendLine('  <div class="body">')
    $meta = '<span class="brand brand-{0}">{1}</span>' -f (ConvertTo-Html $brand.ToLowerInvariant()), (ConvertTo-Html $brandLabel)
    if ($null -ne $menu.ReleaseDate) {
        $meta += '<span class="date">{0} 출시</span>' -f $menu.ReleaseDate.ToString('yyyy-MM-dd')
    }
    $null = $cards.AppendLine("    <p class=`"meta`">$meta</p>")
    $null = $cards.AppendLine(('    <h2>{0}</h2>' -f (ConvertTo-Html $name)))
    $description = ConvertTo-PlainText (Get-Field $new 'officialDescription')
    if ($description) {
        $null = $cards.AppendLine(('    <p class="official">{0}</p>' -f ((ConvertTo-Html $description) -replace "`n", '<br>')))
    }

    $stats = @()
    $price = Get-Field $new 'priceWon'
    if ($null -ne $price) {
        $channel = [string](Get-Field $new 'priceChannel')
        $label = if ($channelLabels.ContainsKey($channel)) { '가격 ({0})' -f $channelLabels[$channel] } else { '가격' }
        $stats += [pscustomobject]@{
            Label = $label; Value = (Format-Number $price) + '원'
            Note = Get-DifferenceText $repName (Get-Field $rep 'priceWon') '원' (Get-Field $comparison 'priceDifference') `
                (Get-Field $comparison 'priceChangePercent') '비쌈' '저렴'
        }
    }
    $weight = Get-Field $new 'weightG'
    if ($null -ne $weight) {
        $stats += [pscustomobject]@{
            Label = '중량'; Value = (Format-Number $weight) + 'g'
            Note = Get-DifferenceText $repName (Get-Field $rep 'weightG') 'g' (Get-Field $comparison 'weightDifference') `
                (Get-Field $comparison 'weightChangePercent') '무거움' '가벼움'
        }
    }
    $unit = Get-Field $comparison 'newPricePer100gWon'
    if ($null -ne $unit) {
        $repUnit = Get-Field $comparison 'representativePricePer100gWon'
        $unitPercent = Get-Field $comparison 'unitPriceChangePercent'
        $note = ''
        if ($null -ne $repUnit) {
            $note = '{0} {1}원' -f $repName, (Format-Number $repUnit)
            if ($null -ne $unitPercent) { $note += ' 대비 ' + (Format-Percent $unitPercent) }
        }
        $stats += [pscustomobject]@{ Label = '100g당 가격'; Value = (Format-Number $unit) + '원'; Note = $note }
    }
    if ($stats.Count -gt 0) {
        $null = $cards.AppendLine('    <dl class="stats">')
        foreach ($stat in $stats) {
            $noteHtml = if ($stat.Note) { '<small>{0}</small>' -f (ConvertTo-Html $stat.Note) } else { '' }
            $null = $cards.AppendLine(('      <div><dt>{0}</dt><dd>{1}{2}</dd></div>' -f
                (ConvertTo-Html $stat.Label), (ConvertTo-Html $stat.Value), $noteHtml))
        }
        $null = $cards.AppendLine('    </dl>')
    }
    foreach ($warning in @(Get-Field $report 'priceComparisonWarnings')) {
        if (-not [string]::IsNullOrWhiteSpace([string]$warning)) {
            $null = $cards.AppendLine(('    <p class="warning">{0}</p>' -f (ConvertTo-Html $warning)))
        }
    }

    $null = $cards.AppendLine('    <div class="report">')
    foreach ($field in $sections.Keys) {
        $text = [string](Get-Field $report $field)
        if ([string]::IsNullOrWhiteSpace($text)) { continue }
        $null = $cards.AppendLine(('      <h3>{0}</h3><p>{1}</p>' -f $sections[$field],
            ((ConvertTo-Html $text.Trim()) -replace '\r?\n', '<br>')))
    }
    $null = $cards.AppendLine('    </div>')
    $null = $cards.AppendLine('  </div>')
    $null = $cards.AppendLine('</article>')
}

$settings = Get-TelegramSettings -ProjectRoot $projectRoot
$configuredName = if ([string]::IsNullOrWhiteSpace($TelegramBotUsername)) { $settings.BotUsername } else { $TelegramBotUsername }
$botUsername = Get-TelegramBotUsername -StateDirectory $StateDirectory -Configured $configuredName `
    -BotToken $settings.Token -SkipLookup:$SkipTelegramLookup
$subscribe = ''
if ($botUsername) {
    $subscribe = '<a class="subscribe" href="https://t.me/{0}?start=web" target="_blank" rel="noopener">텔레그램으로 신메뉴 알림 받기</a><p class="hint">버튼을 누르고 텔레그램에서 ''START BOT''을 눌러 주세요. 다음 날 오전 7시에 구독 확인 메시지가 오고, 이후 신메뉴가 나오면 알림을 보내 드려요. 그만 받으려면 /stop을 보내 주세요.</p>' -f $botUsername
}
else {
    Write-Warning 'Telegram bot username is unknown, so the page was built without the subscribe button.'
}

$filters = '<button type="button" class="on" data-filter="">전체</button>'
foreach ($brand in $brandLabels.Keys) {
    if (@($menus | Where-Object { [string]$_.Report.brand -eq $brand }).Count -gt 0) {
        $filters += '<button type="button" data-filter="{0}">{1}</button>' -f $brand, $brandLabels[$brand]
    }
}
$content = if ($menus.Count -gt 0) {
    "<nav class=`"filters`" aria-label=`"브랜드`">$filters</nav>`n<main>`n$($cards.ToString())</main>"
} else {
    '<main><p class="empty">아직 보여줄 신메뉴 보고서가 없습니다.</p></main>'
}

$updatedLine = if ($latestReport -gt [datetime]::MinValue) { '<p>마지막 보고서 작성 {0}</p>' -f $latestReport.ToString('yyyy-MM-dd HH:mm') } else { '' }

# "Last collected" tells a visitor whether the daily collection is still running. It is saved in
# the state folder and sent only with the Supabase snapshot: a time written into the page file
# would show the day of the last push, not the day of the last collection.
$siteStatusPath = Join-Path $StateDirectory 'site-status.json'
$collectedTime = $null
if ($null -ne $CollectedAt) {
    $collectedTime = [datetime]$CollectedAt
    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    [IO.File]::WriteAllText($siteStatusPath,
        (ConvertTo-Json -InputObject ([ordered]@{ collectedAt = $collectedTime.ToString('yyyy-MM-ddTHH:mm:ss') })), $utf8)
}
elseif (Test-Path -LiteralPath $siteStatusPath -PathType Leaf) {
    try {
        $savedStatus = Get-Content -LiteralPath $siteStatusPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $savedTime = Get-Field $savedStatus 'collectedAt'
        # PowerShell 7 already turns the saved text into a date; Windows PowerShell leaves it as text.
        $collectedTime = if ($savedTime -is [datetime]) { $savedTime } else {
            [datetime]::ParseExact([string]$savedTime, 'yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
        }
    }
    catch {
        $collectedTime = $null
        Write-Warning "Saved collection time could not be read: $siteStatusPath"
    }
}
$collectedLine = if ($null -ne $collectedTime) { '<p>마지막 수집: {0}</p>' -f $collectedTime.ToString('MM\/dd HH:mm') } else { '' }

# With Supabase configured, the daily run uploads the cards and the published page loads them,
# so the site follows the current new menus without a new commit. The cards written into the
# file stay as the fallback. The secret key is used only for the upload and never written out.
if (-not $NoSupabase) {
    if (-not $SupabaseUrl) { $SupabaseUrl = Get-ProjectSetting @('SUPABASE_URL') }
    if (-not $SupabasePublishableKey) { $SupabasePublishableKey = Get-ProjectSetting @('SUPABASE_PUBLISHABLE_KEY', 'SUPABASE_ANON_KEY') }
    if (-not $SupabaseSecretKey) { $SupabaseSecretKey = Get-ProjectSetting @('SUPABASE_SECRET_KEY', 'SUPABASE_SERVICE_ROLE_KEY') }
}
$SupabaseUrl = ([string]$SupabaseUrl).Trim().TrimEnd('/')
$supabaseReady = -not $NoSupabase -and $SupabaseUrl -and $SupabasePublishableKey
if ($supabaseReady -and $SupabaseUrl -notmatch '^(https://[A-Za-z0-9.-]+|http://(localhost|127\.0\.0\.1)(:\d+)?)$') {
    throw 'SUPABASE_URL must look like https://<project>.supabase.co'
}
if ($supabaseReady -and $SupabasePublishableKey -eq $SupabaseSecretKey) {
    throw 'SUPABASE_PUBLISHABLE_KEY and SUPABASE_SECRET_KEY are the same. The page must only get the publishable key.'
}
if ($supabaseReady -and $SupabasePublishableKey -notmatch '^[A-Za-z0-9._-]+$') {
    throw 'SUPABASE_PUBLISHABLE_KEY contains unexpected characters.'
}
if ($supabaseReady -and $SupabasePublishableKey -match '^sb_secret_') {
    throw 'SUPABASE_PUBLISHABLE_KEY holds a secret key. The page must only get the publishable key.'
}
$supabaseConfig = if ($supabaseReady) {
    ConvertTo-Json -Compress -InputObject ([ordered]@{ url = $SupabaseUrl; key = [string]$SupabasePublishableKey })
} else { 'null' }
# Without Supabase the page file is the only place the collection time can be shown.
$staticUpdated = if ($supabaseReady) { $updatedLine } else { $collectedLine + $updatedLine }
$html = @"
<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>버거뉴스 · 햄버거 신메뉴 비교</title>
<meta name="description" content="맥도날드, 버거킹, 롯데리아 신메뉴의 가격과 중량, 100g당 가격을 대표 메뉴와 비교합니다.">
<style>
:root { --bg:#faf7f2; --card:#ffffff; --text:#1f1b16; --muted:#6b635a; --line:#e7dfd3; --accent:#d9480f; --soft:#f4eee5; }
@media (prefers-color-scheme: dark) {
  :root { --bg:#161412; --card:#211e1b; --text:#f2ede6; --muted:#a59c91; --line:#34302b; --accent:#ff922b; --soft:#2a2622; }
}
* { box-sizing:border-box; }
body { margin:0; background:var(--bg); color:var(--text); font:16px/1.65 -apple-system,"Segoe UI","Malgun Gothic","Apple SD Gothic Neo",sans-serif; }
header, .filters, main, footer { max-width:780px; margin:0 auto; padding:0 20px; }
header { padding-top:48px; padding-bottom:8px; }
h1 { margin:0 0 6px; font-size:30px; letter-spacing:-0.02em; }
header p { margin:0; color:var(--muted); }
.subscribe { display:inline-block; margin-top:20px; padding:12px 20px; border-radius:999px; background:var(--accent); color:#fff; font-weight:700; text-decoration:none; }
.subscribe:hover { filter:brightness(1.08); }
header .hint { margin-top:8px; font-size:13px; }
.filters { display:flex; flex-wrap:wrap; gap:8px; margin-top:28px; }
.filters button { padding:6px 14px; border:1px solid var(--line); border-radius:999px; background:transparent; color:var(--muted); font:inherit; font-size:14px; cursor:pointer; }
.filters button.on { border-color:var(--text); background:var(--text); color:var(--bg); }
main { padding-top:20px; padding-bottom:40px; }
.card { margin-bottom:20px; border:1px solid var(--line); border-radius:16px; background:var(--card); overflow:hidden; }
.card[hidden] { display:none; }
.photo { background:var(--soft); text-align:center; }
.photo img { display:block; width:100%; max-height:300px; object-fit:contain; padding:16px; }
.body { padding:20px 22px 24px; }
.meta { display:flex; align-items:center; gap:10px; margin:0 0 6px; font-size:13px; color:var(--muted); }
.brand { padding:2px 10px; border-radius:999px; background:var(--soft); color:var(--text); font-weight:700; }
h2 { margin:0 0 8px; font-size:22px; line-height:1.35; letter-spacing:-0.01em; }
.official { margin:0 0 18px; color:var(--muted); font-size:15px; }
.stats { display:grid; grid-template-columns:repeat(3,1fr); gap:10px; margin:0 0 14px; }
.stats div { padding:12px 14px; border-radius:12px; background:var(--soft); }
.stats dt { font-size:13px; color:var(--muted); }
.stats dd { margin:2px 0 0; font-size:21px; font-weight:700; font-variant-numeric:tabular-nums; }
.stats small { display:block; margin-top:4px; font-size:12.5px; font-weight:400; line-height:1.45; color:var(--muted); }
.warning { margin:0 0 14px; font-size:13px; color:var(--muted); }
.report h3 { margin:16px 0 2px; font-size:14px; color:var(--accent); }
.report p { margin:0; }
.empty { padding:48px 0; text-align:center; color:var(--muted); }
footer { padding-bottom:48px; font-size:13px; color:var(--muted); }
footer p { margin:0 0 4px; }
@media (max-width:560px) { .stats { grid-template-columns:1fr; } h1 { font-size:26px; } }
</style>
</head>
<body>
<header>
<h1>버거뉴스</h1>
<p>맥도날드·버거킹·롯데리아 신메뉴를 각 브랜드 대표 메뉴와 비교합니다.</p>
$subscribe
</header>
<div id="content">
$content
</div>
<footer>
<p>가격과 중량은 수집한 시점의 단품 기준이며 매장과 시기에 따라 다를 수 있습니다.</p>
<p>분석 글은 수집한 수치와 공식 설명을 바탕으로 AI가 작성했습니다. 메뉴 이미지와 설명의 출처는 각 브랜드 공식 사이트입니다.</p>
<div id="updated">$staticUpdated</div>
</footer>
<script>
document.addEventListener('click', function (event) {
  var button = event.target.closest ? event.target.closest('.filters button') : null;
  if (!button) { return; }
  var brand = button.getAttribute('data-filter');
  document.querySelectorAll('.filters button').forEach(function (other) { other.classList.toggle('on', other === button); });
  document.querySelectorAll('.card').forEach(function (card) { card.hidden = brand !== '' && card.getAttribute('data-brand') !== brand; });
});
(function (config) {
  if (!config || !window.fetch) { return; }
  var headers = { apikey: config.key };
  if (config.key.indexOf('eyJ') === 0) { headers.Authorization = 'Bearer ' + config.key; }
  fetch(config.url + '/rest/v1/site_snapshot?id=eq.current&select=payload', { headers: headers })
    .then(function (response) { return response.ok ? response.json() : Promise.reject(); })
    .then(function (rows) {
      var payload = rows && rows[0] && rows[0].payload;
      if (!payload || payload.version !== 1 || typeof payload.contentHtml !== 'string') { return; }
      document.getElementById('content').innerHTML = payload.contentHtml;
      document.getElementById('updated').innerHTML = typeof payload.updatedHtml === 'string' ? payload.updatedHtml : '';
    })
    .catch(function () {});
})($supabaseConfig);
</script>
</body>
</html>
"@

New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$indexHtml = Join-Path $OutputDirectory 'index.html'
$temporaryPath = '{0}.{1}.tmp' -f $indexHtml, ([guid]::NewGuid().ToString('N'))
[IO.File]::WriteAllText($temporaryPath, $html, $utf8)
Copy-Item -LiteralPath $temporaryPath -Destination $indexHtml -Force
Remove-Item -LiteralPath $temporaryPath -Force
# GitHub Pages should serve the folder as-is.
$noJekyll = Join-Path $OutputDirectory '.nojekyll'
if (-not (Test-Path -LiteralPath $noJekyll)) { [IO.File]::WriteAllText($noJekyll, '', $utf8) }

Write-Output ('Site built: {0}; menus: {1}; subscribe button: {2}' -f $indexHtml, $menus.Count, [bool]$botUsername)

if (-not $supabaseReady) {
    if (-not $NoSupabase) { Write-Output 'Supabase is not configured: the page shows only the cards written into the file.' }
    return
}
if (-not $SupabaseSecretKey) {
    Write-Warning 'SUPABASE_SECRET_KEY is not configured, so the cards were not uploaded.'
    return
}
$snapshot = [ordered]@{
    id = 'current'
    payload = [ordered]@{ version = 1; menuCount = $menus.Count; contentHtml = $content; updatedHtml = $collectedLine + $updatedLine }
    updated_at = [DateTimeOffset]::Now.ToString('o')
}
$body = $utf8.GetBytes((ConvertTo-Json -Compress -Depth 5 -InputObject @($snapshot)))
$uploadUri = $SupabaseUrl + '/rest/v1/site_snapshot?on_conflict=id'
$uploadHeaders = @{ apikey = $SupabaseSecretKey; Prefer = 'resolution=merge-duplicates,return=minimal' }
# Legacy service_role keys are JWTs and also go in the Authorization header; new secret keys do not.
if ($SupabaseSecretKey -like 'eyJ*') { $uploadHeaders.Authorization = 'Bearer ' + $SupabaseSecretKey }
try {
    if ($null -ne $SupabaseInvoker) {
        & $SupabaseInvoker $uploadUri $uploadHeaders $body
    }
    else {
        # Supabase rejects a secret key sent with a browser-like User-Agent, and Windows PowerShell's
        # default one starts with "Mozilla", so name this client explicitly.
        $null = Invoke-RestMethod -Method Post -Uri $uploadUri -Headers $uploadHeaders -Body $body `
            -UserAgent 'burgernews-site-builder' -ContentType 'application/json; charset=utf-8' -TimeoutSec 30 -ErrorAction Stop
    }
}
catch {
    $status = ''
    $exception = $_.Exception
    if ($null -ne $exception.PSObject.Properties['Response'] -and $null -ne $exception.Response) {
        try { $status = ' with HTTP status ' + [int]$exception.Response.StatusCode } catch { $status = '' }
    }
    throw "Supabase upload failed$status (keys hidden). The published page keeps its previous cards."
}
Write-Output ('Supabase updated: {0} menus' -f $menus.Count)
