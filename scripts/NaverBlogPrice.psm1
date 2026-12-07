Set-StrictMode -Version Latest

function Get-NaverBlogPriceQuery {
    param([Parameter(Mandatory)][string]$MenuName)
    $name = [Net.WebUtility]::HtmlDecode($MenuName) -replace '<[^>]+>', '' -replace '[®™]', ''
    $name = ($name -replace '\s+', ' ').Trim()
    if (-not $name.EndsWith('버거')) { $name += '버거' }
    return "$name 단품 가격"
}

function Get-NaverSinglePrice {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Items,
        [Parameter(Mandatory)][string]$MenuName)
    $menu = (Get-NaverBlogPriceQuery -MenuName $MenuName) -replace ' 단품 가격$', ''
    $stem = ($menu -replace '\s+', '') -replace '버거$', ''
    $menuPattern = (($stem.ToCharArray() | ForEach-Object { [regex]::Escape([string]$_) }) -join '\s*')
    $pricePattern = '(?<![가-힣A-Za-z0-9])' + $menuPattern +
        '(?:\s*버거)?\s*단품\s*(?:가격|가는|은|이|:|：|=|약|정상가|판매가|\s){0,12}\s*' +
        '(?<price>[1-9]\d{0,2}(?:,\d{3})+|[1-9]\d{3,4})\s*원'
    $counts = @{}
    $sources = @{}
    $channels = @{}
    foreach ($item in @($Items | Select-Object -First 100)) {
        $title = [Net.WebUtility]::HtmlDecode(([string]$item.title -replace '<[^>]+>', ''))
        $description = [Net.WebUtility]::HtmlDecode(([string]$item.description -replace '<[^>]+>', ''))
        $text = "$title $description" -replace '\s+', ' '
        if (($text -replace '\s+', '') -notlike "*$stem*") { continue }
        $found = [Collections.Generic.HashSet[int]]::new()
        foreach ($match in [regex]::Matches($text, $pricePattern)) {
            $before = $text.Substring(0, $match.Index)
            if ($before -match '(?<word>[가-힣A-Za-z]+)\s+$' -and
                $matches['word'] -notin @('버거킹','맥도날드','롯데리아','가격은','가격','메뉴는','메뉴','기본','일반','대표','기존','정상','매장')) {
                continue
            }
            $price = [int]($match.Groups['price'].Value -replace ',', '')
            if ($price -ge 1000 -and $price -le 50000) { $null = $found.Add($price) }
        }
        $plainTitle = $title -replace '\s+', ''
        if ($found.Count -eq 0 -and $plainTitle -in @($stem, "$stem`버거")) {
            foreach ($match in [regex]::Matches($description,
                '단품\s*(?:가격|가는|은|이|:|：|=|약|정상가|판매가|\s){0,12}\s*(?<price>[1-9]\d{0,2}(?:,\d{3})+|[1-9]\d{3,4})\s*원')) {
                $price = [int]($match.Groups['price'].Value -replace ',', '')
                if ($price -ge 1000 -and $price -le 50000) { $null = $found.Add($price) }
            }
        }
        # A result naming several different single-item prices is ambiguous.
        if ($found.Count -ne 1) { continue }
        $price = @($found)[0]
        $key = [string]$price
        if (-not $counts.ContainsKey($key)) { $counts[$key] = 0; $sources[$key] = @() }
        $counts[$key]++
        $sources[$key] += [string]$item.link
        if (-not $channels.ContainsKey($key)) { $channels[$key] = @() }
        $channels[$key] += if ($text -match '매장' -and $text -notmatch '배달') { 'store' }
            elseif ($text -match '배달' -and $text -notmatch '매장') { 'delivery' }
            else { 'unknown' }
    }
    if ($counts.Count -eq 0) { return $null }
    $sorted = @($counts.GetEnumerator() | Sort-Object -Property @{Expression='Value';Descending=$true}, @{Expression='Name';Descending=$false})
    if ($sorted.Count -gt 1 -and $sorted[0].Value -eq $sorted[1].Value) { return $null }
    $channelValues = @($channels[$sorted[0].Name] | Sort-Object -Unique)
    $channel = if ($channelValues.Count -eq 1) { $channelValues[0] } else { 'unknown' }
    return [pscustomobject]@{
        Price = [int]$sorted[0].Name; Count = $sorted[0].Value
        Channel = $channel; Sources = @($sources[$sorted[0].Name])
    }
}

function Get-NaverCredentials {
    param([string]$ProjectRoot)
    $values = @{ Id = $env:NAVER_CLIENT_ID; Secret = $env:NAVER_CLIENT_SECRET }
    $path = Join-Path $ProjectRoot '.env'
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        foreach ($line in Get-Content -LiteralPath $path -Encoding UTF8) {
            if ($line -match '^\s*(?:export\s+)?(NAVER_CLIENT_ID|NAVER_CLIENT_SECRET)\s*=\s*(.*?)\s*$') {
                $value = $matches[2].Trim().Trim('"').Trim("'")
                if ($matches[1] -eq 'NAVER_CLIENT_ID' -and -not $values.Id) { $values.Id = $value }
                if ($matches[1] -eq 'NAVER_CLIENT_SECRET' -and -not $values.Secret) { $values.Secret = $value }
            }
        }
    }
    return $values
}

function Search-NaverBlogSinglePrice {
    param([Parameter(Mandatory)][string]$MenuName, [Parameter(Mandatory)][string]$ClientId,
        [Parameter(Mandatory)][string]$ClientSecret)
    $query = Get-NaverBlogPriceQuery -MenuName $MenuName
    $uri = 'https://naverapihub.apigw.ntruss.com/search/v1/blog?query={0}&display=100&start=1&sort=sim' -f
        [uri]::EscapeDataString($query)
    $response = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec 10 -ErrorAction Stop -Headers @{
        'X-NCP-APIGW-API-KEY-ID' = $ClientId
        'X-NCP-APIGW-API-KEY' = $ClientSecret
    }
    return Get-NaverSinglePrice -Items @($response.items) -MenuName $MenuName
}

Export-ModuleMember -Function Get-NaverBlogPriceQuery, Get-NaverSinglePrice, Get-NaverCredentials, Search-NaverBlogSinglePrice
