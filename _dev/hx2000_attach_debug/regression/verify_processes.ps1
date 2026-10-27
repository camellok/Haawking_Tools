[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot)
$ErrorActionPreference = 'Stop'
$OutputRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
[IO.Directory]::CreateDirectory($OutputRoot) | Out-Null
$fixtureFolder = Join-Path $OutputRoot 'path with spaces'
[IO.Directory]::CreateDirectory($fixtureFolder) | Out-Null
$fake = Join-Path $fixtureFolder 'fake backend.ps1'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'fake_backend.ps1') -Destination $fake -Force
$shell = Join-Path $PSHOME 'powershell.exe'
if (-not (Test-Path -LiteralPath $shell)) { $shell = Join-Path $PSHOME 'pwsh.exe' }
$results = @()
foreach ($mode in @('progress', 'stall', 'flood', 'crash')) {
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo.FileName = $shell
    $process.StartInfo.Arguments = '-NoLogo -NoProfile -NonInteractive -File "' + $fake + '" -Mode ' + $mode
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    $stdout = New-Object IO.StreamWriter((Join-Path $OutputRoot ($mode + '_stdout.txt')))
    $stderr = New-Object IO.StreamWriter((Join-Path $OutputRoot ($mode + '_stderr.txt')))
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $lastProgress = 0L
    $lastSequence = 0
    $ticks = 0
    $lastTick = 0L
    $outCount = 0
    $errCount = 0
    $timedOut = $false
    $limitMs = 1500
    try {
        $null = $process.Start()
        $outTask = $process.StandardOutput.ReadLineAsync()
        $errTask = $process.StandardError.ReadLineAsync()
        while ($true) {
            # Drain both pipes independently; never wait synchronously for a line.
            for ($i = 0; $i -lt 500 -and $null -ne $outTask -and $outTask.IsCompleted; $i++) {
                $line = $outTask.GetAwaiter().GetResult()
                if ($null -eq $line) { $outTask = $null; break }
                $stdout.WriteLine($line)
                $outCount++
                if ($line -match '^PROGRESS ([0-9]+)$' -and [int]$Matches[1] -gt $lastSequence) {
                    $lastSequence = [int]$Matches[1]
                    $lastProgress = $watch.ElapsedMilliseconds
                }
                $outTask = $process.StandardOutput.ReadLineAsync()
            }
            for ($i = 0; $i -lt 500 -and $null -ne $errTask -and $errTask.IsCompleted; $i++) {
                $line = $errTask.GetAwaiter().GetResult()
                if ($null -eq $line) { $errTask = $null; break }
                $stderr.WriteLine($line)
                $errCount++
                $errTask = $process.StandardError.ReadLineAsync()
            }
            if (($watch.ElapsedMilliseconds - $lastTick) -ge 100) {
                $ticks++
                $lastTick = $watch.ElapsedMilliseconds
            }
            if ($process.HasExited -and $null -eq $outTask -and $null -eq $errTask) { break }
            if (($watch.ElapsedMilliseconds - $lastProgress) -ge $limitMs) {
                $timedOut = $true
                # Only this deliberately launched fake backend is terminated.
                if (-not $process.HasExited) { $process.Kill() }
                if (-not $process.WaitForExit(2000)) { throw 'Fake backend cleanup exceeded limit.' }
                break
            }
            Start-Sleep -Milliseconds 10
        }
        $duration = $watch.ElapsedMilliseconds
        $code = $process.ExitCode
        switch ($mode) {
            'progress' { $passed = -not $timedOut -and $code -eq 0 -and $lastSequence -eq 7 -and $duration -gt $limitMs }
            'stall' { $passed = $timedOut -and $lastSequence -eq 0 -and $outCount -ge 2 -and $errCount -ge 2 -and $ticks -ge 3 }
            'flood' { $passed = -not $timedOut -and $code -eq 0 -and $outCount -eq 1616 -and $errCount -eq 1600 }
            'crash' { $passed = -not $timedOut -and $code -eq 23 -and $lastSequence -eq 1 -and $errCount -eq 1 }
        }
        $results += [pscustomobject]@{ Case = $mode; Pass = $passed; DurationMs = $duration; TimedOut = $timedOut;
            ExitCode = $code; StatusTicks = $ticks; StdoutLines = $outCount; StderrLines = $errCount; ProgressSequence = $lastSequence }
    }
    finally {
        if ($null -ne $process -and -not $process.HasExited) { $process.Kill(); $null = $process.WaitForExit(2000) }
        $stdout.Dispose()
        $stderr.Dispose()
        $process.Dispose()
    }
}
$report = [ordered]@{ PowerShellVersion = $PSVersionTable.PSVersion.ToString(); LanguageMode = $ExecutionContext.SessionState.LanguageMode.ToString();
    Pass = @($results | Where-Object { -not $_.Pass }).Count -eq 0; Cases = $results; HardwareAccess = $false }
$report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $OutputRoot 'result.json') -Encoding UTF8
$report | ConvertTo-Json -Depth 5
if (-not $report.Pass) { exit 1 }
