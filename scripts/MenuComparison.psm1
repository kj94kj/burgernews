Set-StrictMode -Version Latest

# Shared representative names for lookup, storage, and user-facing comparisons.
$script:Representatives = @{
    McDonalds = '빅맥'
    BurgerKing = '와퍼'
    Lotteria = '리아 불고기'
}

function Get-RepresentativeMenuName {
    param([ValidateSet('McDonalds', 'BurgerKing', 'Lotteria')][string]$Brand)
    return $script:Representatives[$Brand]
}
$script:NutritionUrls = @{
    Lotteria = 'https://www.lotteeatz.com/upload/etc/ria/items.html'
}
$script:McDonaldsNutritionUrl = 'https://www.mcdonalds.co.kr/api/v1/kor/product/nutrition'
$script:BurgerKingNutritionUrl = 'https://www.burgerking.co.kr/burgerking/BKR0347.json'

function ConvertTo-ComparisonName {
    param([string]$Name)
    $clean = [Net.WebUtility]::HtmlDecode($Name)
    $clean = $clean -replace '[®™]', '' -replace '\s+', ''
    $clean = $clean -replace '\(빅불\)', ''
    $clean = $clean.Trim().ToLowerInvariant()
    if ($clean -eq '불고기버거') { return '리아불고기' }
    return $clean
}

function ConvertTo-PositiveNumber {
    param([AllowNull()][object]$Value, [string]$Unit = '')
    if ($null -eq $Value) { return $null }
    $s = ([string]$Value).Trim()
    if ($Unit -eq 'price') {
        if ($s -notmatch '^([\d,]+)\s*원?$') { return $null }
    } elseif ($Unit -eq 'weight') {
        if ($s -notmatch '^([\d,]+(?:\.\d+)?)\s*g?$') { return $null }
    } else {
        if ($s -notmatch '^([\d,]+(?:\.\d+)?)$') { return $null }
    }
    $number = [decimal]::Zero
    if (-not [decimal]::TryParse($Matches[1].Replace(',', ''), [ref]$number) -or $number -le 0) { return $null }
    return $number
}

function Get-Utf8ResponseText {
    param([Parameter(Mandatory = $true)][object]$Response)
    # Windows PowerShell 5.1 decodes a response without a charset header as ISO-8859-1,
    # which breaks Korean menu names. The nutrition page is UTF-8, so decode its bytes directly.
    $streamProperty = $Response.PSObject.Properties['RawContentStream']
    if ($null -ne $streamProperty -and $streamProperty.Value -is [IO.MemoryStream]) {
        $text = [Text.Encoding]::UTF8.GetString($streamProperty.Value.ToArray())
        if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
        return $text
    }
    return [string]$Response.Content
}

function Get-NutritionWeights {
    param([string]$Html, [ValidateSet('McDonalds', 'Lotteria')][string]$Brand)
    $weights = @{}
    foreach ($row in [regex]::Matches($Html, '(?is)<tr\b[^>]*>(.*?)</tr>')) {
        $cells = @([regex]::Matches($row.Groups[1].Value, '(?is)<t[dh]\b[^>]*>(.*?)</t[dh]>') | ForEach-Object {
            $plain = [regex]::Replace($_.Groups[1].Value, '(?is)<[^>]+>', ' ')
            [Net.WebUtility]::HtmlDecode($plain) -replace '\s+', ' '
        })
        if ($Brand -eq 'Lotteria') {
            # The first burger row includes the category cell; later rows use rowspan.
            $nameIndex = if ($cells.Count -gt 3 -and $cells[0].Trim() -eq '버거메뉴') { 1 } else { 0 }
            $weightIndex = $nameIndex + 2
        } else {
            $nameIndex = 0
            $weightIndex = 1
        }
        if ($cells.Count -le $weightIndex) { continue }
        $name = ConvertTo-ComparisonName $cells[$nameIndex]
        $weight = ConvertTo-PositiveNumber -Value $cells[$weightIndex].Trim() -Unit weight
        if ($name -and $null -ne $weight) { $weights[$name] = $weight }
    }
    return $weights
}

function Get-McDonaldsWeights {
    param([Parameter(Mandatory = $true)][string]$Json)
    $response = $Json | ConvertFrom-Json
    if ($null -eq $response -or -not $response.PSObject.Properties['resultCode'] -or
        $response.resultCode -ne 100 -or -not $response.PSObject.Properties['resultObject'] -or
        $null -eq $response.resultObject -or -not $response.resultObject.PSObject.Properties['list'] -or
        $response.resultObject.list -isnot [array]) {
        throw 'McDonalds nutrition response must contain resultCode=100 and resultObject.list.'
    }
    if ($response.resultObject.PSObject.Properties['totalCount'] -and
        $response.resultObject.totalCount -gt $response.resultObject.list.Count) {
        throw 'McDonalds nutrition response is incomplete: totalCount exceeds list length.'
    }
    $weights = @{}
    $ambiguous = @{}
    foreach ($row in $response.resultObject.list) {
        # Exact category matching is required: never use sets, Happy Meals, or morning items.
        if ($null -eq $row -or -not $row.PSObject.Properties['menuGroup'] -or
            $row.menuGroup -cne '버거' -or -not $row.PSObject.Properties['menuName'] -or
            -not $row.PSObject.Properties['nutritionFacts']) { continue }
        $name = ConvertTo-ComparisonName ([string]$row.menuName)
        if (-not $name -or $ambiguous.ContainsKey($name)) { continue }
        $matches = [regex]::Matches([string]$row.nutritionFacts,
            '(?:^|,)\s*중량\s*;\s*([\d]+(?:\.\d+)?)\s*g\s*(?=,|$)')
        if ($matches.Count -ne 1) { continue }
        $weight = ConvertTo-PositiveNumber -Value $matches[0].Groups[1].Value -Unit weight
        if ($null -eq $weight) { continue }
        if ($weights.ContainsKey($name) -and $weights[$name] -ne $weight) {
            $weights.Remove($name)
            $ambiguous[$name] = $true
            Write-Warning "Conflicting McDonalds burger weights: $name"
        } else {
            $weights[$name] = $weight
        }
    }
    return $weights
}

function Get-BurgerKingWeights {
    param([Parameter(Mandatory = $true)][string]$Json)
    $response = $Json | ConvertFrom-Json
    if ($null -eq $response -or $null -eq $response.body -or
        $null -eq $response.body.allNutrientList -or
        $response.body.allNutrientList -isnot [array]) {
        throw 'Burger King nutrition response has no allNutrientList array.'
    }
    $weights = @{}
    $ambiguous = @{}
    foreach ($row in $response.body.allNutrientList) {
        $name = ConvertTo-ComparisonName ([string]$row.menuNm)
        $weight = ConvertTo-PositiveNumber -Value $row.weight -Unit weight
        if (-not $name -or $null -eq $weight -or $ambiguous.ContainsKey($name)) { continue }
        if ($weights.ContainsKey($name) -and $weights[$name] -ne $weight) {
            $weights.Remove($name)
            $ambiguous[$name] = $true
        } else {
            $weights[$name] = $weight
        }
    }
    return $weights
}

function Get-ComparisonDetails {
    param(
        [object[]]$PendingItems,
        [object[]]$CurrentItems,
        [ValidateSet('All', 'Weight', 'Price')][string]$Kind = 'All',
        [hashtable]$NutritionHtmlByBrand = @{},
        [hashtable]$NutritionJsonByBrand = @{},
        [switch]$SkipExternalNutrition
    )
    $details = @{}
    foreach ($brand in @('McDonalds', 'BurgerKing', 'Lotteria')) {
        $brandPending = @($PendingItems | Where-Object Brand -eq $brand)
        if ($brandPending.Count -eq 0) { continue }
        $brandCurrent = @($CurrentItems | Where-Object Brand -eq $brand)
        $referenceName = Get-RepresentativeMenuName -Brand $brand
        $reference = @($brandCurrent | Where-Object {
            (ConvertTo-ComparisonName $_.Name) -eq (ConvertTo-ComparisonName $referenceName)
        } | Select-Object -First 1)

        $weights = @{}
        $needsWeightLookup = $false
        foreach ($pending in $brandPending) {
            $candidate = @($brandCurrent | Where-Object Key -eq $pending.Key | Select-Object -First 1)
            if ($candidate.Count -gt 0 -and $null -eq $candidate[0].Weight) {
                $needsWeightLookup = $true
            }
        }
        if ($reference.Count -gt 0 -and $null -eq $reference[0].Weight) {
            $needsWeightLookup = $true
        }
        if ($needsWeightLookup -and $brand -eq 'McDonalds') {
            if ($NutritionJsonByBrand.ContainsKey($brand)) {
                $weights = Get-McDonaldsWeights -Json $NutritionJsonByBrand[$brand]
            } elseif (-not $SkipExternalNutrition) {
                try {
                    $response = Invoke-WebRequest -Uri $script:McDonaldsNutritionUrl -UseBasicParsing `
                        -Headers @{ Accept='application/json'; Referer='https://www.mcdonalds.co.kr/kor/menu/information/nutrition' } `
                        -TimeoutSec 8 -ErrorAction Stop
                    $weights = Get-McDonaldsWeights -Json (Get-Utf8ResponseText $response)
                    if ($weights.Count -eq 0) { throw 'No valid burger weights in McDonalds nutrition response.' }
                } catch {
                    Write-Warning "Official nutrition data unavailable for $brand`: $($_.Exception.Message)"
                }
            }
        } elseif ($needsWeightLookup -and $brand -eq 'BurgerKing' -and $NutritionJsonByBrand.ContainsKey($brand)) {
            $weights = Get-BurgerKingWeights -Json $NutritionJsonByBrand[$brand]
        } elseif ($needsWeightLookup -and $brand -eq 'BurgerKing' -and -not $SkipExternalNutrition) {
            try {
                $message = @{
                    header = @{
                        result = $true; error_code = ''; error_text = ''; info_text = ''
                        message_version = ''; login_session_id = ''; trcode = 'BKR0347'
                    }
                    body = @{}
                } | ConvertTo-Json -Depth 6 -Compress
                $response = Invoke-RestMethod -Uri $script:BurgerKingNutritionUrl `
                    -Method Post -Body @{ message = $message } `
                    -ContentType 'application/x-www-form-urlencoded; charset=UTF-8' `
                    -Headers @{ Accept = 'application/json'; Referer = 'https://www.burgerking.co.kr/menu/main' } `
                    -TimeoutSec 8 -ErrorAction Stop
                $weights = Get-BurgerKingWeights -Json ($response | ConvertTo-Json -Depth 12 -Compress)
            } catch {
                Write-Warning "Official nutrition data unavailable for $brand`: $($_.Exception.Message)"
            }
        } elseif ($needsWeightLookup -and $NutritionHtmlByBrand.ContainsKey($brand)) {
            $weights = Get-NutritionWeights -Html $NutritionHtmlByBrand[$brand] -Brand $brand
        } elseif ($needsWeightLookup -and -not $SkipExternalNutrition -and $script:NutritionUrls.ContainsKey($brand)) {
            try {
                $response = Invoke-WebRequest -Uri $script:NutritionUrls[$brand] -UseBasicParsing -TimeoutSec 8 -ErrorAction Stop
                $weights = Get-NutritionWeights -Html (Get-Utf8ResponseText $response) -Brand $brand
            } catch {
                Write-Warning "Official nutrition data unavailable for $brand`: $($_.Exception.Message)"
            }
        }

        foreach ($pending in $brandPending) {
            $candidate = @($brandCurrent | Where-Object Key -eq $pending.Key | Select-Object -First 1)
            if ($candidate.Count -eq 0) { continue }
            $item = $candidate[0]
            $rep = if ($reference.Count -gt 0) { $reference[0] } else { $null }
            $itemKey = ConvertTo-ComparisonName $item.Name
            $repKey = if ($null -ne $rep) { ConvertTo-ComparisonName $rep.Name } else { '' }
            $itemWeight = if ($weights.ContainsKey($itemKey)) { $weights[$itemKey] } else { $item.Weight }
            $repWeight = if ($weights.ContainsKey($repKey)) { $weights[$repKey] } elseif ($null -ne $rep) { $rep.Weight } else { $null }
            if ($null -ne $itemWeight) { $item.Weight = $itemWeight }
            if ($null -ne $rep -and $null -ne $repWeight) { $rep.Weight = $repWeight }
            # Both prices must refer to the same sales channel, including Lotteria overrides.
            $itemPrice = if ($item.PriceChannel) { $item.Price } else { $null }
            $repPrice = if ($null -ne $itemPrice -and $null -ne $rep -and
                $item.PriceChannel -ne 'unknown' -and
                $item.PriceChannel -eq $rep.PriceChannel) { $rep.Price } else { $null }
            $lines = [Collections.Generic.List[string]]::new()
            if ($Kind -ne 'Weight' -and $null -ne $itemPrice) {
                $line = '가격 {0:N0}원' -f $itemPrice
                if ($null -ne $repPrice) {
                    $difference = $itemPrice - $repPrice
                    $percent = [math]::Round(100 * $difference / $repPrice, 1, [MidpointRounding]::AwayFromZero)
                    $line += ' ({3} {0:N0}원 대비 {1:+#,0;-#,0;0}원, {2:+0.0;-0.0;0.0}%)' -f $repPrice, $difference, $percent, $referenceName
                }
                $lines.Add($line)
            }
            if ($Kind -ne 'Price' -and $null -ne $itemWeight) {
                $line = '중량 {0:0.##}g' -f $itemWeight
                if ($null -ne $repWeight) {
                    $difference = $itemWeight - $repWeight
                    $percent = [math]::Round(100 * $difference / $repWeight, 1, [MidpointRounding]::AwayFromZero)
                    $line += ' ({3} {0:0.##}g 대비 {1:+0.##;-0.##;0}g, {2:+0.0;-0.0;0.0}%)' -f $repWeight, $difference, $percent, $referenceName
                }
                $lines.Add($line)
            }
            if ($Kind -ne 'Weight' -and $null -ne $itemPrice -and $null -ne $itemWeight) {
                $unitPrice = 100 * $itemPrice / $itemWeight
                $line = '100g당 {0:N0}원' -f ([math]::Round($unitPrice, 0, [MidpointRounding]::AwayFromZero))
                if ($null -ne $repPrice -and $null -ne $repWeight) {
                    $repUnitPrice = 100 * $repPrice / $repWeight
                    $percent = [math]::Round(100 * ($unitPrice - $repUnitPrice) / $repUnitPrice, 1, [MidpointRounding]::AwayFromZero)
                    $line += ' ({2} {0:N0}원 대비 {1:+0.0;-0.0;0.0}%)' -f `
                        ([math]::Round($repUnitPrice, 0, [MidpointRounding]::AwayFromZero)), $percent, $referenceName
                }
                $lines.Add($line)
            }
            if ($lines.Count -gt 0) { $details['{0}|{1}' -f $brand, $pending.Key] = @($lines) }
        }
    }
    return $details
}

Export-ModuleMember -Function Get-ComparisonDetails, Get-NutritionWeights, Get-McDonaldsWeights, Get-BurgerKingWeights, ConvertTo-PositiveNumber, Get-RepresentativeMenuName
