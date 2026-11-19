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
