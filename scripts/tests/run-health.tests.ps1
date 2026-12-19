Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-Equal($Actual, $Expected, [string]$What) {
    if ($Actual -ne $Expected) { throw "$What`: expected [$Expected] but got [$Actual]" }
}
function Assert-Contains([string]$Text, [string]$Expected) {
    if (-not $Text.Contains($Expected)) { throw "Expected [$Text] to contain [$Expected]" }
}

Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'RunHealth.psm1') -Force

$root = Join-Path ([IO.Path]::GetTempPath()) ('burgernews-health-' + [guid]::NewGuid().ToString('N'))
$state = Join-Path $root 'state'
New-Item -ItemType Directory -Force -Path $state | Out-Null

function New-MenuCsv([string]$Name, [int]$Rows) {
    $path = Join-Path $root $Name
    $lines = @('"menuNm","price"')
    for ($i = 1; $i -le $Rows; $i++) { $lines += ('"메뉴{0}","{1}"' -f $i, (1000 * $i)) }
    Set-Content -LiteralPath $path -Value $lines -Encoding UTF8
    return $path
}

try {
    # Sample values only; they do not describe real menus or real failures.
    $day1 = [datetime]'2026-12-20T07:00:00'

    # --- Menu count drop ---
    $previous = New-MenuCsv 'previous.csv' 30
    Assert-Equal (Get-MenuRowCount -Path $previous) 30 'Row count'
    if ($null -ne (Get-MenuRowCount -Path (Join-Path $root 'missing.csv'))) { throw 'A missing file must have no count.' }

    # First run has no saved baseline, so the previous CSV is the baseline. 16 of 30 is not a drop.
    $check = Test-MenuCountDrop -StateDirectory $state -Brand Lotteria -Path (New-MenuCsv 'a.csv' 16) -PreviousPath $previous -Now $day1
    Assert-Equal $check.Dropped $false 'Just above half'
    # Exactly half of the saved 16 is a drop.
    $check = Test-MenuCountDrop -StateDirectory $state -Brand Lotteria -Path (New-MenuCsv 'b.csv' 8) -PreviousPath $previous -Now $day1
    Assert-Equal $check.Dropped $true 'Half'
    Assert-Contains $check.Message '롯데리아 메뉴 수가 16개에서 8개로 줄었습니다'
    # The baseline is kept while the drop lasts, so the next day still warns.
    $check = Test-MenuCountDrop -StateDirectory $state -Brand Lotteria -Path (New-MenuCsv 'c.csv' 8) -Now $day1.AddDays(1)
    Assert-Equal $check.Dropped $true 'Next day'
    Assert-Equal $check.Baseline 16 'Kept baseline'
    # Recovery clears it and becomes the new baseline.
    $check = Test-MenuCountDrop -StateDirectory $state -Brand Lotteria -Path (New-MenuCsv 'd.csv' 15) -Now $day1.AddDays(2)
    Assert-Equal $check.Dropped $false 'Recovered'
    Assert-Equal (Read-RunHealthState -StateDirectory $state).Counts.Lotteria.Count 15 'Baseline after recovery'
    # A drop that lasts a week is taken as the new normal.
    $small = New-MenuCsv 'e.csv' 5
    $check = Test-MenuCountDrop -StateDirectory $state -Brand Lotteria -Path $small -Now $day1.AddDays(3)
    Assert-Equal $check.Dropped $true 'Second drop'
    $check = Test-MenuCountDrop -StateDirectory $state -Brand Lotteria -Path $small -Now $day1.AddDays(9)
    Assert-Equal $check.Dropped $true 'Sixth day of drop'
    $check = Test-MenuCountDrop -StateDirectory $state -Brand Lotteria -Path $small -Now $day1.AddDays(10)
    Assert-Equal $check.Dropped $false 'Accepted after a week'
    Assert-Equal (Read-RunHealthState -StateDirectory $state).Counts.Lotteria.Count 5 'Accepted baseline'
    # No baseline at all: nothing to compare with, and the count is saved for next time.
    $check = Test-MenuCountDrop -StateDirectory $state -Brand McDonalds -Path $small -PreviousPath (Join-Path $root 'missing.csv') -Now $day1
    Assert-Equal $check.Dropped $false 'No baseline'
    Assert-Equal (Read-RunHealthState -StateDirectory $state).Counts.McDonalds.Count 5 'First baseline'

    # --- Collector failure reason ---
    $console = @('12월 14, 2026 4:40:01 오전 sample.Main run', 'SEVERE: 메뉴 수집 실패: HTTP 403', '	at sample.Main.run(Main.java:1)')
    Assert-Equal (Get-CollectorFailureDetail -ConsoleLines $console) '메뉴 수집 실패: HTTP 403' 'Severe line'
    $console = @('Exception in thread "main" java.io.UncheckedIOException: sample failure', '	at sample.Main.main(Main.java:15)', 'Caused by: java.io.IOException: inner')
    Assert-Equal (Get-CollectorFailureDetail -ConsoleLines $console) 'java.io.UncheckedIOException: sample failure' 'Exception line'
    Assert-Equal (Get-CollectorFailureDetail -ConsoleLines @()) '' 'No output'

    # --- Alert ---
    $sentMessages = [System.Collections.Generic.List[string]]::new()
    $sender = { param($Message) $sentMessages.Add($Message) }.GetNewClosure()
    $token = '1234567890:sample-token-value'
    $issues = @(
        (New-RunIssue -Kind Failure -Step Lotteria -Detail 'Lotteria collector exited with code 1: 메뉴 수집 실패: HTTP 403'),
        (New-RunIssue -Kind Failure -Step Site -Detail "Supabase upload failed with HTTP status 401 at C:\sample\root\docs https://api.telegram.org/bot$token/x"),
        (New-RunIssue -Kind Warning -Step BurgerKingCount -Detail '버거킹 메뉴 수가 38개에서 12개로 줄었습니다.'))
    $common = @{ StateDirectory = $state; BotToken = $token; ChatId = '1'; ProjectRoot = 'C:\sample\root'; Sender = $sender }

    $result = Send-RunHealthAlert @common -Issues $issues -Now $day1
    Assert-Equal $result.Status 'Sent' 'First alert'
    Assert-Equal $result.SentCount 3 'First alert count'
    Assert-Equal $sentMessages.Count 1 'One message for all issues'
    Assert-Contains $sentMessages[0] '(12/20 07:00)'
    Assert-Contains $sentMessages[0] '- 롯데리아 수집 실패: 메뉴 수집 실패: HTTP 403'
    Assert-Contains $sentMessages[0] '- 웹 업로드 실패: Supabase upload failed with HTTP status 401 at .\docs'
    Assert-Contains $sentMessages[0] '- 경고: 버거킹 메뉴 수가 38개에서 12개로 줄었습니다.'
    if ($sentMessages[0].Contains('sample-token-value')) { throw 'The bot token was sent.' }

    # The same step is not reported again that day; a newly failing step still is.
    $result = Send-RunHealthAlert @common -Issues $issues -Now $day1.AddHours(1)
    Assert-Equal $result.Status 'AlreadySentToday' 'Repeat'
    Assert-Equal $sentMessages.Count 1 'No repeat message'
    $more = $issues + @(New-RunIssue -Kind Failure -Step Report -Detail 'sample')
    $result = Send-RunHealthAlert @common -Issues $more -Now $day1.AddHours(2)
    Assert-Equal $result.SentCount 1 'Only the new step'
    Assert-Equal $result.SkippedCount 3 'Earlier steps skipped'
    Assert-Contains $sentMessages[1] '- 보고서 생성 실패: sample'
    if ($sentMessages[1].Contains('롯데리아')) { throw 'An already reported step was sent again.' }

    # The next day it is reported again.
    $result = Send-RunHealthAlert @common -Issues $issues -Now $day1.AddDays(1)
    Assert-Equal $result.SentCount 3 'Next day'

    # A failed send is not recorded, so the next run tries again. It never throws.
    $failing = $common.Clone()
    $failing.Sender = { throw "refused https://api.telegram.org/bot$token/sendMessage" }.GetNewClosure()
    $result = Send-RunHealthAlert @failing -Issues $issues -Now $day1.AddDays(2)
    Assert-Equal $result.Status 'SendFailed' 'Failed send'
    $result = Send-RunHealthAlert @common -Issues $issues -Now $day1.AddDays(2)
    Assert-Equal $result.SentCount 3 'Retry after failed send'

    # Nothing to report, and missing Telegram settings.
    Assert-Equal (Send-RunHealthAlert @common -Issues @() -Now $day1).Status 'NoIssues' 'No issues'
    $result = Send-RunHealthAlert -StateDirectory $state -Issues $issues -Now $day1.AddDays(3) -BotToken '' -ChatId ''
    Assert-Equal $result.Status 'NotConfigured' 'No settings'

    # Menu counts saved earlier survive the alert bookkeeping.
    Assert-Equal (Read-RunHealthState -StateDirectory $state).Counts.Lotteria.Count 5 'Counts kept'
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}

Write-Output 'All run health tests passed.'
