Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'MenuComparison.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'NaverBlogPrice.psm1') -Force

$script:MenuStateFiles = @('known-menus.csv', 'pending-new-menus.csv', 'ending-alerted.csv',
    'pending-comparisons.csv', 'menu-records.csv')

function ConvertFrom-Utf8Literal {
    param([Parameter(Mandatory = $true)][string]$Base64)

    return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Base64))
}

function ConvertTo-MenuKey {
    param([Parameter(Mandatory = $true)][string]$Name)

    $normalized = [Net.WebUtility]::HtmlDecode($Name).Normalize([Text.NormalizationForm]::FormKC).Trim()
    $normalized = [regex]::Replace($normalized, '[\s\u200B\uFEFF]+', '')
    return $normalized.ToLowerInvariant()
}

function ConvertTo-MenuDisplayName {
    param([string]$Name, [string]$Brand)

    $nameText = [Net.WebUtility]::HtmlDecode($Name) -replace '[\u200B\uFEFF]', ''
    $nameText = [regex]::Replace($nameText.Trim(), '\s+', ' ')
    # Display text is source data, never the identity of a menu. Do not add
    # product-specific spelling corrections or infer Korean word boundaries.
    return $nameText
}

function Get-PreferredMenuDisplayName {
    param([string]$First, [string]$Second, [string]$Brand)

    # Stable selection regardless of API row order; retain supplied word boundaries.
    return @(@(
        (ConvertTo-MenuDisplayName -Name $First -Brand $Brand),
        (ConvertTo-MenuDisplayName -Name $Second -Brand $Brand)
    ) | Sort-Object @{Expression = { [regex]::Matches($_, ' ').Count }; Descending = $true},
        @{Expression = { $_ }})[0]
}

function Merge-MenuStateRows {
    param([AllowEmptyCollection()][object[]]$Rows, [string]$FileName)

    $byId = @{}
    $flags = @('EverNewTag', 'PriceCompared', 'UnitCompared', 'WeightShown', 'WeightCompared',
        'PriceDifferenceCompared', 'UnitDifferenceCompared')
    $earliestDates = @('FirstSeen', 'DiscoveredAt', 'InitialNotifiedAt', 'NotifiedAt')
    $latestDates = @('LastSeen', 'ReleaseDate', 'UpdatedAt', 'CompletedAt', 'LastWeightAttemptDate')
    foreach ($row in @($Rows | Sort-Object @{Expression = {
        $dateProperty = $_.PSObject.Properties['UpdatedAt']
        if ($null -eq $dateProperty) { $dateProperty = $_.PSObject.Properties['LastSeen'] }
        if ($null -eq $dateProperty) { $dateProperty = $_.PSObject.Properties['InitialNotifiedAt'] }
        if ($null -ne $dateProperty) { [string]$dateProperty.Value } else { '' }
    }; Descending = $true}, Key)) {
        $row.Name = ConvertTo-MenuDisplayName -Name $row.Name -Brand $row.Brand
        if ($row.Brand -ne 'Lotteria') { $row.Key = ConvertTo-MenuKey -Name $row.Key }
        $id = '{0}|{1}' -f $row.Brand, $row.Key
        if ($FileName -eq 'ending-alerted.csv') { $id += '|' + $row.EndDate }
        if (-not $byId.ContainsKey($id)) {
            $byId[$id] = $row
            continue
        }
        $target = $byId[$id]
        $target.Name = Get-PreferredMenuDisplayName -First $target.Name -Second $row.Name -Brand $row.Brand
        # Keep a price, channel and source together when recovering cached data.
        foreach ($prefix in @('New', 'Rep', 'Representative')) {
            $priceField = $prefix + 'Price'
            $priceProperty = $target.PSObject.Properties[$priceField]
            if ($null -ne $priceProperty -and [string]::IsNullOrWhiteSpace([string]$priceProperty.Value)) {
                foreach ($suffix in @('Price', 'PriceChannel', 'PriceSource')) {
                    $property = $row.PSObject.Properties[$prefix + $suffix]
                    if ($null -ne $property) { $target.($prefix + $suffix) = $property.Value }
                }
            }
        }
        foreach ($property in $row.PSObject.Properties) {
            $field = $property.Name
            $value = [string]$property.Value
            if ($field -in @('Brand', 'Key', 'Name') -or
                $field -match '^(New|Rep|Representative)Price(Channel|Source)?$') { continue }
            $current = [string]$target.$field
            if ($field -in $flags) {
                if ($value -eq 'Y') { $target.$field = 'Y' }
            } elseif ($field -in $earliestDates -or $field -in $latestDates) {
                if (-not [string]::IsNullOrWhiteSpace($value) -and (
                    [string]::IsNullOrWhiteSpace($current) -or
                    ($field -in $earliestDates -and [datetime]$value -lt [datetime]$current) -or
                    ($field -in $latestDates -and [datetime]$value -gt [datetime]$current))) {
                    $target.$field = $value
                }
            } elseif ($field -eq 'Status') {
                if ($value -eq 'Pending') { $target.Status = 'Pending' }
            } elseif ([string]::IsNullOrWhiteSpace($current)) {
                $target.$field = $property.Value
            }
        }
        if ($null -ne $target.PSObject.Properties['Status'] -and $target.Status -eq 'Pending') {
            $target.CompletedAt = ''
        }
    }
    return @($byId.Values | Sort-Object Brand, Key, @{Expression = {
        if ($null -ne $_.PSObject.Properties['EndDate']) { $_.EndDate } else { '' }
    }})
}

function Update-MenuNameState {
    # Caller holds new-menu-alert.lock. Back up only files changed by this migration.
    param([string]$StateDirectory)

    $backupDirectory = Join-Path $StateDirectory ('backups/menu-names-' +
        (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [guid]::NewGuid().ToString('N'))
    foreach ($fileName in $script:MenuStateFiles) {
        $path = Join-Path $StateDirectory $fileName
        $rows = @(Import-CsvState -Path $path)
        if ($rows.Count -eq 0) { continue }
        $before = ($rows | ConvertTo-Csv -NoTypeInformation) -join "`n"
        $normalized = @(Merge-MenuStateRows -Rows $rows -FileName $fileName)
        $after = ($normalized | ConvertTo-Csv -NoTypeInformation) -join "`n"
        if ($before -cne $after) {
            New-Item -ItemType Directory -Path $backupDirectory -Force | Out-Null
            Copy-Item -LiteralPath $path -Destination (Join-Path $backupDirectory $fileName)
            Write-CsvState -Path $path -Rows $normalized
        }
    }
}

function ConvertFrom-MenuDate {
    param(
        [AllowNull()][AllowEmptyString()][string]$Value,
        [ValidateSet('McDonalds', 'BurgerKing')][string]$Brand
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $null
    }

    $parsed = [datetime]::MinValue
    $culture = [Globalization.CultureInfo]::InvariantCulture
    if ($Brand -eq 'BurgerKing') {
        if ([datetime]::TryParseExact(
                $Value.Trim(),
                'yyyy-MM-dd',
                $culture,
                [Globalization.DateTimeStyles]::None,
                [ref]$parsed)) {
            return $parsed
        }
        return $null
    }

    $match = [regex]::Match(
        $Value.Trim(),
        '^(?<year>\d{4})\.(?<month>[A-Za-z]+)\.(?<day>\d{1,2})(?:st|nd|rd|th)\s+(?<time>\d{1,2}:\d{2})$'
    )
    if (-not $match.Success) {
        return $null
    }

    $withoutOrdinal = '{0}.{1}.{2} {3}' -f `
        $match.Groups['year'].Value,
        $match.Groups['month'].Value,
        $match.Groups['day'].Value,
        $match.Groups['time'].Value

    if ([datetime]::TryParseExact(
            $withoutOrdinal,
            'yyyy.MMMM.d H:mm',
            $culture,
            [Globalization.DateTimeStyles]::None,
            [ref]$parsed)) {
        return $parsed
    }
    return $null
}

function Get-CsvColumnValue {
    param(
        [Parameter(Mandatory = $true)][object]$Row,
        [Parameter(Mandatory = $true)][string[]]$Names
    )

    foreach ($name in $Names) {
        $property = $Row.PSObject.Properties[$name]
        if ($null -ne $property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
            return [string]$property.Value
        }
    }
    return ''
}

function Get-MenuContentValue {
    param([object]$Current, [object]$Cached, [string]$Field)
    foreach ($source in @($Current, $Cached)) {
        if ($null -ne $source) {
            $value = Get-CsvColumnValue -Row $source -Names @($Field)
            if ($value) { return $value }
        }
    }
    return ''
}

function Get-BurgerKingMenuContent {
    param([string]$MenuCode, [string]$MenuName, [scriptblock]$Fetcher)
    if ($null -ne $Fetcher) {
        $response = & $Fetcher $MenuCode
    } else {
        # Same official form/envelope used by the existing Burger King clients.
        $message = @{
            header = @{
                result=$true; error_code=''; error_text=''; info_text=''
                message_version=''; login_session_id=''; trcode='BKR0634'
            }
            body = @{ menuCd=$MenuCode }
        } | ConvertTo-Json -Depth 6 -Compress
        $response = Invoke-RestMethod -Uri 'https://www.burgerking.co.kr/burgerking/BKR0634.json' `
            -Method Post -Body @{message=$message} `
            -ContentType 'application/x-www-form-urlencoded; charset=UTF-8' `
            -Headers @{Accept='application/json'; Referer="https://www.burgerking.co.kr/menu/detail/$MenuCode"} `
            -TimeoutSec 8 -ErrorAction Stop
    }
    if ($response -is [string]) { $response = $response | ConvertFrom-Json }
    if ($null -eq $response -or -not $response.PSObject.Properties['body']) {
        throw 'Official detail response has no body.'
    }
    $body = $response.body
    if ($null -eq $body -or -not $body.PSObject.Properties['menuDesc'] -or
        $body.menuDesc -isnot [string] -or [string]::IsNullOrWhiteSpace($body.menuDesc)) {
        throw 'Official detail response has no usable body.menuDesc.'
    }
    $code = Get-CsvColumnValue -Row $body -Names @('menuCd')
    $name = Get-CsvColumnValue -Row $body -Names @('cover_name')
    if (($code -and $code -ne $MenuCode) -or ($name -and
        (ConvertTo-MenuKey (ConvertTo-MenuDisplayName -Name $name -Brand BurgerKing)) -ne
        (ConvertTo-MenuKey (ConvertTo-MenuDisplayName -Name $MenuName -Brand BurgerKing)))) {
        throw 'Official detail response does not match the requested menu.'
    }
    $image = Get-CsvColumnValue -Row $body -Names @('menuImgPath')
    $uri = $null
    if (-not [uri]::TryCreate($image, [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -ne 'https' -or $uri.UserInfo -or
        $uri.Host -notin @('mob-prd.burgerking.co.kr', 'www.burgerking.co.kr')) { $image = '' }
    return [pscustomobject]@{description=$body.menuDesc; imageUrl=$image}
}

function Get-LotteriaMenuContent {
    param([string]$MenuCode, [string]$MenuName, [scriptblock]$Fetcher)
    if ($MenuCode -notmatch '^REP_\d+$') { throw 'Invalid official Lotteria product ID.' }
    $url = "https://www.lotteeatz.com/products/introductions/$($MenuCode)?rccode=brnd_main&brandCode=RIA"
    if ($null -ne $Fetcher) {
        $html = [string](& $Fetcher $url)
    } else {
        $response = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 8 -ErrorAction Stop
        $html = [string]$response.Content
    }
    # Bound the match to the verified product header, ending before its price area.
    # Never use other btext paragraphs (allergens, notices, recommendations).
    $html = [regex]::Replace($html, '(?s)<!--.*?-->', '')
    $header = [regex]::Match($html, '(?is)<div\b[^>]*\bclass\s*=\s*["'']prod-detail-header["''][^>]*>(?<content>.*?)<div\b[^>]*\bclass\s*=\s*["'']prod-tit-wrap["'']')
    if (-not $header.Success) { throw 'Official detail HTML has no product header.' }
    $text = $header.Groups['content'].Value
    $name = [regex]::Match($text, '(?is)<div\b[^>]*\bclass\s*=\s*["'']prod-tit["''][^>]*>(?<name>.*?)(?:<span\b|</div>)')
    $paragraphs = [regex]::Matches($text, '(?is)<p\b[^>]*\bclass\s*=\s*["'']btext["''][^>]*>(?<description>.*?)</p>')
    if (-not $name.Success -or $paragraphs.Count -ne 1) {
        throw 'Official detail HTML has no unambiguous menu name and description.'
    }
    $sourceName = [Net.WebUtility]::HtmlDecode([regex]::Replace($name.Groups['name'].Value, '(?s)<[^>]+>', '')).Trim()
    if ((ConvertTo-MenuKey $sourceName) -ne (ConvertTo-MenuKey $MenuName)) {
        throw 'Official detail page does not match the requested menu.'
    }
    $description = [regex]::Replace($paragraphs[0].Groups['description'].Value, '(?is)<br\s*/?>', "`n")
    $description = [Net.WebUtility]::HtmlDecode([regex]::Replace($description, '(?s)<[^>]+>', '')).Trim()
    if (-not $description) { throw 'Official detail HTML has an empty menu description.' }
    return [pscustomobject]@{description=$description}
}

function Get-MenuContentRole {
    param([object]$Row, [string]$Brand, [datetime]$Now, [int]$RecentDays)
    $name = Get-CsvColumnValue -Row $Row -Names @('menuNm', (ConvertFrom-Utf8Literal '66mU64m0IOydtOumhA=='))
    if (-not $name) { return '' }
    if ($Brand -eq 'BurgerKing' -and $name -match '\(\s*L\s*\)') { return '' }
    $nameKey = ConvertTo-MenuKey ($name -replace '[®™]', '')
    if ($nameKey -eq (ConvertTo-MenuKey (Get-RepresentativeMenuName -Brand $Brand))) { return 'Representative' }
    if ($Brand -eq 'Lotteria') {
        if ((Get-CsvColumnValue -Row $Row -Names @('newTag')) -ceq 'Y') { return 'New' }
        return ''
    }
    $dateField = if ($Brand -eq 'McDonalds') { 'openTimeStart' } else { 'imageDate' }
    $release = ConvertFrom-MenuDate -Value (Get-CsvColumnValue -Row $Row -Names @($dateField)) -Brand $Brand
    $end = ConvertFrom-MenuDate -Value (Get-CsvColumnValue -Row $Row -Names @('openTimeEnd', 'saleEndDate', 'endDate')) -Brand $Brand
    if ($null -ne $release -and $release.Date -ge $Now.Date.AddDays(-$RecentDays) -and
        $release.Date -le $Now.Date.AddDays(7) -and ($null -eq $end -or $end.Date -ge $Now.Date)) { return 'New' }
    return ''
}

# Reuse the last official collection; only missing or changed targets need details.
# Match with the same identity rules as alert ingestion; retain all source columns.
function Merge-MenuContentCsv {
    [CmdletBinding()]
    param([string]$Path, [string]$PreviousPath,
        [ValidateSet('McDonalds', 'BurgerKing', 'Lotteria')][string]$Brand,
        [datetime]$Now = (Get-Date), [int]$RecentDays = 45,
        [scriptblock]$BurgerKingDetailFetcher,
        [scriptblock]$LotteriaDetailFetcher)
    $previous = @{}
    if (Test-Path -LiteralPath $PreviousPath -PathType Leaf) {
        foreach ($row in @(Import-Csv -LiteralPath $PreviousPath -Encoding UTF8)) {
            $key = Get-MenuContentKey -Row $row -Brand $Brand
            $previous[$key] = $row
        }
    }
    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
    foreach ($row in $rows) {
        $key = Get-MenuContentKey -Row $row -Brand $Brand
        $old = if ($previous.ContainsKey($key)) { $previous[$key] } else { $null }
        $role = Get-MenuContentRole -Row $row -Brand $Brand -Now $Now -RecentDays $RecentDays
        if (-not $role) {
            foreach ($field in @('description', 'imageUrl')) {
                $row | Add-Member -NotePropertyName $field -NotePropertyValue '' -Force
            }
            continue
        }
        foreach ($field in @('description', 'imageUrl')) {
            $value = Get-MenuContentValue -Current $row -Cached $old -Field $field
            if ($field -eq 'imageUrl' -and -not (Get-CsvColumnValue -Row $row -Names @('imageUrl'))) {
                $sourceImage = Get-CsvColumnValue -Row $row -Names @('menuImgPath')
                if ($sourceImage) { $value = $sourceImage }
            }
            $row | Add-Member -NotePropertyName $field -NotePropertyValue $value -Force
        }
        if ($Brand -eq 'BurgerKing') {
            $sourceChanged = $null -ne $old -and (
                (Get-CsvColumnValue -Row $row -Names @('menuCd')) -ne (Get-CsvColumnValue -Row $old -Names @('menuCd')) -or
                $row.imageUrl -ne (Get-CsvColumnValue -Row $old -Names @('imageUrl', 'menuImgPath')))
            if (-not $row.description -or -not $row.imageUrl -or $sourceChanged) {
                try {
                    $detail = Get-BurgerKingMenuContent -MenuCode $row.menuCd -MenuName $row.menuNm -Fetcher $BurgerKingDetailFetcher
                    $row.description = $detail.description
                    if (-not $row.imageUrl) { $row.imageUrl = $detail.imageUrl }
                } catch {
                    Write-Warning "Official description unavailable for BurgerKing/$($row.menuNm): $($_.Exception.Message)"
                }
            }
        }
        if ($Brand -eq 'Lotteria') {
            $nameKey = ConvertTo-MenuKey $row.menuNm
            $sourceChanged = $null -ne $old -and (
                $nameKey -ne (ConvertTo-MenuKey $old.menuNm) -or
                $row.imageUrl -ne (Get-CsvColumnValue -Row $old -Names @('imageUrl', 'menuImgPath')))
            if (-not $row.description -or $sourceChanged) {
                try {
                    $detail = Get-LotteriaMenuContent -MenuCode $row.menuCd -MenuName $row.menuNm -Fetcher $LotteriaDetailFetcher
                    $row.description = $detail.description
                } catch {
                    Write-Warning "Official description unavailable for Lotteria/$($row.menuNm): $($_.Exception.Message)"
                }
            }
        }
    }
    Write-CsvState -Path $Path -Rows $rows
}

function Get-MenuContentKey {
    param([object]$Row, [string]$Brand)
    if ($Brand -eq 'Lotteria') { return Get-CsvColumnValue -Row $Row -Names @('menuCd') }
    $name = Get-CsvColumnValue -Row $Row -Names @('menuNm', (ConvertFrom-Utf8Literal '66mU64m0IOydtOumhA=='))
    return ConvertTo-MenuKey (ConvertTo-MenuDisplayName -Name $name -Brand $Brand)
}

function Get-MenuContentReport {
    param([string]$Path, [string]$Brand, [datetime]$Now = (Get-Date), [int]$RecentDays = 45)
    foreach ($row in @(Import-Csv -LiteralPath $Path -Encoding UTF8)) {
        $role = Get-MenuContentRole -Row $row -Brand $Brand -Now $Now -RecentDays $RecentDays
        if (-not $role) { continue }
        $description = Get-CsvColumnValue -Row $row -Names @('description')
        $image = Get-CsvColumnValue -Row $row -Names @('imageUrl')
        [pscustomobject]@{
            Brand=$Brand; Key=(Get-MenuContentKey -Row $row -Brand $Brand)
            Name=(Get-CsvColumnValue -Row $row -Names @('menuNm', (ConvertFrom-Utf8Literal '66mU64m0IOydtOumhA==')))
            Role=$role; description=$description; imageUrl=$image
            ContentStatus=if ($description -and $image) { 'Complete' } else { 'Missing' }
            UpdatedAt=$Now.ToString('o')
        }
    }
}

function Save-MenuContentReport {
    param([string]$StateDirectory, [object[]]$Rows, [string[]]$Brands)
    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    $lock = [IO.File]::Open((Join-Path $StateDirectory 'new-menu-alert.lock'), [IO.FileMode]::OpenOrCreate,
        [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    try {
        $path = Join-Path $StateDirectory 'menu-content.csv'
        $byId = @{}
        foreach ($row in @(Import-CsvState -Path $path | Where-Object Brand -notin $Brands)) {
            $byId['{0}|{1}' -f $row.Brand, $row.Key] = $row
        }
        $current = @{}
        foreach ($row in $Rows) {
            $id = '{0}|{1}' -f $row.Brand, $row.Key
            $byId[$id] = $row
            $current[$id] = $row
        }
        Write-CsvState -Path $path -Rows @($byId.Values | Sort-Object Brand, Role, Name)
        # Update content only in existing comparison records; no price lookups or alerts.
        foreach ($filename in @('menu-records.csv', 'representative-menus.csv')) {
            $recordPath = Join-Path $StateDirectory $filename
            if (-not (Test-Path -LiteralPath $recordPath -PathType Leaf)) { continue }
            $records = @(Import-CsvState -Path $recordPath)
            foreach ($record in $records) {
                $id = '{0}|{1}' -f $record.Brand, $record.Key
                $item = if ($current.ContainsKey($id)) { $current[$id] } else { $null }
                foreach ($field in @('description', 'imageUrl')) {
                    $value = Get-MenuContentValue -Current $item -Cached $record -Field $field
                    $record | Add-Member -NotePropertyName $field -NotePropertyValue $value -Force
                }
            }
            Write-CsvState -Path $recordPath -Rows $records
        }
        return $path
    } finally { $lock.Dispose() }
}

function Get-MenuItemsFromCsv {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]
        [ValidateSet('McDonalds', 'BurgerKing', 'Lotteria')][string]$Brand
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Menu CSV was not found: $Path"
    }

    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
    $byKey = @{}
    foreach ($row in $rows) {
        if ($Brand -eq 'McDonalds') {
            $nameColumn = ConvertFrom-Utf8Literal '66mU64m0IOydtOumhA=='
            $name = [string]$row.$nameColumn
            $releaseDate = ConvertFrom-MenuDate -Value ([string]$row.openTimeStart) -Brand $Brand
            $endDate = ConvertFrom-MenuDate -Value ([string]$row.openTimeEnd) -Brand $Brand
        }
        elseif ($Brand -eq 'BurgerKing') {
            $name = [string]$row.menuNm
            $releaseDate = ConvertFrom-MenuDate -Value ([string]$row.imageDate) -Brand $Brand
            # imageDate is a release-date estimate, never a sale end date. Only
            # explicit end-date columns from the collected source are accepted.
            $endDateValue = Get-CsvColumnValue -Row $row -Names @(
                'saleEndDate', 'endDate', 'openTimeEnd'
            )
            $endDate = ConvertFrom-MenuDate -Value $endDateValue -Brand $Brand
        }
        else {
            $name = [string]$row.menuNm
            $menuCode = Get-CsvColumnValue -Row $row -Names @('menuCd')
            $tag = Get-CsvColumnValue -Row $row -Names @('newTag')
            if ([string]::IsNullOrWhiteSpace($menuCode) -or
                [string]::IsNullOrWhiteSpace($name) -or
                $tag -cnotin @('Y', 'N')) {
                throw "Lotteria CSV contains an invalid menu ID, name, or newTag: $Path"
            }
            $releaseDate = $null
            $endDate = $null
        }

        if ([string]::IsNullOrWhiteSpace($name)) {
            continue
        }

        $name = ConvertTo-MenuDisplayName -Name $name -Brand $Brand
        $key = if ($Brand -eq 'Lotteria') { $menuCode.Trim() } else { ConvertTo-MenuKey -Name $name }
        $price = ConvertTo-PositiveNumber -Value (Get-CsvColumnValue -Row $row -Names @('price')) -Unit price
        $weight = ConvertTo-PositiveNumber -Value (Get-CsvColumnValue -Row $row -Names @('weightG')) -Unit weight
        $priceChannel = if ($Brand -eq 'Lotteria') { 'lotteeatz-brand-page' } else {
            Get-CsvColumnValue -Row $row -Names @('priceChannel')
        }
        if (-not $byKey.ContainsKey($key)) {
            $byKey[$key] = [pscustomobject]@{
                Brand       = $Brand
                Key         = $key
                Name        = $name
                ReleaseDate = $releaseDate
                EndDate     = $endDate
                NewTag      = $Brand -eq 'Lotteria' -and $tag -ceq 'Y'
                Price       = $price
                Weight      = $weight
                PriceChannel = $priceChannel
                description = Get-CsvColumnValue -Row $row -Names @('description')
                imageUrl    = Get-CsvColumnValue -Row $row -Names @('imageUrl', 'menuImgPath')
            }
        }
        else {
            $byKey[$key].Name = Get-PreferredMenuDisplayName -First $byKey[$key].Name -Second $name -Brand $Brand
            if ($Brand -eq 'Lotteria' -and $tag -ceq 'Y') {
                $byKey[$key].NewTag = $true
            }
            if ($null -ne $releaseDate) {
                $existingDate = $byKey[$key].ReleaseDate
                if ($null -eq $existingDate -or $releaseDate -gt $existingDate) {
                    $byKey[$key].ReleaseDate = $releaseDate
                }
            }
            if ($null -ne $endDate) {
                $existingEndDate = $byKey[$key].EndDate
                if ($null -eq $existingEndDate -or $endDate -gt $existingEndDate) {
                    $byKey[$key].EndDate = $endDate
                }
            }
            if ($null -eq $byKey[$key].Price -and $null -ne $price) {
                $byKey[$key].Price = $price
                $byKey[$key].PriceChannel = $priceChannel
            }
            if ($null -eq $byKey[$key].Weight -and $null -ne $weight) {
                $byKey[$key].Weight = $weight
            }
            foreach ($field in @('description', 'imageUrl')) {
                if (-not $byKey[$key].$field) {
                    $byKey[$key].$field = Get-CsvColumnValue -Row $row -Names @($field)
                }
            }
        }
    }

    if ($byKey.Count -eq 0) {
        throw "Menu CSV contains no usable menu names: $Path"
    }

    return @($byKey.Values | Sort-Object Name)
}

function Import-CsvState {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return @()
    }
    return @(Import-Csv -LiteralPath $Path -Encoding UTF8)
}

function Write-CsvState {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowEmptyCollection()][object[]]$Rows
    )

    # Enforce the identity contract at the shared persistence boundary, including
    # future callers that supply names/keys directly instead of using CSV ingestion.
    $fileName = [IO.Path]::GetFileName($Path)
    if ($fileName -in $script:MenuStateFiles -and $null -ne $Rows -and $Rows.Count -gt 0) {
        $Rows = @(Merge-MenuStateRows -Rows $Rows -FileName $fileName)
    }
    $temporaryPath = '{0}.{1}.tmp' -f $Path, ([guid]::NewGuid().ToString('N'))
    if ($null -eq $Rows -or $Rows.Count -eq 0) {
        Set-Content -LiteralPath $temporaryPath -Value '' -Encoding UTF8
    }
    else {
        $Rows | Export-Csv -LiteralPath $temporaryPath -NoTypeInformation -Encoding UTF8
    }
    Copy-Item -LiteralPath $temporaryPath -Destination $Path -Force
    Remove-Item -LiteralPath $temporaryPath -Force
}

function Write-EndingSoonCsv {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowEmptyCollection()][object[]]$Rows
    )

    $parent = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }

    $temporaryPath = '{0}.{1}.tmp' -f $Path, ([guid]::NewGuid().ToString('N'))
    if ($null -eq $Rows -or $Rows.Count -eq 0) {
        Set-Content -LiteralPath $temporaryPath `
            -Value 'Brand,Name,EndDate,DaysRemaining' -Encoding UTF8
    }
    else {
        $Rows | Select-Object Brand, Name, EndDate, DaysRemaining |
            Export-Csv -LiteralPath $temporaryPath -NoTypeInformation -Encoding UTF8
    }
    Copy-Item -LiteralPath $temporaryPath -Destination $Path -Force
    Remove-Item -LiteralPath $temporaryPath -Force
}

function Read-AlertMetadata {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{ lastNotificationDate = $null }
    }

    $content = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($content)) {
        return [pscustomobject]@{ lastNotificationDate = $null }
    }
    return ($content | ConvertFrom-Json)
}

function Write-AlertMetadata {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowNull()][string]$LastNotificationDate
    )

    $temporaryPath = '{0}.{1}.tmp' -f $Path, ([guid]::NewGuid().ToString('N'))
    [pscustomobject]@{
        lastNotificationDate = $LastNotificationDate
    } | ConvertTo-Json | Set-Content -LiteralPath $temporaryPath -Encoding UTF8
    Copy-Item -LiteralPath $temporaryPath -Destination $Path -Force
    Remove-Item -LiteralPath $temporaryPath -Force
}

function Get-ComparisonFlags {
    param([string[]]$Lines)
    $joined = $Lines -join "`n"
    return [pscustomobject]@{
        Price = $joined -match '(?m)^가격 '
        Unit = $joined -match '(?m)^100g당 '
        Weight = $joined -match '(?m)^중량 .* 대비 '
        PriceDifference = $joined -match '(?m)^가격 .* 대비 '
        UnitDifference = $joined -match '(?m)^100g당 .* 대비 '
    }
}

function Get-RepresentativeItem {
    param([object[]]$Items, [string]$Brand)
    $names = @((ConvertTo-MenuKey (Get-RepresentativeMenuName -Brand $Brand)))
    if ($Brand -eq 'Lotteria') { $names += '불고기버거' }
    $found = @($Items | Where-Object {
        $_.Brand -eq $Brand -and (ConvertTo-MenuKey ($_.Name -replace '[®™]', '')) -in $names
    } |
        Select-Object -First 1)
    if ($found.Count -eq 0) { return $null }
    return $found[0]
}

function Save-RepresentativeRecords {
    param([string]$Path, [object[]]$Items, [datetime]$Now)
    $records = @{}
    foreach ($row in @(Import-CsvState -Path $Path)) { $records[$row.Brand] = $row }
    foreach ($brand in @('McDonalds', 'BurgerKing', 'Lotteria')) {
        $item = Get-RepresentativeItem -Items $Items -Brand $brand
        if ($null -eq $item) { continue }
        $old = if ($records.ContainsKey($brand)) { $records[$brand] } else { $null }
        $price = if ($null -ne $item.Price) { [string]$item.Price } elseif ($null -ne $old) { $old.Price } else { '' }
        $weight = if ($null -ne $item.Weight) { [string]$item.Weight } elseif ($null -ne $old) { $old.WeightG } else { '' }
        $records[$brand] = [pscustomobject]@{
            Brand = $brand; Key = $item.Key; Name = $item.Name
            Price = $price
            PriceChannel = if ($null -ne $item.Price) { $item.PriceChannel } elseif ($null -ne $old) { $old.PriceChannel } else { '' }
            PriceSource = if ($item.PSObject.Properties['PriceSource']) { $item.PriceSource } elseif ($null -eq $item.Price -and $null -ne $old) { $old.PriceSource } else { '' }
            WeightG = $weight
            PricePer100g = if ($price -and $weight) {
                [string][math]::Round(100 * [decimal]$price / [decimal]$weight, 0, [MidpointRounding]::AwayFromZero)
            } else { '' }
            UpdatedAt = $Now.ToString('o')
            description = Get-MenuContentValue -Current $item -Cached $old -Field description
            imageUrl = Get-MenuContentValue -Current $item -Cached $old -Field imageUrl
        }
    }
    foreach ($record in $records.Values) {
        foreach ($field in @('description', 'imageUrl')) {
            $value = Get-MenuContentValue -Current $record -Field $field
            $record | Add-Member -NotePropertyName $field -NotePropertyValue $value -Force
        }
    }
    Write-CsvState -Path $Path -Rows @($records.Values | Sort-Object Brand)
}

function Save-MenuRecords {
    param(
        [string]$Path,
        [object[]]$Rows,
        [datetime]$Now,
        [string[]]$ActiveIds,
        [object[]]$Items = @()
    )
    $records = @{}
    foreach ($record in @(Import-CsvState -Path $Path)) {
        $records['{0}|{1}' -f $record.Brand, $record.Key] = $record
    }
    foreach ($row in $Rows) {
        $id = '{0}|{1}' -f $row.Brand, $row.Key
        $old = if ($records.ContainsKey($id)) { $records[$id] } else { $null }
        if ($null -ne $old) {
            # Creating an alert must not erase facts collected independently earlier.
            $cachedColumns = @{ NewPrice='NewPrice'; NewPriceChannel='NewPriceChannel'; NewPriceSource='NewPriceSource'
                NewWeight='NewWeightG'; RepPrice='RepresentativePrice'; RepPriceChannel='RepresentativePriceChannel'
                RepPriceSource='RepresentativePriceSource'; RepWeight='RepresentativeWeightG' }
            foreach ($column in $cachedColumns.Keys) {
                if (-not $row.$column) { $row.$column = $old.($cachedColumns[$column]) }
            }
        }
        $newPrice = ConvertTo-PositiveNumber -Value $row.NewPrice -Unit price
        $repPrice = ConvertTo-PositiveNumber -Value $row.RepPrice -Unit price
        $newWeight = ConvertTo-PositiveNumber -Value $row.NewWeight -Unit weight
        $repWeight = ConvertTo-PositiveNumber -Value $row.RepWeight -Unit weight
        $sameChannel = $null -ne $newPrice -and $null -ne $repPrice -and
            $row.NewPriceChannel -and $row.NewPriceChannel -ne 'unknown' -and
            $row.NewPriceChannel -eq $row.RepPriceChannel
        $newUnit = if ($null -ne $newPrice -and $null -ne $newWeight) {
            100 * $newPrice / $newWeight
        } else { $null }
        $repUnit = if ($null -ne $repPrice -and $null -ne $repWeight) {
            100 * $repPrice / $repWeight
        } else { $null }
        $active = $id -in $ActiveIds
        $records[$id] = [pscustomobject]@{
            Brand = $row.Brand; Key = $row.Key; Name = $row.Name
            description = Get-MenuContentValue -Current $row -Cached $old -Field description
            imageUrl = Get-MenuContentValue -Current $row -Cached $old -Field imageUrl
            RepresentativeMenu = Get-RepresentativeMenuName -Brand $row.Brand
            ReleaseDate = $row.ReleaseDate
            InitialNotifiedAt = $row.InitialNotifiedAt
            Status = if ($active) { 'Pending' } else { 'Complete' }
            UpdatedAt = $Now.ToString('o')
            CompletedAt = if ($active) { '' } elseif ($null -ne $old -and $old.CompletedAt) {
                $old.CompletedAt
            } else { $Now.ToString('o') }
            NewPrice = if ($null -ne $newPrice) { [string]$newPrice } else { '' }
            NewPriceChannel = $row.NewPriceChannel
            NewPriceSource = $row.NewPriceSource
            NewWeightG = if ($null -ne $newWeight) { [string]$newWeight } else { '' }
            RepresentativePrice = if ($null -ne $repPrice) { [string]$repPrice } else { '' }
            RepresentativePriceChannel = $row.RepPriceChannel
            RepresentativePriceSource = $row.RepPriceSource
            RepresentativeWeightG = if ($null -ne $repWeight) { [string]$repWeight } else { '' }
            PriceDifference = if ($sameChannel) { [string]($newPrice - $repPrice) } else { '' }
            PriceChangePercent = if ($sameChannel) {
                [string][math]::Round(100 * ($newPrice - $repPrice) / $repPrice, 1,
                    [MidpointRounding]::AwayFromZero)
            } else { '' }
            WeightDifferenceG = if ($null -ne $newWeight -and $null -ne $repWeight) {
                [string]($newWeight - $repWeight)
            } else { '' }
            WeightChangePercent = if ($null -ne $newWeight -and $null -ne $repWeight) {
                [string][math]::Round(100 * ($newWeight - $repWeight) / $repWeight, 1,
                    [MidpointRounding]::AwayFromZero)
            } else { '' }
            NewPricePer100g = if ($null -ne $newUnit) {
                [string][math]::Round($newUnit, 0, [MidpointRounding]::AwayFromZero)
            } else { '' }
            RepresentativePricePer100g = if ($null -ne $repUnit) {
                [string][math]::Round($repUnit, 0, [MidpointRounding]::AwayFromZero)
            } else { '' }
            UnitPriceChangePercent = if ($sameChannel -and $null -ne $newUnit -and $null -ne $repUnit) {
                [string][math]::Round(100 * ($newUnit - $repUnit) / $repUnit, 1,
                    [MidpointRounding]::AwayFromZero)
            } else { '' }
        }
    }
    foreach ($item in $Items) {
        $id = '{0}|{1}' -f $item.Brand, $item.Key
        if (-not $records.ContainsKey($id)) { continue }
        $record = $records[$id]
        foreach ($field in @('description', 'imageUrl')) {
            $value = Get-MenuContentValue -Current $item -Cached $record -Field $field
            $record | Add-Member -NotePropertyName $field -NotePropertyValue $value -Force
        }
    }
    foreach ($record in $records.Values) {
        foreach ($field in @('description', 'imageUrl')) {
            $value = Get-MenuContentValue -Current $record -Field $field
            $record | Add-Member -NotePropertyName $field -NotePropertyValue $value -Force
        }
    }
    Write-CsvState -Path $Path -Rows @($records.Values | Sort-Object Brand, Key)
}

function Format-ComparisonUpdateMessage {
    param([object[]]$Items, [datetime]$Now, [hashtable]$Details)
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add(('📊 신메뉴 비교 정보 업데이트 ({0})' -f $Now.ToString('yyyy-MM-dd')))
    foreach ($item in $Items) {
        $key = '{0}|{1}' -f $item.Brand, $item.Key
        $line = '• [{0}] {1}' -f $item.Brand, $item.Name
        if ((($lines -join "`n").Length + $line.Length + 1) -gt 3700) { break }
        $lines.Add($line)
        foreach ($detail in $Details[$key]) {
            $detailLine = '  {0}' -f $detail
            if ((($lines -join "`n").Length + $detailLine.Length + 1) -le 3800) {
                $lines.Add($detailLine)
            }
        }
    }
    return $lines -join "`n"
}

function Format-NewMenuMessage {
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][datetime]$Now,
        [hashtable]$ComparisonDetails = @{}
    )

    $labels = @{
        McDonalds = ConvertFrom-Utf8Literal '66el64+E64Kg65Oc'
        BurgerKing = ConvertFrom-Utf8Literal '67KE6rGw7YK5'
        Lotteria = '롯데리아'
    }
    $lines = [Collections.Generic.List[string]]::new()
    $title = ConvertFrom-Utf8Literal '8J+NlCDrsoTqsbDribTsiqQg7Iug66mU64m0IOyVjOumvCAoezB9KQ=='
    $countLine = ConvertFrom-Utf8Literal '7IOI66GcIO2ZleyduO2VnCDrqZTribQgezB96rCc'
    $releaseLabel = ConvertFrom-Utf8Literal '7Lac7Iuc7J28'
    $omittedLine = ConvertFrom-Utf8Literal '7Jm4IHswfeqwnCAo66mU7Iuc7KeAIOq4uOydtCDsoJztlZzsnLzroZwg7IOd6561KQ=='
    $bullet = [char]0x2022
    $lines.Add(($title -f $Now.ToString('yyyy-MM-dd')))
    $lines.Add(($countLine -f $Items.Count))

    foreach ($brand in @('McDonalds', 'BurgerKing', 'Lotteria')) {
        $brandItems = @($Items | Where-Object { $_.Brand -eq $brand } | Sort-Object Name)
        if ($brandItems.Count -eq 0) {
            continue
        }
        $lines.Add('')
        $lines.Add(('[{0}]' -f $labels[$brand]))
        foreach ($item in $brandItems) {
            $suffix = ''
            if (-not [string]::IsNullOrWhiteSpace([string]$item.ReleaseDate)) {
                $suffix = ' ({0} {1})' -f $releaseLabel, ([datetime]$item.ReleaseDate).ToString('yyyy-MM-dd')
            }
            $candidateLine = '{0} {1}{2}' -f $bullet, $item.Name, $suffix
            $currentLength = (($lines -join "`n").Length + $candidateLine.Length + 1)
            if ($currentLength -gt 3800) {
                $remaining = $Items.Count - (@($lines | Where-Object { $_.StartsWith([string]$bullet) }).Count)
                $lines.Add(('{0} {1}' -f $bullet, ($omittedLine -f $remaining)))
                return ($lines -join "`n")
            }
            $lines.Add($candidateLine)
            $comparisonKey = '{0}|{1}' -f $item.Brand, $item.Key
            if ($ComparisonDetails.ContainsKey($comparisonKey)) {
                foreach ($detail in $ComparisonDetails[$comparisonKey]) {
                    $detailLine = '  {0}' -f $detail
                    if ((($lines -join "`n").Length + $detailLine.Length + 1) -le 3800) {
                        $lines.Add($detailLine)
                    }
                }
            }
        }
    }
    return ($lines -join "`n")
}

function Format-EndingMenuMessage {
    param(
        [Parameter(Mandatory = $true)][object[]]$Items,
        [Parameter(Mandatory = $true)][datetime]$Now
    )

    $labels = @{
        McDonalds = ConvertFrom-Utf8Literal '66el64+E64Kg65Oc'
        BurgerKing = ConvertFrom-Utf8Literal '67KE6rGw7YK5'
        Lotteria = '롯데리아'
    }
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add(('⏰ 판매 종료 하루 전 알림 ({0})' -f $Now.ToString('yyyy-MM-dd')))
    $lines.Add(('총 {0}개 메뉴가 내일 판매 종료 예정입니다.' -f $Items.Count))

    foreach ($brand in @('McDonalds', 'BurgerKing', 'Lotteria')) {
        $brandItems = @($Items | Where-Object { $_.Brand -eq $brand } |
            Sort-Object EndDate, Name)
        if ($brandItems.Count -eq 0) {
            continue
        }
        $lines.Add('')
        $lines.Add(('[{0}]' -f $labels[$brand]))
        foreach ($item in $brandItems) {
            $candidateLine = '• {0} (판매 종료 {1})' -f `
                $item.Name, ([datetime]$item.EndDate).ToString('yyyy-MM-dd')
            if ((($lines -join "`n").Length + $candidateLine.Length + 1) -gt 3800) {
                $lines.Add('• 그 외 메뉴가 더 있습니다. 종료 임박 CSV를 확인하세요.')
                return ($lines -join "`n")
            }
            $lines.Add($candidateLine)
        }
    }
    return ($lines -join "`n")
}

function Send-TelegramMessage {
    param(
        [Parameter(Mandatory = $true)][string]$BotToken,
        [Parameter(Mandatory = $true)][string]$ChatId,
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$ApiBaseUrl = 'https://api.telegram.org'
    )

    $uri = '{0}/bot{1}/sendMessage' -f $ApiBaseUrl.TrimEnd('/'), $BotToken
    try {
        $response = Invoke-RestMethod -Method Post -Uri $uri -Body @{
            chat_id                  = $ChatId
            text                     = $Message
            disable_web_page_preview = 'true'
        } -ErrorAction Stop
        if ($null -ne $response.ok -and -not $response.ok) {
            throw 'Telegram returned an unsuccessful response.'
        }
    }
    catch {
        $status = $null
        if ($null -ne $_.Exception.Response) {
            $status = [string]$_.Exception.Response.StatusCode
        }
        if ([string]::IsNullOrWhiteSpace($status)) {
            throw 'Telegram sendMessage request failed (credentials hidden).'
        }
        throw "Telegram sendMessage request failed with HTTP status $status (credentials hidden)."
    }
}

function Invoke-NewMenuAlert {
    [CmdletBinding()]
    param(
        [string]$McDonaldsCsv,
        [string]$BurgerKingCsv,
        [string]$LotteriaCsv,
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [ValidateRange(1, 365)][int]$RecentDays = 45,
        [ValidateRange(0, 30)][int]$FutureToleranceDays = 7,
        [ValidateRange(1, 30)][int]$EndingSoonDays = 5,
        [datetime]$Now = (Get-Date),
        [string]$EndingSoonCsv,
        [string]$TelegramBotToken = $env:TELEGRAM_BOT_TOKEN,
        [string]$TelegramChatId = $env:TELEGRAM_CHAT_ID,
        [string]$TelegramApiBaseUrl = 'https://api.telegram.org',
        [switch]$NotifyExistingRecent,
        [switch]$SkipTelegram,
        [switch]$DoNotReadUserEnvironment,
        [hashtable]$NutritionHtmlByBrand = @{},
        [hashtable]$NutritionJsonByBrand = @{},
        [switch]$SkipExternalNutrition
    )

    if ([string]::IsNullOrWhiteSpace($McDonaldsCsv) -and
        [string]::IsNullOrWhiteSpace($BurgerKingCsv) -and
        [string]::IsNullOrWhiteSpace($LotteriaCsv)) {
        throw 'At least one menu CSV path is required.'
    }

    if (-not $DoNotReadUserEnvironment -and [string]::IsNullOrWhiteSpace($TelegramBotToken)) {
        $TelegramBotToken = [Environment]::GetEnvironmentVariable('TELEGRAM_BOT_TOKEN', 'User')
    }
    if (-not $DoNotReadUserEnvironment -and [string]::IsNullOrWhiteSpace($TelegramChatId)) {
        $TelegramChatId = [Environment]::GetEnvironmentVariable('TELEGRAM_CHAT_ID', 'User')
    }

    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    $lockPath = Join-Path $StateDirectory 'new-menu-alert.lock'
    try {
        $lock = [IO.File]::Open(
            $lockPath,
            [IO.FileMode]::OpenOrCreate,
            [IO.FileAccess]::ReadWrite,
            [IO.FileShare]::None
        )
    }
    catch {
        throw 'Another new-menu alert process is already running.'
    }

    try {
        Update-MenuNameState -StateDirectory $StateDirectory
        $knownPath = Join-Path $StateDirectory 'known-menus.csv'
        $pendingPath = Join-Path $StateDirectory 'pending-new-menus.csv'
        $metadataPath = Join-Path $StateDirectory 'notification.json'
        $endingAlertedPath = Join-Path $StateDirectory 'ending-alerted.csv'
        $comparisonPendingPath = Join-Path $StateDirectory 'pending-comparisons.csv'
        if ([string]::IsNullOrWhiteSpace($EndingSoonCsv)) {
            $EndingSoonCsv = Join-Path $StateDirectory 'ending-soon-menus.csv'
        }
        $knownRows = @(Import-CsvState -Path $knownPath)
        foreach ($row in $knownRows) {
            if ($null -eq $row.PSObject.Properties['EverNewTag']) {
                $row | Add-Member -NotePropertyName EverNewTag -NotePropertyValue ''
            }
        }
        $pendingRows = @(Import-CsvState -Path $pendingPath)
        $endingAlertedRows = @(Import-CsvState -Path $endingAlertedPath)
        $comparisonPendingRows = @(Import-CsvState -Path $comparisonPendingPath)
        foreach ($row in $comparisonPendingRows) {
            foreach ($column in @('WeightShown','WeightCompared','PriceDifferenceCompared','UnitDifferenceCompared',
                'NewPrice','NewPriceChannel','NewPriceSource','RepPrice','RepPriceChannel',
                'RepPriceSource','NewWeight','RepWeight','LastWeightAttemptDate')) {
                if ($null -eq $row.PSObject.Properties[$column]) {
                    $row | Add-Member -NotePropertyName $column -NotePropertyValue ''
                }
            }
        }
        $metadata = Read-AlertMetadata -Path $metadataPath

        $knownById = @{}
        foreach ($row in $knownRows) {
            $knownById['{0}|{1}' -f $row.Brand, $row.Key] = $row
        }
        $pendingById = @{}
        foreach ($row in $pendingRows) {
            $pendingById['{0}|{1}' -f $row.Brand, $row.Key] = $row
        }

        $sources = [Collections.Generic.List[object]]::new()
        $currentItems = [Collections.Generic.List[object]]::new()
        if (-not [string]::IsNullOrWhiteSpace($McDonaldsCsv)) {
            $sources.Add([pscustomobject]@{ Brand = 'McDonalds'; Path = $McDonaldsCsv })
        }
        if (-not [string]::IsNullOrWhiteSpace($BurgerKingCsv)) {
            $sources.Add([pscustomobject]@{ Brand = 'BurgerKing'; Path = $BurgerKingCsv })
        }
        if (-not [string]::IsNullOrWhiteSpace($LotteriaCsv)) {
            $sources.Add([pscustomobject]@{ Brand = 'Lotteria'; Path = $LotteriaCsv })
        }

        $newCandidateCount = 0
        foreach ($source in $sources) {
            $brandWasKnown = @($knownRows | Where-Object { $_.Brand -eq $source.Brand }).Count -gt 0
            $items = @(Get-MenuItemsFromCsv -Path $source.Path -Brand $source.Brand)
            foreach ($item in $items) {
                $currentItems.Add($item)
                $id = '{0}|{1}' -f $item.Brand, $item.Key
                $releaseText = if ($null -eq $item.ReleaseDate) { '' } else { $item.ReleaseDate.ToString('o') }
                $wasKnown = $knownById.ContainsKey($id)
                $hadNewTag = $wasKnown -and $knownById[$id].EverNewTag -eq 'Y'
                $shouldEvaluate = $brandWasKnown -or $NotifyExistingRecent
                $isRecent = $null -eq $item.ReleaseDate -or (
                    $item.ReleaseDate.Date -ge $Now.Date.AddDays(-$RecentDays) -and
                    $item.ReleaseDate.Date -le $Now.Date.AddDays($FutureToleranceDays)
                )
                $isCandidate = if ($item.Brand -eq 'Lotteria') {
                    $item.NewTag -and -not $hadNewTag
                } else {
                    -not $wasKnown -and $isRecent
                }
                if ($knownById.ContainsKey($id)) {
                    $known = $knownById[$id]
                    $known.Name = $item.Name
                    $known.LastSeen = $Now.ToString('o')
                    if ($item.Brand -eq 'Lotteria' -and $item.NewTag) {
                        $known.EverNewTag = 'Y'
                    }
                    if (-not [string]::IsNullOrWhiteSpace($releaseText)) {
                        $known.ReleaseDate = $releaseText
                    }
                }
                else {
                    $known = [pscustomobject]@{
                        Brand       = $item.Brand
                        Key         = $item.Key
                        Name        = $item.Name
                        FirstSeen   = $Now.ToString('o')
                        LastSeen    = $Now.ToString('o')
                        ReleaseDate = $releaseText
                        EverNewTag  = if ($item.Brand -eq 'Lotteria' -and $item.NewTag) { 'Y' } else { '' }
                    }
                    $knownById[$id] = $known
                }
                if ($shouldEvaluate -and $isCandidate -and -not $pendingById.ContainsKey($id)) {
                    $pendingById[$id] = [pscustomobject]@{
                        Brand       = $item.Brand
                        Key         = $item.Key
                        Name        = $item.Name
                        ReleaseDate = $releaseText
                        DiscoveredAt = $Now.ToString('o')
                    }
                    $newCandidateCount++
                }
                if ($pendingById.ContainsKey($id)) { $pendingById[$id].Name = $item.Name }
            }
        }

        $knownOutput = @($knownById.Values | Sort-Object Brand, Key)
        $pendingOutput = @($pendingById.Values | Sort-Object Brand, Key)
        Write-CsvState -Path $knownPath -Rows $knownOutput
        Write-CsvState -Path $pendingPath -Rows $pendingOutput
        # Refresh content for completed records as well as pending comparisons.
        $contentRecordPath = Join-Path $StateDirectory 'menu-records.csv'
        if (Test-Path -LiteralPath $contentRecordPath -PathType Leaf) {
            Save-MenuRecords -Path $contentRecordPath -Rows @() -Items @($currentItems) -Now $Now -ActiveIds @()
        }
        $contentRepresentativePath = Join-Path $StateDirectory 'representative-menus.csv'
        if (Test-Path -LiteralPath $contentRepresentativePath -PathType Leaf) {
            Save-RepresentativeRecords -Path $contentRepresentativePath -Items @($currentItems) -Now $Now
        }

        $endingSoon = @($currentItems |
            Where-Object {
                if ($null -eq $_.EndDate) {
                    return $false
                }
                $daysRemaining = [int]($_.EndDate.Date - $Now.Date).TotalDays
                return $daysRemaining -ge 0 -and $daysRemaining -le $EndingSoonDays
            } |
            ForEach-Object {
                [pscustomobject]@{
                    Brand = $_.Brand
                    Key = $_.Key
                    Name = $_.Name
                    EndDate = $_.EndDate.ToString('o')
                    DaysRemaining = [int]($_.EndDate.Date - $Now.Date).TotalDays
                }
            } |
            Sort-Object DaysRemaining, Brand, Name)
        Write-EndingSoonCsv -Path $EndingSoonCsv -Rows $endingSoon

        $endingAlertedById = @{}
        foreach ($row in $endingAlertedRows) {
            $endingAlertedById['{0}|{1}|{2}' -f $row.Brand, $row.Key, $row.EndDate] = $row
        }
        $endingDue = @($endingSoon | Where-Object {
                if ($_.DaysRemaining -ne 1) {
                    return $false
                }
                $endingId = '{0}|{1}|{2}' -f $_.Brand, $_.Key, $_.EndDate
                return -not $endingAlertedById.ContainsKey($endingId)
            })

        $today = $Now.ToString('yyyy-MM-dd')
        $canSendNewMenus = $pendingOutput.Count -gt 0 -and
            [string]$metadata.lastNotificationDate -ne $today
        $comparisonDetails = @{}
        $newMenuMessage = if ($canSendNewMenus) {
            try {
                $comparisonDetails = Get-ComparisonDetails `
                    -PendingItems $pendingOutput `
                    -CurrentItems @($currentItems) `
                    -Kind Weight `
                    -NutritionHtmlByBrand $NutritionHtmlByBrand `
                    -NutritionJsonByBrand $NutritionJsonByBrand `
                    -SkipExternalNutrition:$SkipExternalNutrition
            } catch {
                Write-Warning "Menu comparison unavailable: $($_.Exception.Message)"
            }
            Format-NewMenuMessage -Items $pendingOutput -Now $Now -ComparisonDetails $comparisonDetails
        } else { '' }
        $comparisonById = @{}
        foreach ($row in $comparisonPendingRows) {
            $comparisonById['{0}|{1}' -f $row.Brand, $row.Key] = $row
        }
        $endingMessage = if ($endingDue.Count -gt 0) {
            Format-EndingMenuMessage -Items $endingDue -Now $Now
        } else { '' }

        if ($canSendNewMenus -or $endingDue.Count -gt 0) {
            if (-not $SkipTelegram) {
                if ([string]::IsNullOrWhiteSpace($TelegramBotToken)) {
                    throw 'TELEGRAM_BOT_TOKEN is not configured. Pending alerts were kept for retry.'
                }
                if ([string]::IsNullOrWhiteSpace($TelegramChatId)) {
                    throw 'TELEGRAM_CHAT_ID is not configured. Pending alerts were kept for retry.'
                }
            }
        }

        if ($canSendNewMenus) {
            if (-not $SkipTelegram) {
                Send-TelegramMessage `
                    -BotToken $TelegramBotToken `
                    -ChatId $TelegramChatId `
                    -Message $newMenuMessage `
                    -ApiBaseUrl $TelegramApiBaseUrl
            }
            Write-CsvState -Path $pendingPath -Rows @()
            Write-AlertMetadata -Path $metadataPath -LastNotificationDate $today
            foreach ($item in $pendingOutput) {
                $key = '{0}|{1}' -f $item.Brand, $item.Key
                $candidate = @($currentItems | Where-Object {
                    $_.Brand -eq $item.Brand -and $_.Key -eq $item.Key
                } | Select-Object -First 1)[0]
                $representative = Get-RepresentativeItem -Items @($currentItems) -Brand $item.Brand
                $weightFlags = Get-ComparisonFlags -Lines $comparisonDetails[$key]
                $comparisonById[$key] = [pscustomobject]@{
                    Brand = $item.Brand; Key = $item.Key; Name = $item.Name
                    ReleaseDate = $item.ReleaseDate
                    InitialNotifiedAt = $Now.ToString('o')
                    PriceCompared = 'N'; UnitCompared = 'N'
                    WeightShown = if ($comparisonDetails[$key] -match '^중량 ') { 'Y' } else { 'N' }
                    WeightCompared = if ($weightFlags.Weight) { 'Y' } else { 'N' }
                    PriceDifferenceCompared = 'N'; UnitDifferenceCompared = 'N'
                    NewPrice = ''; NewPriceChannel = ''; NewPriceSource = ''
                    RepPrice = ''; RepPriceChannel = ''; RepPriceSource = ''
                    NewWeight = if ($null -ne $candidate.Weight) { [string]$candidate.Weight } else { '' }
                    RepWeight = if ($null -ne $representative -and $null -ne $representative.Weight) { [string]$representative.Weight } else { '' }
                    LastWeightAttemptDate = $today
                }
            }
            Write-CsvState -Path $comparisonPendingPath -Rows @($comparisonById.Values | Sort-Object Brand, Key)
            Save-MenuRecords -Path (Join-Path $StateDirectory 'menu-records.csv') `
                -Items @($currentItems) -Rows @($comparisonById.Values) -Now $Now -ActiveIds @($comparisonById.Keys)
        }

        if ($endingDue.Count -gt 0) {
            if (-not $SkipTelegram) {
                Send-TelegramMessage `
                    -BotToken $TelegramBotToken `
                    -ChatId $TelegramChatId `
                    -Message $endingMessage `
                    -ApiBaseUrl $TelegramApiBaseUrl
            }
            foreach ($item in $endingDue) {
                $endingId = '{0}|{1}|{2}' -f $item.Brand, $item.Key, $item.EndDate
                $endingAlertedById[$endingId] = [pscustomobject]@{
                    Brand = $item.Brand
                    Key = $item.Key
                    Name = $item.Name
                    EndDate = $item.EndDate
                    NotifiedAt = $Now.ToString('o')
                }
            }
            Write-CsvState -Path $endingAlertedPath `
                -Rows @($endingAlertedById.Values | Sort-Object Brand, Key, EndDate)
        }

        $messages = @(@($newMenuMessage, $endingMessage) | Where-Object {
                -not [string]::IsNullOrWhiteSpace($_)
            })
        $sentAnything = $canSendNewMenus -or $endingDue.Count -gt 0
        if ($sentAnything) {
            return [pscustomobject]@{
                Status = if ($SkipTelegram) { 'Simulated' } else { 'Sent' }
                NewCandidateCount = $newCandidateCount
                PendingCount = if ($canSendNewMenus) { 0 } else { $pendingOutput.Count }
                EndingSoonCount = $endingSoon.Count
                EndingAlertCount = $endingDue.Count
                Sent = $true
                Message = ($messages -join "`n`n")
                # Only the new-menu part goes on to subscribers.
                NewMenuMessage = if ($canSendNewMenus) { $newMenuMessage } else { '' }
                EndingSoonCsv = $EndingSoonCsv
            }
        }

        return [pscustomobject]@{
            Status = if ($pendingOutput.Count -gt 0) {
                'DeferredUntilNextDay'
            } else {
                'NoNewMenus'
            }
            NewCandidateCount = $newCandidateCount
            PendingCount = $pendingOutput.Count
            EndingSoonCount = $endingSoon.Count
            EndingAlertCount = 0
            Sent = $false
            Message = ''
            EndingSoonCsv = $EndingSoonCsv
        }
    }
    finally {
        if ($null -ne $lock) {
            $lock.Dispose()
        }
    }
}

function Invoke-PriceComparisonAlert {
    [CmdletBinding()]
    param(
        [string]$McDonaldsCsv,
        [string]$BurgerKingCsv,
        [string]$LotteriaCsv,
        [Parameter(Mandatory = $true)][string]$StateDirectory,
        [datetime]$Now = (Get-Date),
        [string]$TelegramBotToken = $env:TELEGRAM_BOT_TOKEN,
        [string]$TelegramChatId = $env:TELEGRAM_CHAT_ID,
        [string]$TelegramApiBaseUrl = 'https://api.telegram.org',
        [switch]$SkipTelegram,
        [switch]$DoNotReadUserEnvironment,
        [hashtable]$NutritionHtmlByBrand = @{},
        [hashtable]$NutritionJsonByBrand = @{},
        [hashtable]$BlogItemsByMenu = @{},
        [switch]$SkipExternalNutrition,
        [switch]$CollectOnly,
        [ValidateRange(1, 365)][int]$RecentDays = 45
    )
    if (-not $DoNotReadUserEnvironment -and [string]::IsNullOrWhiteSpace($TelegramBotToken)) {
        $TelegramBotToken = [Environment]::GetEnvironmentVariable('TELEGRAM_BOT_TOKEN', 'User')
    }
    if (-not $DoNotReadUserEnvironment -and [string]::IsNullOrWhiteSpace($TelegramChatId)) {
        $TelegramChatId = [Environment]::GetEnvironmentVariable('TELEGRAM_CHAT_ID', 'User')
    }
    New-Item -ItemType Directory -Force -Path $StateDirectory | Out-Null
    $lockPath = Join-Path $StateDirectory 'new-menu-alert.lock'
    try {
        $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate,
            [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    } catch {
        throw 'Another new-menu alert process is already running.'
    }
    try {
        if (-not $CollectOnly) { Update-MenuNameState -StateDirectory $StateDirectory }
        $pendingPath = Join-Path $StateDirectory 'pending-comparisons.csv'
        $rows = @(Import-CsvState -Path $pendingPath)
        if ($rows.Count -eq 0 -and -not $CollectOnly) {
            return [pscustomobject]@{ Status = 'NoPendingComparisons'; Sent = $false; Message = '' }
        }
        $stateColumns = @('WeightShown','WeightCompared','PriceDifferenceCompared','UnitDifferenceCompared',
            'NewPrice','NewPriceChannel','NewPriceSource','RepPrice','RepPriceChannel',
            'RepPriceSource','NewWeight','RepWeight','LastWeightAttemptDate')
        foreach ($row in $rows) {
            foreach ($column in $stateColumns) {
                if ($null -eq $row.PSObject.Properties[$column]) {
                    $row | Add-Member -NotePropertyName $column -NotePropertyValue ''
                }
            }
        }
        $currentItems = [Collections.Generic.List[object]]::new()
        foreach ($source in @(
            [pscustomobject]@{Brand='McDonalds';Path=$McDonaldsCsv},
            [pscustomobject]@{Brand='BurgerKing';Path=$BurgerKingCsv},
            [pscustomobject]@{Brand='Lotteria';Path=$LotteriaCsv}
        )) {
            if (-not [string]::IsNullOrWhiteSpace($source.Path)) {
                foreach ($item in @(Get-MenuItemsFromCsv -Path $source.Path -Brand $source.Brand)) {
                    $currentItems.Add($item)
                }
            }
        }
        $recordPath = Join-Path $StateDirectory 'menu-records.csv'
        $representativePath = Join-Path $StateDirectory 'representative-menus.csv'
        $savedById = @{}
        foreach ($saved in @(Import-CsvState -Path $recordPath)) {
            $savedKey = if ($saved.Brand -eq 'Lotteria') { $saved.Key } else { ConvertTo-MenuKey $saved.Name }
            $savedById['{0}|{1}' -f $saved.Brand, $savedKey] = $saved
        }
        $representativeIds = @{}
        foreach ($brand in @('McDonalds', 'BurgerKing', 'Lotteria')) {
            $rep = Get-RepresentativeItem -Items @($currentItems) -Brand $brand
            if ($null -ne $rep) { $representativeIds['{0}|{1}' -f $brand, $rep.Key] = $true }
        }
        if ($CollectOnly) {
            $pendingById = @{}
            foreach ($row in $rows) { $pendingById['{0}|{1}' -f $row.Brand, $row.Key] = $row }
            $rows = @($currentItems | Where-Object {
                $id = '{0}|{1}' -f $_.Brand, $_.Key
                $recent = if ($_.Brand -eq 'Lotteria') { $_.NewTag } else {
                    $null -ne $_.ReleaseDate -and $_.ReleaseDate.Date -ge $Now.Date.AddDays(-$RecentDays) -and
                        $_.ReleaseDate.Date -le $Now.Date.AddDays(7)
                }
                $active = $null -eq $_.EndDate -or $_.EndDate.Date -ge $Now.Date
                $isLarge = $_.Brand -eq 'BurgerKing' -and $_.Name -match '\(\s*L\s*\)'
                -not $isLarge -and ($representativeIds.ContainsKey($id) -or
                    ($active -and ($recent -or $pendingById.ContainsKey($id) -or
                        ($savedById.ContainsKey($id) -and $savedById[$id].Status -eq 'Pending'))))
            } | ForEach-Object {
                $id = '{0}|{1}' -f $_.Brand, $_.Key
                $pending = if ($pendingById.ContainsKey($id)) { $pendingById[$id] } else { $null }
                $row = [pscustomobject]@{
                    Brand=$_.Brand; Key=$_.Key; Name=$_.Name
                    ReleaseDate=if ($null -ne $_.ReleaseDate) { $_.ReleaseDate.ToString('o') } else { '' }
                    InitialNotifiedAt=if ($null -ne $pending) { $pending.InitialNotifiedAt }
                        elseif ($savedById.ContainsKey($id)) { $savedById[$id].InitialNotifiedAt } else { '' }
                    PriceCompared=''; UnitCompared=''
                }
                foreach ($column in $stateColumns) {
                    $row | Add-Member -NotePropertyName $column -NotePropertyValue ''
                }
                $row
            })
        }
        # Collection and notification share cached facts, but never notification flags.
        $cacheColumns = @{ NewPrice='NewPrice'; NewPriceChannel='NewPriceChannel'; NewPriceSource='NewPriceSource'
            NewWeight='NewWeightG'; RepPrice='RepresentativePrice'; RepPriceChannel='RepresentativePriceChannel'
            RepPriceSource='RepresentativePriceSource'; RepWeight='RepresentativeWeightG' }
        foreach ($row in $rows) {
            $id = '{0}|{1}' -f $row.Brand, $row.Key
            if (-not $savedById.ContainsKey($id)) { continue }
            $saved = $savedById[$id]
            foreach ($column in $cacheColumns.Keys) {
                if (-not $row.$column) { $row.$column = $saved.($cacheColumns[$column]) }
            }
        }
        foreach ($saved in @(Import-CsvState -Path $representativePath)) {
            $rep = Get-RepresentativeItem -Items @($currentItems) -Brand $saved.Brand
            if ($null -eq $rep) { continue }
            if ($null -eq $rep.Price) {
                $rep.Price = ConvertTo-PositiveNumber $saved.Price -Unit price
                $rep.PriceChannel = $saved.PriceChannel
                $rep | Add-Member -NotePropertyName PriceSource -NotePropertyValue $saved.PriceSource -Force
            }
            if ($null -eq $rep.Weight) { $rep.Weight = ConvertTo-PositiveNumber $saved.WeightG -Unit weight }
        }
        foreach ($row in $rows) {
            $candidate = @($currentItems | Where-Object {
                $_.Brand -eq $row.Brand -and $_.Key -eq $row.Key
            } | Select-Object -First 1)
            if ($candidate.Count -eq 0) { continue }
            $item = $candidate[0]
            $row.Name = $item.Name
            $representative = Get-RepresentativeItem -Items @($currentItems) -Brand $row.Brand
            if ($null -eq $item.Price -and $row.NewPrice) {
                $item.Price = ConvertTo-PositiveNumber -Value $row.NewPrice -Unit price
                $item.PriceChannel = $row.NewPriceChannel
                if ($row.NewPriceSource) {
                    $item | Add-Member -NotePropertyName PriceSource -NotePropertyValue $row.NewPriceSource -Force
                }
            }
            if ($null -eq $item.Weight -and $row.NewWeight) {
                $item.Weight = ConvertTo-PositiveNumber -Value $row.NewWeight -Unit weight
            }
            if ($null -ne $representative) {
                if ($null -eq $representative.Price -and $row.RepPrice) {
                    $representative.Price = ConvertTo-PositiveNumber -Value $row.RepPrice -Unit price
                    $representative.PriceChannel = $row.RepPriceChannel
                    $representative | Add-Member -NotePropertyName PriceSource -NotePropertyValue $row.RepPriceSource -Force
                }
                if ($null -eq $representative.Weight -and $row.RepWeight) {
                    $representative.Weight = ConvertTo-PositiveNumber -Value $row.RepWeight -Unit weight
                }
            }
        }
        $due = @($rows | Where-Object {
            $candidate = $_
            ($CollectOnly -or $Now -ge [datetime]$candidate.InitialNotifiedAt) -and
                @($currentItems | Where-Object {
                    $_.Brand -eq $candidate.Brand -and $_.Key -eq $candidate.Key
                }).Count -gt 0
        })
        if ($due.Count -eq 0) {
            return [pscustomobject]@{ Status = 'NoCurrentMenus'; Sent = $false; Message = '' }
        }
        $credentials = Get-NaverCredentials -ProjectRoot (Split-Path -Parent $PSScriptRoot)
        if (($credentials.Id -and $credentials.Secret) -or $BlogItemsByMenu.Count -gt 0) {
            $attemptPath = Join-Path $StateDirectory 'naver-price-attempts.csv'
            $attempts = @(Import-CsvState -Path $attemptPath)
            $attempted = @{}
            foreach ($attempt in $attempts) {
                if ($null -eq $attempt.PSObject.Properties['ResultLimit']) {
                    $attempt | Add-Member -NotePropertyName ResultLimit -NotePropertyValue '10'
                }
                if ($attempt.Date -eq $Now.ToString('yyyy-MM-dd') -and $attempt.ResultLimit -eq '100') {
                    $attempted['{0}|{1}' -f $attempt.Brand, $attempt.MenuName] = $true
                }
            }
            $targets = [Collections.Generic.List[object]]::new()
            foreach ($pending in $due) {
                foreach ($item in @($currentItems | Where-Object {
                    $_.Brand -eq $pending.Brand -and $_.Key -eq $pending.Key
                })) { $targets.Add($item) }
                $rep = Get-RepresentativeItem -Items @($currentItems) -Brand $pending.Brand
                if ($null -ne $rep) { $targets.Add($rep) }
            }
            foreach ($item in $targets) {
                if ($null -ne $item.Price) { continue }
                if (-not $CollectOnly -and $representativeIds.ContainsKey(('{0}|{1}' -f $item.Brand, $item.Key))) {
                    $hasCandidatePrice = @($targets | Where-Object {
                        $_.Brand -eq $item.Brand -and
                            -not $representativeIds.ContainsKey(('{0}|{1}' -f $_.Brand, $_.Key)) -and
                            $null -ne $_.Price
                    }).Count -gt 0
                    if (-not $hasCandidatePrice) { continue }
                }
                $id = '{0}|{1}' -f $item.Brand, $item.Name
                if ($attempted.ContainsKey($id)) { continue }
                $attempted[$id] = $true
                try {
                    $found = if ($BlogItemsByMenu.ContainsKey($item.Name)) {
                        Get-NaverSinglePrice -Items @($BlogItemsByMenu[$item.Name]) -MenuName $item.Name
                    } elseif ($credentials.Id -and $credentials.Secret) {
                        Search-NaverBlogSinglePrice -MenuName $item.Name `
                            -ClientId $credentials.Id -ClientSecret $credentials.Secret
                    } else { $null }
                    # A connection failure is not a search miss: allow another run today.
                    $attempts += [pscustomobject]@{
                        Date=$Now.ToString('yyyy-MM-dd'); Brand=$item.Brand; MenuName=$item.Name; ResultLimit='100'
                    }
                    if ($null -ne $found) {
                        $item.Price = $found.Price
                        $item.PriceChannel = $found.Channel
                        $item | Add-Member -NotePropertyName PriceSource -NotePropertyValue $found.Sources[0] -Force
                    }
                } catch {
                    Write-Warning "Naver blog price unavailable for $($item.Name): $($_.Exception.Message)"
                }
            }
            Write-CsvState -Path $attemptPath -Rows @($attempts | Where-Object {
                $_.Date -eq $Now.ToString('yyyy-MM-dd')
            })
        }
        $weightDue = @($due | Where-Object {
            $_.WeightCompared -ne 'Y' -and
                $_.LastWeightAttemptDate -ne $Now.ToString('yyyy-MM-dd')
        })
        $weightDetails = @{}
        if ($weightDue.Count -gt 0) {
            try {
                $weightDetails = Get-ComparisonDetails -PendingItems $weightDue `
                    -CurrentItems @($currentItems) -Kind Weight `
                    -NutritionHtmlByBrand $NutritionHtmlByBrand `
                    -NutritionJsonByBrand $NutritionJsonByBrand `
                    -SkipExternalNutrition:$SkipExternalNutrition
            } catch {
                Write-Warning "Weight comparison unavailable: $($_.Exception.Message)"
            }
            foreach ($row in $weightDue) {
                $row.LastWeightAttemptDate = $Now.ToString('yyyy-MM-dd')
            }
        }
        foreach ($row in $due) {
            $item = @($currentItems | Where-Object {
                $_.Brand -eq $row.Brand -and $_.Key -eq $row.Key
            } | Select-Object -First 1)[0]
            $representative = Get-RepresentativeItem -Items @($currentItems) -Brand $row.Brand
            if ($null -ne $item.Price) {
                $row.NewPrice = [string]$item.Price
                $row.NewPriceChannel = [string]$item.PriceChannel
                if ($item.PSObject.Properties['PriceSource']) { $row.NewPriceSource = [string]$item.PriceSource }
            }
            if ($null -ne $item.Weight) { $row.NewWeight = [string]$item.Weight }
            if ($null -ne $representative) {
                if ($null -ne $representative.Price) {
                    $row.RepPrice = [string]$representative.Price
                    $row.RepPriceChannel = [string]$representative.PriceChannel
                    if ($representative.PSObject.Properties['PriceSource']) {
                        $row.RepPriceSource = [string]$representative.PriceSource
                    }
                }
                if ($null -ne $representative.Weight) { $row.RepWeight = [string]$representative.Weight }
            }
        }
        $details = @{}
        try {
            $details = Get-ComparisonDetails -PendingItems $due -CurrentItems @($currentItems) `
                -Kind Price -SkipExternalNutrition
        } catch {
            Write-Warning "Price comparison unavailable: $($_.Exception.Message)"
        }
        foreach ($row in $weightDue) {
            $key = '{0}|{1}' -f $row.Brand, $row.Key
            if ($weightDetails.ContainsKey($key)) {
                $existing = if ($details.ContainsKey($key)) { @($details[$key]) } else { @() }
                $details[$key] = $existing + @($weightDetails[$key])
            }
        }
        Save-RepresentativeRecords -Path $representativePath -Items @($currentItems) -Now $Now
        if ($CollectOnly) {
            $newRows = @($rows | Where-Object {
                -not $representativeIds.ContainsKey(('{0}|{1}' -f $_.Brand, $_.Key))
            })
            $incomplete = @($newRows | Where-Object {
                -not ($_.NewPrice -and $_.NewWeight -and $_.RepPrice -and $_.RepWeight)
            } | ForEach-Object { '{0}|{1}' -f $_.Brand, $_.Key })
            Save-MenuRecords -Path $recordPath -Items @($currentItems) -Rows $newRows -Now $Now -ActiveIds $incomplete
            return [pscustomobject]@{
                Status='Collected'; Sent=$false; Message=''
                NewMenuCount=$newRows.Count; RepresentativeCount=$representativeIds.Count
                MenuRecordsCsv=$recordPath; RepresentativeCsv=$representativePath
            }
        }
        Write-CsvState -Path $pendingPath -Rows $rows
        Save-MenuRecords -Path (Join-Path $StateDirectory 'menu-records.csv') `
            -Items @($currentItems) -Rows $rows -Now $Now -ActiveIds @($rows | ForEach-Object { '{0}|{1}' -f $_.Brand, $_.Key })
        $newDetails = @{}
        $updates = @($due | Where-Object {
            $row = $_
            $key = '{0}|{1}' -f $row.Brand, $row.Key
            $newDetails[$key] = @($details[$key] | Where-Object {
                $line = [string]$_
                ($line.StartsWith('가격') -and
                    ($row.PriceCompared -ne 'Y' -or
                        ($line.Contains(' 대비 ') -and $row.PriceDifferenceCompared -ne 'Y'))) -or
                ($line.StartsWith('100g당') -and
                    ($row.UnitCompared -ne 'Y' -or
                        ($line.Contains(' 대비 ') -and $row.UnitDifferenceCompared -ne 'Y'))) -or
                ($line.StartsWith('중량') -and
                    ($row.WeightShown -ne 'Y' -or
                        ($line.Contains(' 대비 ') -and $row.WeightCompared -ne 'Y')))
            })
            # One follow-up message per menu: wait until price and weight are both known,
            # which is exactly when the per-100g line can be calculated.
            $ready = @($details[$key] | Where-Object { ([string]$_).StartsWith('100g당') }).Count -gt 0
            $ready -and $newDetails[$key].Count -gt 0
        })
        if ($updates.Count -eq 0) {
            $remaining = @($rows | Where-Object {
                -not ($_.PriceCompared -eq 'Y' -and $_.UnitCompared -eq 'Y' -and
                    $_.WeightCompared -eq 'Y' -and $_.NewPrice -and $_.RepPrice -and
                    $_.NewWeight -and $_.RepWeight)
            })
            if ($remaining.Count -ne $rows.Count) {
                Write-CsvState -Path $pendingPath -Rows $remaining
                Save-MenuRecords -Path (Join-Path $StateDirectory 'menu-records.csv') `
                    -Items @($currentItems) -Rows $rows -Now $Now `
                    -ActiveIds @($remaining | ForEach-Object { '{0}|{1}' -f $_.Brand, $_.Key })
            }
            return [pscustomobject]@{
                Status = if ($remaining.Count -eq 0) { 'Complete' } else { 'WaitingForMissingData' }
                Sent = $false; Message = ''
            }
        }
        $message = Format-ComparisonUpdateMessage -Items $updates -Now $Now -Details $newDetails
        if (-not $SkipTelegram) {
            if ([string]::IsNullOrWhiteSpace($TelegramBotToken) -or
                [string]::IsNullOrWhiteSpace($TelegramChatId)) {
                throw 'Telegram credentials are not configured. Price comparisons were kept for retry.'
            }
            Send-TelegramMessage -BotToken $TelegramBotToken -ChatId $TelegramChatId `
                -Message $message -ApiBaseUrl $TelegramApiBaseUrl
        }
        $byId = @{}
        foreach ($row in $rows) { $byId['{0}|{1}' -f $row.Brand, $row.Key] = $row }
        foreach ($item in $updates) {
            $key = '{0}|{1}' -f $item.Brand, $item.Key
            $flags = Get-ComparisonFlags -Lines $newDetails[$key]
            if ($flags.Price) { $byId[$key].PriceCompared = 'Y' }
            if ($flags.Unit) { $byId[$key].UnitCompared = 'Y' }
            if ($newDetails[$key] -match '^중량 ') { $byId[$key].WeightShown = 'Y' }
            if ($flags.Weight) { $byId[$key].WeightCompared = 'Y' }
            if ($flags.PriceDifference) { $byId[$key].PriceDifferenceCompared = 'Y' }
            if ($flags.UnitDifference) { $byId[$key].UnitDifferenceCompared = 'Y' }
            if ($byId[$key].PriceCompared -eq 'Y' -and
                $byId[$key].UnitCompared -eq 'Y' -and
                $byId[$key].WeightCompared -eq 'Y' -and
                $byId[$key].NewPrice -and $byId[$key].RepPrice -and
                $byId[$key].NewWeight -and $byId[$key].RepWeight) {
                $byId.Remove($key)
            }
        }
        Write-CsvState -Path $pendingPath -Rows @($byId.Values | Sort-Object Brand, Key)
        Save-MenuRecords -Path (Join-Path $StateDirectory 'menu-records.csv') `
            -Items @($currentItems) -Rows $rows -Now $Now -ActiveIds @($byId.Keys)
        return [pscustomobject]@{
            Status = if ($SkipTelegram) { 'Simulated' } else { 'Sent' }
            Sent = $true
            Message = $message
        }
    } finally {
        if ($null -ne $lock) { $lock.Dispose() }
    }
}

Export-ModuleMember -Function Invoke-NewMenuAlert, Invoke-PriceComparisonAlert, Merge-MenuContentCsv, Get-MenuContentReport, Save-MenuContentReport
