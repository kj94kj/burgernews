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
Import-Module (Join-Path $PSScriptRoot 'NewMenuAlert.psm1') -Force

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
                throw "McDonalds collector exited with code $mcdonaldsExitCode."
            }

            Test-CollectorOutput -Path $mcdonaldsOutput
            Merge-MenuContentCsv -Path $mcdonaldsOutput -PreviousPath (Join-Path $latestDirectory 'mcdonalds-menu.csv') -Brand McDonalds -RecentDays $NewMenuRecentDays
            Publish-LatestOutput -Source $mcdonaldsOutput -FileName 'mcdonalds-menu.csv'
            $successfulMenuOutputs.McDonalds = $mcdonaldsOutput
            Write-RunLog "McDonalds collection completed: $mcdonaldsOutput"
        }
        catch {
            $message = "McDonalds collection failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
                throw "BurgerKing collector exited with code $burgerKingExitCode."
            }

            Test-CollectorOutput -Path $burgerKingOutput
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
            $message = "BurgerKing collection failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
                throw "Lotteria collector exited with code $lotteriaExitCode."
            }

            Test-CollectorOutput -Path $lotteriaOutput
            Merge-MenuContentCsv -Path $lotteriaOutput -PreviousPath (Join-Path $latestDirectory 'lotteria-menu.csv') -Brand Lotteria
            Publish-LatestOutput -Source $lotteriaOutput -FileName 'lotteria-menu.csv'
            $successfulMenuOutputs.Lotteria = $lotteriaOutput
            Write-RunLog "Lotteria collection completed: $lotteriaOutput"
        }
        catch {
            $message = "Lotteria collection failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
            $message = "Telegram subscription check failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
            $message = "Menu alert failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
                $message = "Comparison collection failed: $($_.Exception.Message)"
                $failures.Add($message)
                Write-RunLog -Level ERROR -Message $message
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
            $message = "Price comparison alert failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
            $message = "Menu content save failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
            $message = "Menu report generation failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
        }
    }

    if (-not $DisableNewMenuAlert) {
        # The page shows whatever reports are saved, so it is rebuilt even after a partial failure.
        try {
            Write-RunLog 'Building the static site from saved reports.'
            $siteOutput = @(& (Join-Path $PSScriptRoot 'build-site.ps1') -StateDirectory $AlertStateDirectory)
            Write-CollectorOutput -Lines $siteOutput
        }
        catch {
            $message = "Site build failed: $($_.Exception.Message)"
            $failures.Add($message)
            Write-RunLog -Level ERROR -Message $message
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
}

exit $exitCode

