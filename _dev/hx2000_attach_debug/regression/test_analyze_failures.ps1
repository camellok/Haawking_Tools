[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[Parameter(Mandatory)][string]$Capture,[Parameter(Mandatory)][string]$Elf,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$Capture=(Resolve-Path -LiteralPath $Capture).Path;$Elf=(Resolve-Path -LiteralPath $Elf).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use fresh failure test output.'}
$null=New-Item -ItemType Directory -Path $OutputRoot
$fake=Join-Path $PSScriptRoot 'fake_analyze_backend.ps1'
$shell=Join-Path $PSHOME 'powershell.exe';if(-not(Test-Path $shell)){$shell=Join-Path $PSHOME 'pwsh.exe'}
$savedIde=$env:HAAWKING_IDE_ROOT;$env:HAAWKING_IDE_ROOT=$IdeRoot
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/analyze_support.psm1') -Force -PassThru
$state=@{Scenario='crash'}
$factory={param($Kind,$FileName,$Arguments)
    if($Kind -eq 'Gdb'){return [pscustomobject]@{FileName=$shell;Arguments=@('-NoProfile','-NonInteractive','-File',$fake,'-Scenario',$state.Scenario)}}
    return [pscustomobject]@{FileName=$FileName;Arguments=$Arguments}
}.GetNewClosure()
$writer=& $module {(Get-Command Write-HxJson).ScriptBlock}
$results=New-Object 'System.Collections.Generic.List[object]'
try {
    foreach($scenario in @('crash','stall','cleanup_failure','output_failure')) {
        $state.Scenario=$scenario
        & $module {param($Factory)$script:HxProcessFactory=$Factory} $factory
        if($scenario -eq 'output_failure') {
            & $module {
                param($Original)
                $script:HxOriginalWriter=$Original
                function script:Write-HxJson([string]$Path,$Value){if($Value.Status -ne 'InProgress'){throw 'Simulated final report failure.'};& $script:HxOriginalWriter $Path $Value}
            } $writer
        }
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $result=Invoke-HxAnalyze -Capture $Capture -Elf $Elf -ElfMatchConfirmed -Output (Join-Path $OutputRoot $scenario) 6>$null 3>$null
        & $module {param($Original)Set-Item Function:script:Write-HxJson -Value $Original} $writer
        if($result.ExitCode -ne 2){throw ($scenario+': expected failure; '+($result|ConvertTo-Json -Compress))}
        if($scenario -eq 'stall' -and ($clock.ElapsedMilliseconds -lt 30000 -or $clock.ElapsedMilliseconds -gt 42000)){throw 'Offline timeout was not bounded at 30 seconds.'}
        $report=Get-Content (Join-Path $result.Output 'report.json') -Raw|ConvertFrom-Json
        if($scenario -eq 'cleanup_failure' -and $report.CleanupComplete){throw 'Forced termination was reported clean.'}
        $left=@(Get-CimInstance Win32_Process | Where-Object {$_.CommandLine -like '*-File*fake_analyze_backend.ps1*'})
        if($left.Count -ne 0){throw 'Owned fake analyzer backend survived cleanup.'}
        $results.Add([pscustomobject]@{Case=$scenario;ExitCode=$result.ExitCode;DurationMs=$clock.ElapsedMilliseconds;Pass=$true})
    }
    $summary=[ordered]@{Pass=$true;HardwareAccess=$false;PowerShell=$PSVersionTable.PSVersion.ToString();Cases=$results.ToArray()}
    $summary|ConvertTo-Json -Depth 6|Set-Content (Join-Path $OutputRoot 'result.json') -Encoding UTF8
    $summary|ConvertTo-Json -Depth 6
}finally{$env:HAAWKING_IDE_ROOT=$savedIde;Remove-Module $module -Force}
