Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptsDirectory = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Import-Module (Join-Path $scriptsDirectory 'NewMenuAlert.psm1') -Force

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ($Expected -ne $Actual) {
        throw "$Message Expected=[$Expected] Actual=[$Actual]"
    }
}

function Assert-Contains {
    param([string]$Text, [string]$Expected, [string]$Message)
    if (-not $Text.Contains($Expected)) {
        throw "$Message Missing=[$Expected]"
    }
}

function Assert-NotContains {
    param([string]$Text, [string]$Unexpected, [string]$Message)
    if ($Text.Contains($Unexpected)) {
        throw "$Message Unexpected=[$Unexpected]"
    }
}

function Write-BurgerKingCsv {
    param([string]$Path, [object[]]$Rows)
    $Rows | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding UTF8
}

function New-MenuRow {
    param([string]$Code, [string]$Name, [string]$ImageDate)
    return [pscustomobject]@{
        menuCd = $Code
        menuNm = $Name
        menuImgPath = "https://example.test/$Code.png"
        imageDate = $ImageDate
        classification = 'test'
        newTag = 'N'
    }
}

function Write-McDonaldsCsv {
    param([string]$Path, [object[]]$Rows)
    $Rows | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding UTF8
}

function New-McDonaldsMenuRow {
    param([string]$Name, [string]$Start, [string]$End)
    $row = [ordered]@{}
    $row[[Text.Encoding]::UTF8.GetString(
            [Convert]::FromBase64String('66mU64m0IOydtOumhA=='))] = $Name
    $row.openTimeStart = $Start
    $row.openTimeEnd = $End
    return [pscustomobject]$row
}

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('burger-news-alert-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null

try {
    $csv = Join-Path $testRoot 'burgerking.csv'
    $state = Join-Path $testRoot 'state'
    $now = [datetime]'2026-11-19T08:00:00'

    Write-BurgerKingCsv -Path $csv -Rows @(
        (New-MenuRow '1' 'Baseline Burger' '2026-11-01'),
        (New-MenuRow '2' 'Baseline Burger' '2026-11-01')
    )
    $result = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $state -Now $now -SkipTelegram
    Assert-Equal 'NoNewMenus' $result.Status 'First run must establish a quiet baseline.'
    Assert-Equal 0 $result.NewCandidateCount 'Duplicate baseline names must be collapsed.'
    Assert-Equal 0 $result.EndingSoonCount 'Burger King image dates must not be treated as end dates.'

    Write-BurgerKingCsv -Path $csv -Rows @(
        (New-MenuRow '1' 'Baseline Burger' '2026-11-01'),
        (New-MenuRow '3' 'Recent Burger' '2026-11-19'),
        (New-MenuRow '4' 'Recent Burger' '2026-11-19'),
        (New-MenuRow '5' 'Old Returning Burger' '2026-01-01')
    )
    $result = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $state -Now $now -SkipTelegram
    Assert-Equal 'Simulated' $result.Status 'A recent unseen name must be sent.'
    Assert-Equal 1 $result.NewCandidateCount 'Duplicate variants must yield one candidate.'
    Assert-Contains $result.Message 'Recent Burger' 'Recent item must appear in the digest.'
    Assert-NotContains $result.Message 'Old Returning Burger' 'Old release dates must be excluded.'

    Write-BurgerKingCsv -Path $csv -Rows @(
        (New-MenuRow '1' 'Baseline Burger' '2026-11-01'),
        (New-MenuRow '3' 'Recent Burger' '2026-11-19'),
        (New-MenuRow '6' 'Late Burger' '2026-11-19')
    )
    $result = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $state -Now $now -SkipTelegram
    Assert-Equal 'DeferredUntilNextDay' $result.Status 'A second same-day digest must be deferred.'
    Assert-Equal 1 $result.PendingCount 'Deferred discoveries must remain pending.'

    $result = Invoke-NewMenuAlert `
        -BurgerKingCsv $csv `
        -StateDirectory $state `
        -Now $now.AddDays(1) `
        -SkipTelegram
    Assert-Equal 'Simulated' $result.Status 'Pending discoveries must be sent the next day.'
    Assert-Contains $result.Message 'Late Burger' 'The next-day digest must include deferred items.'

    Write-BurgerKingCsv -Path $csv -Rows @(
        (New-MenuRow '7' 'Old Returning Burger' '2026-11-20')
    )
    $result = Invoke-NewMenuAlert `
        -BurgerKingCsv $csv `
        -StateDirectory $state `
        -Now $now.AddDays(2) `
        -SkipTelegram
    Assert-Equal 'NoNewMenus' $result.Status 'A previously known old item must not alert when it returns.'

    $retryState = Join-Path $testRoot 'retry-state'
    Write-BurgerKingCsv -Path $csv -Rows @((New-MenuRow '10' 'Retry Baseline' '2026-11-01'))
    $null = Invoke-NewMenuAlert -BurgerKingCsv $csv -StateDirectory $retryState -Now $now -SkipTelegram
    Write-BurgerKingCsv -Path $csv -Rows @(
        (New-MenuRow '10' 'Retry Baseline' '2026-11-01'),
        (New-MenuRow '11' 'Retry Burger' '2026-11-19')
    )
    $failedAsExpected = $false
    try {
        $null = Invoke-NewMenuAlert `
            -BurgerKingCsv $csv `
            -StateDirectory $retryState `
            -Now $now `
            -TelegramBotToken '' `
            -TelegramChatId '' `
            -DoNotReadUserEnvironment
    }
    catch {
        $failedAsExpected = $true
    }
    Assert-Equal $true $failedAsExpected 'Missing credentials must fail visibly.'

    $result = Invoke-NewMenuAlert `
        -BurgerKingCsv $csv `
        -StateDirectory $retryState `
        -Now $now `
        -SkipTelegram
    Assert-Equal 'Simulated' $result.Status 'A failed notification must be retryable.'
    Assert-Contains $result.Message 'Retry Burger' 'The retry must retain pending menus.'

    $endingCsv = Join-Path $testRoot 'mcdonalds.csv'
    $endingState = Join-Path $testRoot 'ending-state'
    $endingOutput = Join-Path $testRoot 'ending-soon.csv'
    Write-McDonaldsCsv -Path $endingCsv -Rows @(
        (New-McDonaldsMenuRow `
            'D-1 Burger' `
            '2026.November.1st 00:00' `
            '2026.November.21st 23:59'),
        (New-McDonaldsMenuRow `
            'D-5 Burger' `
            '2026.November.1st 00:00' `
            '2026.November.25th 23:59'),
        (New-McDonaldsMenuRow `
            'D-6 Burger' `
            '2026.November.1st 00:00' `
            '2026.November.26th 23:59'),
        (New-McDonaldsMenuRow `
            'Permanent Burger' `
            '2026.November.1st 00:00' `
            '2099.August.31st 23:59')
    )
    $endingNow = [datetime]'2026-11-20T08:00:00'
    $result = Invoke-NewMenuAlert `
        -McDonaldsCsv $endingCsv `
        -StateDirectory $endingState `
        -EndingSoonCsv $endingOutput `
        -Now $endingNow `
        -SkipTelegram
    Assert-Equal 'Simulated' $result.Status 'A D-1 ending menu must trigger an alert.'
    Assert-Equal 2 $result.EndingSoonCount 'Only menus ending in zero to five days must be listed.'
    Assert-Equal 1 $result.EndingAlertCount 'Only D-1 menus must trigger Telegram alerts.'
    Assert-Contains $result.Message 'D-1 Burger' 'The D-1 menu must appear in the ending alert.'
    Assert-NotContains $result.Message 'D-5 Burger' 'D-5 menus belong in the CSV, not the D-1 alert.'
    $endingRows = @(Import-Csv -LiteralPath $endingOutput -Encoding UTF8)
    Assert-Equal 2 $endingRows.Count 'The ending-soon CSV must contain the five-day window.'

    $endingRetryState = Join-Path $testRoot 'ending-retry-state'
    $endingFailedAsExpected = $false
    try {
        $null = Invoke-NewMenuAlert `
            -McDonaldsCsv $endingCsv `
            -StateDirectory $endingRetryState `
            -Now $endingNow `
            -TelegramBotToken '' `
            -TelegramChatId '' `
            -DoNotReadUserEnvironment
    }
    catch {
        $endingFailedAsExpected = $true
    }
    Assert-Equal $true $endingFailedAsExpected 'A failed D-1 alert must fail visibly.'
    $retryEndingResult = Invoke-NewMenuAlert `
        -McDonaldsCsv $endingCsv `
        -StateDirectory $endingRetryState `
        -Now $endingNow `
        -SkipTelegram
    Assert-Equal 1 $retryEndingResult.EndingAlertCount 'A failed D-1 alert must remain retryable.'

    $result = Invoke-NewMenuAlert `
        -McDonaldsCsv $endingCsv `
        -StateDirectory $endingState `
        -EndingSoonCsv $endingOutput `
        -Now $endingNow `
        -SkipTelegram
    Assert-Equal 0 $result.EndingAlertCount 'The same menu and end date must alert only once.'

    $result = Invoke-NewMenuAlert `
        -McDonaldsCsv $endingCsv `
        -StateDirectory $endingState `
        -EndingSoonCsv $endingOutput `
        -Now ([datetime]'2026-11-24T08:00:00') `
        -SkipTelegram
    Assert-Equal 1 $result.EndingAlertCount 'A D-5 menu must alert when it reaches D-1.'
    Assert-Contains $result.Message 'D-5 Burger' 'The later D-1 alert must include the menu.'

    Write-Output 'All new-menu alert tests passed.'
}
finally {
    $resolvedRoot = [IO.Path]::GetFullPath($testRoot)
    $resolvedTemp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if ($resolvedRoot.StartsWith($resolvedTemp, [StringComparison]::OrdinalIgnoreCase) -and
        [IO.Path]::GetFileName($resolvedRoot).StartsWith('burger-news-alert-tests-')) {
        [IO.Directory]::Delete($resolvedRoot, $true)
    }
}
