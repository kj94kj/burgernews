Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'NewMenuAlert.psm1') -Force
$module = Get-Module NewMenuAlert
function Assert-Equal($expected, $actual) {
    if ($expected -cne $actual) { throw "Expected [$expected], got [$actual]" }
}
function New-DetailHtml([string]$name, [string]$description) {
    # Product header structure observed on the official new-menu and representative pages.
    return @"
<div class="prod-detail-header"><div class="prod-tit">$name
<span class="chk-bookmark size-md"><input type="checkbox"></span></div>
<p class="btext">$description</p>
<div class="prod-tit-wrap"><div class="prod-sub-tit">가격</div><span>7,900원</span></div></div>
<p class="btext">Do not collect this notice.</p>
"@
}
$root = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-lt-content-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
try {
    $path = Join-Path $root 'current.csv'
    $previous = Join-Path $root 'previous.csv'
    $description = '든든한 더블패티 구성에 은은한 스모키향의 훈연 특제소스로 풍부한 맛을 더한 무진장 더블 비프 버거'
    $repDescription = '두툼한 쇠고기패티와 한국적인 맛의 소스가 잘 조화된 롯데리아 대표 버거'
    $htmlById = @{
        REP_001063 = New-DetailHtml '무신사 무진장 스모키 더블비프' $description
        REP_000075 = New-DetailHtml '리아 불고기' $repDescription
        REP_999999 = New-DetailHtml '처음 보는 신메뉴' '원문 &amp; 치즈<br>둘째 줄'
    }
    $calls = [Collections.Generic.List[string]]::new()
    $fetcher = {
        param($url)
        if ($url -notmatch '^https://www\.lotteeatz\.com/products/introductions/(REP_\d+)\?rccode=brnd_main&brandCode=RIA$') {
            throw "Unexpected detail URL: $url"
        }
        $id = $Matches[1]
        $calls.Add($id)
        return $htmlById[$id]
    }.GetNewClosure()
    @(
        [pscustomobject]@{menuCd='REP_001063';menuNm='무신사 무진장 스모키 더블비프';newTag='Y';menuImgPath='https://img.lotteeatz.com/new.png'},
        [pscustomobject]@{menuCd='REP_000075';menuNm='리아 불고기';newTag='N';menuImgPath='https://img.lotteeatz.com/rep.png'},
        [pscustomobject]@{menuCd='REP_999999';menuNm='처음 보는 신메뉴';newTag='Y';menuImgPath='https://img.lotteeatz.com/future.png'},
        [pscustomobject]@{menuCd='REP_123456';menuNm='기존 다른 버거';newTag='N';menuImgPath='https://img.lotteeatz.com/old.png'}
    ) | Export-Csv $path -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $path -PreviousPath $previous -Brand Lotteria -LotteriaDetailFetcher $fetcher
    $saved = @(Import-Csv $path -Encoding UTF8)
    Assert-Equal 3 $calls.Count
    Assert-Equal $description $saved[0].description
    Assert-Equal $repDescription $saved[1].description
    Assert-Equal "원문 & 치즈`n둘째 줄" $saved[2].description
    Assert-Equal '' $saved[3].description
    Assert-Equal 'https://img.lotteeatz.com/new.png' $saved[0].imageUrl
    Assert-Equal 4 $saved.Count

    Copy-Item $path $previous
    foreach ($row in $saved) { $row.description = '' }
    $saved | Export-Csv $path -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $path -PreviousPath $previous -Brand Lotteria -LotteriaDetailFetcher $fetcher
    Assert-Equal 3 $calls.Count
    Assert-Equal $description @(Import-Csv $path -Encoding UTF8)[0].description

    # A changed menu image requests its detail once; failures preserve cached text.
    $saved = @(Import-Csv $path -Encoding UTF8)
    $saved[0].imageUrl += '?changed=1'
    $saved | Export-Csv $path -NoTypeInformation -Encoding UTF8
    Merge-MenuContentCsv -Path $path -PreviousPath $previous -Brand Lotteria -LotteriaDetailFetcher { throw 'Simulated network failure' } -WarningVariable warnings -WarningAction SilentlyContinue
    Assert-Equal 1 $warnings.Count
    Assert-Equal $description @(Import-Csv $path -Encoding UTF8)[0].description

    # Error pages, allergen paragraphs, and wrong products must not become descriptions.
    foreach ($html in @(
        '<p class="btext">Unrelated notice</p>',
        (New-DetailHtml '다른 버거' 'Wrong product'),
        (New-DetailHtml '리아 불고기' ''),
        '<div class="prod-detail-header"><div class="prod-tit">리아 불고기</div><div class="prod-tit-wrap">가격</div></div><p class="btext">Allergen notice</p>'
    )) {
        $rejected = $false
        try {
            & $module { param($h) Get-LotteriaMenuContent -MenuCode 'REP_000075' -MenuName '리아 불고기' -Fetcher { param($url) $h }.GetNewClosure() } $html
        } catch { $rejected = $true }
        Assert-Equal $true $rejected
    }
    Write-Output 'All Lotteria content tests passed (no network requests).'
} finally {
    Get-ChildItem -LiteralPath $root -File | Remove-Item -Force
    Remove-Item -LiteralPath $root
}
