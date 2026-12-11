[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[Parameter(Mandatory)][string]$Fixtures,[string]$ToolRoot,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
if(-not $ToolRoot){$ToolRoot=Join-Path $repo 'tools/hx2000_attach_debug'}
$ToolRoot=(Resolve-Path -LiteralPath $ToolRoot).Path
$Fixtures=(Resolve-Path -LiteralPath $Fixtures).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use a new integration output.'}
$null=New-Item -ItemType Directory -Path $OutputRoot
$oldIde=$env:HAAWKING_IDE_ROOT;$env:HAAWKING_IDE_ROOT=$IdeRoot
$captureModule=Import-Module (Join-Path $ToolRoot 'scripts/internal/capture_support.psm1') -Force -PassThru
$analysisModule=Import-Module (Join-Path $ToolRoot 'scripts/internal/analyze_support.psm1') -Force -PassThru
$fake=Join-Path $PSScriptRoot 'fake_capture_backend.ps1'
$shell=Join-Path $PSHOME 'powershell.exe';if(-not(Test-Path $shell)){$shell=Join-Path $PSHOME 'pwsh.exe'}
$state=@{Fixture=''}
$factory={param($Kind,$FileName,$Arguments)
    $gdbPort=0;$tclPort=0
    foreach($arg in $Arguments){if($arg -match '^gdb_port ([0-9]+)$'){$gdbPort=[int]$Matches[1]};if($arg -match '^tcl_port ([0-9]+)$'){$tclPort=[int]$Matches[1]}}
    return [pscustomobject]@{FileName=$shell;Arguments=@('-NoProfile','-NonInteractive','-File',$fake,'-Kind',$Kind,'-Scenario','complete','-GdbPort',[string]$gdbPort,'-TclPort',[string]$tclPort,'-Fixture',$state.Fixture)}
}.GetNewClosure()
& $captureModule {param($Factory)$script:HxProcessFactory=$Factory} $factory
$results=New-Object 'System.Collections.Generic.List[object]'
try {
    $files=Get-Content (Join-Path $Fixtures 'cases.json') -Raw|ConvertFrom-Json
    foreach($file in $files) {
        $fixture=Get-Content -LiteralPath $file -Raw|ConvertFrom-Json;$state.Fixture=$file
        $name=$fixture.Chip+'_mode_'+$fixture.Mode
        $capture=Join-Path $OutputRoot ($name+'/capture')
        $result=Invoke-HxCapture -Config (Join-Path $ToolRoot ('configs/templates/'+$fixture.Chip+'/attach.cfg')) -Output $capture 6>$null 3>$null
        if($result.ExitCode -ne 0 -or -not $result.HaltBeforeExit -or -not $result.CleanupComplete){throw ('Capture did not complete with confirmed halt: '+($result|ConvertTo-Json -Compress))}
        $before=(Get-FileHash (Join-Path $capture 'manifest.json')).Hash
        $analysis=Invoke-HxAnalyze -Capture $capture -Elf $fixture.Elf -ElfMatchConfirmed -Variable g_demo_counter,g_demo_status,g_demo_samples,g_demo_sample_ptr,s_demo_cookie -Output (Join-Path $OutputRoot ($name+'/analysis')) 6>$null 3>$null
        if($analysis.ExitCode -ne 0){throw ('Analysis failed: '+($analysis|ConvertTo-Json -Compress))}
        $report=Get-Content (Join-Path $analysis.Output 'report.json') -Raw|ConvertFrom-Json
        if($report.VerifiedRamBytes -ne $result.PlannedRamBytes){throw 'RAM coverage mismatch.'}
        if((Get-FileHash (Join-Path $capture 'manifest.json')).Hash -ne $before){throw 'Analysis modified source manifest.'}
        for($i=0;$i -lt $fixture.ExpectedStack.Count;$i++){if($report.Stack.Frames[$i].Function -cne $fixture.ExpectedStack[$i]){throw ('Actual demo CFI mismatch: '+($report.Stack|ConvertTo-Json -Depth 6 -Compress))}}
        foreach($variable in $report.Variables){if($variable.Status -ne 'Decoded'){throw ('Demo object was not decoded: '+($variable|ConvertTo-Json -Compress))}}
        $expected='0x{0:x}' -f [long]$fixture.ExpectedCounter
        if($report.Variables[0].Value -cne $expected){throw 'Demo counter does not match synthetic SRAM.'}
        $phase=if($fixture.Mode -eq 1){'0x2'}else{'0x1'}
        if($report.Variables[1].Value -notmatch ('phase = '+[regex]::Escape($phase)+'[,}]')){throw 'Demo phase mismatch.'}
        $cookie=if($fixture.Mode -eq 1){'0x5a5aa5a5'}else{'0x0'}
        if($report.Variables[4].Value -cne $cookie){throw 'Demo static object mismatch.'}
        $results.Add([ordered]@{Chip=$fixture.Chip;Mode=$fixture.Mode;RamBytes=$report.VerifiedRamBytes;CaptureExit=$result.ExitCode;AnalysisExit=$analysis.ExitCode;Frames=@($report.Stack.Frames|ForEach-Object {$_.Function});VariablesDecoded=$report.Variables.Count;Pass=$true})
    }
    $summary=[ordered]@{Pass=$true;PowerShell=$PSVersionTable.PSVersion.ToString();HardwareAccess=$false;Evidence='Synthetic captured bytes + actual vendor-built demo ELF, not execution proof';Cases=$results.ToArray()}
    $summary|ConvertTo-Json -Depth 8|Set-Content (Join-Path $OutputRoot 'result.json') -Encoding UTF8
    $summary|ConvertTo-Json -Depth 8
}finally{$env:HAAWKING_IDE_ROOT=$oldIde;Remove-Module $captureModule,$analysisModule -Force}
