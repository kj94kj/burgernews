[CmdletBinding()]
param(
    [ValidateSet('All', 'McDonalds', 'BurgerKing', 'Lotteria')]
    [string]$Collector = 'All',

    [ValidateRange(0, 60000)]
    [int]$McDonaldsDelayMs = 500,

    [string]$ArtifactsDirectory,

    [string]$LogDirectory,

    [string]$AlertStateDirectory,

    [ValidateRange(1, 365)]
    [int]$NewMenuRecentDays = 45,

    [switch]$NotifyExistingRecent,

    [switch]$DisableNewMenuAlert
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

$projectRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($ArtifactsDirectory)) {
    $ArtifactsDirectory = Join-Path $projectRoot 'artifacts'
}
if ([string]::IsNullOrWhiteSpace($LogDirectory)) {
    $LogDirectory = Join-Path $projectRoot 'logs'
}
if ([string]::IsNullOrWhiteSpace($AlertStateDirectory)) {
    $AlertStateDirectory = Join-Path $projectRoot 'state'
}
$runTime = Get-Date
$day = $runTime.ToString('yyyy-MM-dd')
$runId = $runTime.ToString('HHmmss-fff')
$runOutputDirectory = Join-Path $ArtifactsDirectory (Join-Path $day $runId)
$latestDirectory = Join-Path $ArtifactsDirectory 'latest'
$logPath = Join-Path $LogDirectory ("collect-{0}-{1}.log" -f $day, $runId)
$failures = [System.Collections.Generic.List[string]]::new()
$successfulMenuOutputs = @{}
$exitCode = 0
# Failed steps and warnings, reported to the owner's Telegram chat once the run is over.
$runIssues = [System.Collections.Generic.List[object]]::new()
Import-Module (Join-Path $PSScriptRoot 'NewMenuAlert.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'RunHealth.psm1') -Force

function Add-RunFailure {
    param(
        [Parameter(Mandatory = $true)][string]$Step,
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$Detail
    )

    $failures.Add($Message)
    $runIssues.Add((New-RunIssue -Kind Failure -Step $Step -Detail $Detail))
    Write-RunLog -Level ERROR -Message $Message
}

function Get-CollectorExitMessage {
    param([string]$Name, [int]$ExitCode, [AllowNull()][AllowEmptyCollection()][object[]]$ConsoleLines)

    $detail = Get-CollectorFailureDetail -ConsoleLines $ConsoleLines
    if ($detail) { return "$Name collector exited with code ${ExitCode}: $detail" }
    return "$Name collector exited with code $ExitCode."
}

function Add-MenuCountWarning {
    # A collector can succeed and still return far fewer menus, for example after a site change.
    param([string]$Brand, [string]$Path, [string]$PreviousPath)

    $check = Test-MenuCountDrop -StateDirectory $AlertStateDirectory -Brand $Brand -Path $Path `
        -PreviousPath $PreviousPath -Now $runTime
    if ($check.Dropped) {
        $runIssues.Add((New-RunIssue -Kind Warning -Step ($Brand + 'Count') -Detail $check.Message))
        Write-RunLog -Level WARN -Message ("{0} menu count dropped from {1} to {2}." -f $Brand, $check.Baseline, $check.Current)
    }
}

function Write-RunLog {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level = 'INFO'
    )

    $line = "{0} [{1}] {2}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
}

function Write-CollectorOutput {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Lines
    )

    foreach ($line in $Lines) {
        $text = $line.ToString()
        Write-Host $text
        Add-Content -LiteralPath $logPath -Value $text -Encoding UTF8
    }
}

function Test-CollectorOutput {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Output file was not created: $Path"
    }

    $file = Get-Item -LiteralPath $Path
    if ($file.Length -eq 0) {
        throw "Output file is empty: $Path"
    }

    $firstRows = @(Get-Content -LiteralPath $Path -Encoding UTF8 -TotalCount 2)
    if ($firstRows.Count -lt 2) {
        throw "Output file contains no menu rows: $Path"
    }
}

function Publish-LatestOutput {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Source,

        [Parameter(Mandatory = $true)]
        [string]$FileName
    )

    New-Item -ItemType Directory -Force -Path $latestDirectory | Out-Null
    Copy-Item -LiteralPath $Source -Destination (Join-Path $latestDirectory $FileName) -Force
}

try {
    New-Item -ItemType Directory -Force -Path $runOutputDirectory, $LogDirectory | Out-Null
    Set-Content -LiteralPath $logPath -Value 'BurgerNews menu collection log' -Encoding UTF8

    Write-RunLog "Collection started. Target: $Collector"
    Write-RunLog "Output directory: $runOutputDirectory"

    if ($Collector -eq 'All' -or $Collector -eq 'McDonalds') {
        try {
            $mcdonaldsRunner = Join-Path $projectRoot `
                'mcdonalds-menu-collector\build\install\mcdonalds-menu-collector\bin\mcdonalds-menu-collector.bat'

            if (-not (Test-Path -LiteralPath $mcdonaldsRunner -PathType Leaf)) {
                throw 'McDonalds executable is missing. Run .\gradlew.bat test installDist in mcdonalds-menu-collector first.'
            }

            $mcdonaldsOutput = Join-Path $runOutputDirectory 'mcdonalds-menu.csv'
            Write-RunLog 'Starting McDonalds collector.'
            $savedErrorActionPreference = $ErrorActionPreference
            try {
                # Windows PowerShell converts native stderr lines to error records.
                # The Java logger writes INFO lines to stderr, so use the process exit
                # code as the source of truth and collect stderr without terminating.
                $ErrorActionPreference = 'Continue'
                $mcdonaldsConsole = @(
                    & $mcdonaldsRunner `
                        "--output=$mcdonaldsOutput" `
                        "--delay-ms=$McDonaldsDelayMs" 2>&1
                )
                $mcdonaldsExitCode = $LASTEXITCODE
            }
            finally {
                $ErrorActionPreference = $savedErrorActionPreference
            }
            Write-CollectorOutput -Lines $mcdonaldsConsole

            if ($mcdonaldsExitCode -ne 0) {
                throw (Get-CollectorExitMessage -Name McDonalds -ExitCode $mcdonaldsExitCode -ConsoleLines $mcdonaldsConsole)
            }

            Test-CollectorOutput -Path $mcdonaldsOutput
            Add-MenuCountWarning -Brand McDonalds -Path $mcdonaldsOutput -PreviousPath (Join-Path $latestDirectory 'mcdonalds-menu.csv')
            Merge-MenuContentCsv -Path $mcdonaldsOutput -PreviousPath (Join-Path $latestDirectory 'mcdonalds-menu.csv') -Brand McDonalds -RecentDays $NewMenuRecentDays
            Publish-LatestOutput -Source $mcdonaldsOutput -FileName 'mcdonalds-menu.csv'
            $successfulMenuOutputs.McDonalds = $mcdonaldsOutput
            Write-RunLog "McDonalds collection completed: $mcdonaldsOutput"
        }
        catch {
            Add-RunFailure -Step McDonalds -Detail $_.Exception.Message `
                -Message "McDonalds collection failed: $($_.Exception.Message)"
        }
    }

    if ($Collector -eq 'All' -or $Collector -eq 'BurgerKing') {
        try {
            $burgerKingRunner = Join-Path $projectRoot `
                'burgerking-menu-collector\build\install\burgerking-menu-collector\bin\burgerking-menu-collector.bat'

            if (-not (Test-Path -LiteralPath $burgerKingRunner -PathType Leaf)) {
                throw 'BurgerKing executable is missing. Run .\gradlew.bat test installDist in burgerking-menu-collector first.'
            }

            $burgerKingOutput = Join-Path $runOutputDirectory 'burgerking-menu.csv'
            Write-RunLog 'Starting BurgerKing collector.'
            $savedErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $burgerKingConsole = @(& $burgerKingRunner --output $burgerKingOutput 2>&1)
                $burgerKingExitCode = $LASTEXITCODE
            }
            finally {
                $ErrorActionPreference = $savedErrorActionPreference
            }
            Write-CollectorOutput -Lines $burgerKingConsole

            if ($burgerKingExitCode -ne 0) {
                throw (Get-CollectorExitMessage -Name BurgerKing -ExitCode $burgerKingExitCode -ConsoleLines $burgerKingConsole)
            }

            Test-CollectorOutput -Path $burgerKingOutput
            Add-MenuCountWarning -Brand BurgerKing -Path $burgerKingOutput -PreviousPath (Join-Path $latestDirectory 'burgerking-menu.csv')
            Merge-MenuContentCsv -Path $burgerKingOutput -PreviousPath (Join-Path $latestDirectory 'burgerking-menu.csv') -Brand BurgerKing -RecentDays $NewMenuRecentDays
            Publish-LatestOutput -Source $burgerKingOutput -FileName 'burgerking-menu.csv'
            $burgerKingRawOutput = Join-Path $runOutputDirectory 'burgerking-menu-raw.csv'
            if (Test-Path -LiteralPath $burgerKingRawOutput -PathType Leaf) {
                Publish-LatestOutput -Source $burgerKingRawOutput -FileName 'burgerking-menu-raw.csv'
            }
            $successfulMenuOutputs.BurgerKing = $burgerKingOutput
            Write-RunLog "BurgerKing collection completed: $burgerKingOutput"
        }
        catch {
            Add-RunFailure -Step BurgerKing -Detail $_.Exception.Message `
                -Message "BurgerKing collection failed: $($_.Exception.Message)"
        }
    }

    if ($Collector -eq 'All' -or $Collector -eq 'Lotteria') {
        try {
            $lotteriaRunner = Join-Path $projectRoot `
                'lotteria-menu-collector\build\install\lotteria-menu-collector\bin\lotteria-menu-collector.bat'

            if (-not (Test-Path -LiteralPath $lotteriaRunner -PathType Leaf)) {
                throw 'Lotteria executable is missing. Run .\gradlew.bat test installDist in lotteria-menu-collector first.'
            }

            $lotteriaOutput = Join-Path $runOutputDirectory 'lotteria-menu.csv'
            Write-RunLog 'Starting Lotteria collector.'
            $savedErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $lotteriaConsole = @(& $lotteriaRunner --output $lotteriaOutput 2>&1)
                $lotteriaExitCode = $LASTEXITCODE
            }
            finally {
                $ErrorActionPreference = $savedErrorActionPreference
            }
            Write-CollectorOutput -Lines $lotteriaConsole

            if ($lotteriaExitCode -ne 0) {
                throw (Get-CollectorExitMessage -Name Lotteria -ExitCode $lotteriaExitCode -ConsoleLines $lotteriaConsole)
            }

            Test-CollectorOutput -Path $lotteriaOutput
            Add-MenuCountWarning -Brand Lotteria -Path $lotteriaOutput -PreviousPath (Join-Path $latestDirectory 'lotteria-menu.csv')
            Merge-MenuContentCsv -Path $lotteriaOutput -PreviousPath (Join-Path $latestDirectory 'lotteria-menu.csv') -Brand Lotteria
            Publish-LatestOutput -Source $lotteriaOutput -FileName 'lotteria-menu.csv'
            $successfulMenuOutputs.Lotteria = $lotteriaOutput
            Write-RunLog "Lotteria collection completed: $lotteriaOutput"
        }
        catch {
            Add-RunFailure -Step Lotteria -Detail $_.Exception.Message `
                -Message "Lotteria collection failed: $($_.Exception.Message)"
        }
    }

    if (-not $DisableNewMenuAlert) {
        # New subscribers are recorded before today's alert, even when a collector failed.
        try {
            Write-RunLog 'Checking Telegram subscriptions.'
            $subscriberOutput = @(& (Join-Path $PSScriptRoot 'telegram-subscribers.ps1') `
                -StateDirectory $AlertStateDirectory)
            Write-CollectorOutput -Lines $subscriberOutput
        }
        catch {
            Add-RunFailure -Step Subscription -Detail $_.Exception.Message `
                -Message "Telegram subscription check failed: $($_.Exception.Message)"
        }
    }

    if (-not $DisableNewMenuAlert -and $successfulMenuOutputs.Count -gt 0) {
        $endingSoonOutput =Join-Path $runOutputDirectory 'ending-soon-menus.csv'
        try {
            $alertScript = Join-Path $PSScriptRoot 'new-menu-alert.ps1'
            $alertArguments = @{
                StateDirectory = $AlertStateDirectory
                RecentDays = $NewMenuRecentDays
                NotifyExistingRecent = $NotifyExistingRecent
                EndingSoonDays = 5
                EndingSoonCsv = $endingSoonOutput
            }
            if ($successfulMenuOutputs.ContainsKey('McDonalds')) {
                $alertArguments.McDonaldsCsv = $successfulMenuOutputs.McDonalds
            }
            if ($successfulMenuOutputs.ContainsKey('BurgerKing')) {
                $alertArguments.BurgerKingCsv = $successfulMenuOutputs.BurgerKing
            }
            if ($successfulMenuOutputs.ContainsKey('Lotteria')) {
                $alertArguments.LotteriaCsv = $successfulMenuOutputs.Lotteria
            }

            Write-RunLog 'Checking for new and soon-ending menu items.'
            $alertOutput = @(& $alertScript @alertArguments)
            Write-CollectorOutput -Lines $alertOutput
            Publish-LatestOutput `
                -Source $alertArguments.EndingSoonCsv `
                -FileName 'ending-soon-menus.csv'
        }
        catch {
            Add-RunFailure -Step MenuAlert -Detail $_.Exception.Message `
                -Message "Menu alert failed: $($_.Exception.Message)"
            if (Test-Path -LiteralPath $endingSoonOutput -PathType Leaf) {
                try {
                    Publish-LatestOutput `
                        -Source $endingSoonOutput `
                        -FileName 'ending-soon-menus.csv'
                }
                catch {
                    Write-RunLog -Level WARN -Message `
                        "Could not publish the ending-soon CSV: $($_.Exception.Message)"
                }
            }
        }
    }

    if (-not $DisableNewMenuAlert -and $successfulMenuOutputs.Count -gt 0) {
        try {
            # Missing prices/weights are retried independently of notification queues for every brand.
            try {
                $comparisonArguments = @{
                    CollectOnly=$true; DoNotReadUserEnvironment=$true
                    StateDirectory=$AlertStateDirectory; RecentDays=$NewMenuRecentDays
                }
                foreach ($brand in $successfulMenuOutputs.Keys) {
                    $comparisonArguments[($brand + 'Csv')] = $successfulMenuOutputs[$brand]
                }
                Write-RunLog 'Collecting comparisons independently of pending alerts.'
                $comparisonResult = Invoke-PriceComparisonAlert @comparisonArguments
                Write-RunLog ("Comparison collection status: {0}" -f $comparisonResult.Status)
            }
            catch {
                Add-RunFailure -Step Comparison -Detail $_.Exception.Message `
                    -Message "Comparison collection failed: $($_.Exception.Message)"
            }
            $priceArguments = @{ StateDirectory = $AlertStateDirectory }
            if ($successfulMenuOutputs.ContainsKey('McDonalds')) {
                $priceArguments.McDonaldsCsv = $successfulMenuOutputs.McDonalds
            }
            if ($successfulMenuOutputs.ContainsKey('BurgerKing')) {
                $priceArguments.BurgerKingCsv = $successfulMenuOutputs.BurgerKing
            }
            if ($successfulMenuOutputs.ContainsKey('Lotteria')) {
                $priceArguments.LotteriaCsv = $successfulMenuOutputs.Lotteria
            }
            Write-RunLog 'Checking price comparisons separately.'
            $priceOutput = @(& (Join-Path $PSScriptRoot 'price-comparison-alert.ps1') @priceArguments)
            Write-CollectorOutput -Lines $priceOutput
        }
        catch {
            Add-RunFailure -Step PriceAlert -Detail $_.Exception.Message `
                -Message "Price comparison alert failed: $($_.Exception.Message)"
        }
    }

    if (-not $DisableNewMenuAlert -and $successfulMenuOutputs.Count -gt 0) {
        # Reports read their targets from menu-content.csv, so save today's new and representative
        # menus with the official description and image URL already merged into the collected CSVs.
        try {
            Write-RunLog 'Saving official descriptions and image URLs for new menus.'
            $contentRows = [System.Collections.Generic.List[object]]::new()
            foreach ($brand in @($successfulMenuOutputs.Keys)) {
                foreach ($row in @(Get-MenuContentReport -Path $successfulMenuOutputs[$brand] `
                        -Brand $brand -Now $runTime -RecentDays $NewMenuRecentDays)) {
                    $contentRows.Add($row)
                }
            }
            $null = Save-MenuContentReport -StateDirectory $AlertStateDirectory `
                -Rows @($contentRows) -Brands @($successfulMenuOutputs.Keys)
            Write-RunLog ("Menu content saved: new {0}; representative {1}" -f `
                @($contentRows | Where-Object Role -eq 'New').Count, `
                @($contentRows | Where-Object Role -eq 'Representative').Count)
            foreach ($row in @($contentRows | Where-Object ContentStatus -eq 'Missing')) {
                Write-RunLog -Level WARN -Message `
                    "Official description or image URL is missing: $($row.Brand)/$($row.Name)"
            }
        }
        catch {
            Add-RunFailure -Step Content -Detail $_.Exception.Message `
                -Message "Menu content save failed: $($_.Exception.Message)"
        }
    }

    if (-not $DisableNewMenuAlert -and $successfulMenuOutputs.Count -gt 0) {
        try {
            Write-RunLog 'Generating reports for collected menus with complete prices and weights.'
            $reportOutput = @(& (Join-Path $PSScriptRoot 'generate-new-menu-reports.ps1') `
                -SkipBuild -StateDirectory $AlertStateDirectory -Brand @($successfulMenuOutputs.Keys))
            Write-CollectorOutput -Lines $reportOutput
        }
        catch {
            Add-RunFailure -Step Report -Detail $_.Exception.Message `
                -Message "Menu report generation failed: $($_.Exception.Message)"
        }
    }

    if (-not $DisableNewMenuAlert) {
        # The page shows whatever reports are saved, so it is rebuilt even after a partial failure.
        try {
            Write-RunLog 'Building the static site from saved reports.'
            $siteArguments = @{ StateDirectory = $AlertStateDirectory }
            # The page shows when menus were last collected. A run where every collector failed
            # leaves the earlier time in place, so a stalled collection stays visible on the site.
            if ($successfulMenuOutputs.Count -gt 0) { $siteArguments.CollectedAt = $runTime }
            $siteOutput = @(& (Join-Path $PSScriptRoot 'build-site.ps1') @siteArguments)
            Write-CollectorOutput -Lines $siteOutput
        }
        catch {
            Add-RunFailure -Step Site -Detail $_.Exception.Message `
                -Message "Site build failed: $($_.Exception.Message)"
        }
    }

    if ($failures.Count -gt 0) {
        $exitCode = 1
        Write-RunLog -Level ERROR -Message "Failed collector count: $($failures.Count)"
        foreach ($failure in $failures) {
            Write-RunLog -Level ERROR -Message $failure
        }
    }
    else {
        Write-RunLog 'All menu collectors completed successfully.'
    }
}
catch {
    $exitCode = 1
    $message = "Automation script failed: $($_.Exception.Message)"
    Write-Error $message -ErrorAction Continue
    if (Test-Path -LiteralPath $logPath -PathType Leaf) {
        Add-Content -LiteralPath $logPath -Value $message -Encoding UTF8
    }
    $runIssues.Add((New-RunIssue -Kind Failure -Step Script -Detail $_.Exception.Message))
}

# Report failed steps and menu-count warnings to the owner's chat only, each step once a day.
# Manual runs with -DisableNewMenuAlert send nothing. A problem here never changes the exit code.
try {
    if ($runIssues.Count -gt 0) {
        if ($DisableNewMenuAlert) {
            Write-RunLog ("Run health alert skipped (alerts disabled): {0} issue(s)." -f $runIssues.Count)
        }
        else {
            Import-Module (Join-Path $PSScriptRoot 'TelegramSubscribers.psm1') -Force
            $healthSettings = Get-TelegramSettings -ProjectRoot $projectRoot
            $healthResult = Send-RunHealthAlert -StateDirectory $AlertStateDirectory -Issues @($runIssues) `
                -Now $runTime -BotToken $healthSettings.Token -ChatId $healthSettings.ChatId -ProjectRoot $projectRoot
            $healthLevel = if ($healthResult.Status -in @('SendFailed', 'NotConfigured')) { 'WARN' } else { 'INFO' }
            Write-RunLog -Level $healthLevel -Message ("Run health alert: {0}; sent {1}; already sent today {2}." -f `
                $healthResult.Status, $healthResult.SentCount, $healthResult.SkippedCount)
        }
    }
}
catch {
    Write-Host 'Run health alert could not be completed.'
}

exit $exitCode

