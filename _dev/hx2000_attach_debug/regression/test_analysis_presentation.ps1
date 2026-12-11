[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use a new output directory.'}
$null=New-Item -ItemType Directory -Path $OutputRoot
$capture=Join-Path $repo 'tools/hx2000_attach_debug/captures/hx280025_led_trap_001'
$baselineRoot=Join-Path $repo 'tools/hx2000_attach_debug/captures/analysis_hx280025_led_trap_001'
$baseline=Get-Content (Join-Path $baselineRoot 'report.json') -Raw|ConvertFrom-Json
# Use the ELF preserved with the original analysis, not a subsequently rebuilt demo.
$elf=Join-Path $baselineRoot 'symbols.elf'
$savedIde=$env:HAAWKING_IDE_ROOT;$savedColor=$env:NO_COLOR;$env:NO_COLOR='1'
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/analyze_support.psm1') -Force -PassThru
function Get-TreeDigest($Path){return (@(Get-ChildItem $Path -Recurse -File|Sort-Object FullName|ForEach-Object {$_.FullName+':'+(Get-FileHash $_.FullName).Hash}) -join "`n")}
$before=Get-TreeDigest $capture
$cases=New-Object 'System.Collections.Generic.List[object]'
try {
    foreach($case in @('no_elf','trap_elf','missing_csr')) {
        $inputCapture=$capture;$caseElf=$null;$confirmed=$false;$names=@();$expected=0
        $env:HAAWKING_IDE_ROOT=''
        if($case -eq 'trap_elf'){$caseElf=$elf;$confirmed=$true;$names=@('g_demo_status','g_demo_counter','g_demo_samples','s_demo_cookie');$expected=1;$env:HAAWKING_IDE_ROOT=$IdeRoot}
        if($case -eq 'missing_csr') {
            $inputCapture=Join-Path $OutputRoot 'missing_csr_input';Copy-Item -LiteralPath $capture -Destination $inputCapture -Recurse
            $registerPath=Join-Path $inputCapture 'registers.json';$regs=Get-Content $registerPath -Raw|ConvertFrom-Json
            $csr=$regs.Csrs|Where-Object {$_.Name -eq 'mcause'};$csr.Status='Missing';$csr.Value=$null;$csr.Hex=$null
            $regs|ConvertTo-Json -Depth 12|Set-Content -LiteralPath $registerPath -Encoding UTF8;$expected=1
        }
        $out=Join-Path $OutputRoot $case
        $stream=@(Invoke-HxAnalyze -Capture $inputCapture -Elf $caseElf -ElfMatchConfirmed:$confirmed -Variable $names -Output $out 6>&1)
        $result=@($stream|Where-Object {$_ -isnot [System.Management.Automation.InformationRecord]})[-1]
        $console=New-Object Text.StringBuilder
        foreach($record in @($stream|Where-Object {$_ -is [System.Management.Automation.InformationRecord]})) {
            $null=$console.Append($record.MessageData.ToString())
            if(-not $record.MessageData.NoNewLine){$null=$console.AppendLine()}
        }
        $text=$console.ToString()
        $text|Set-Content -LiteralPath (Join-Path $out 'console.txt') -Encoding UTF8
        if($result.ExitCode -ne $expected){throw ($case+': unexpected status '+($result|ConvertTo-Json -Compress))}
        foreach($name in @('mstatus','mie','mtvec','mepc','mcause','mtval','mip')){if($text -notmatch ('(?m)^  '+$name+'\s')){throw ('Missing console CSR '+$name)}}
        if($text.Contains([string][char]27)){throw 'Console contains embedded ANSI escapes with NO_COLOR.'}
        $report=Get-Content (Join-Path $out 'report.json') -Raw|ConvertFrom-Json
        if($case -eq 'no_elf') {
            if((Test-Path (Join-Path $out 'snapshot.core')) -or $report.Csrs[4].Hex -ne '0x00000002'){throw 'No-ELF CSR requires a backend or lost the value.'}
            if($text -notmatch 'Illegal instruction' -or $text -notmatch 'PC matches the mtvec base'){throw 'No-ELF CSR interpretation/boundary caution missing.'}
        }
        if($case -eq 'trap_elf') {
            if(($report.Stack.Frames|ConvertTo-Json -Depth 6 -Compress) -cne ($baseline.Stack.Frames|ConvertTo-Json -Depth 6 -Compress)){throw 'Presentation changed parsed frames.'}
            if(($report.Issues -join "`n") -cne ($baseline.Issues -join "`n")){throw 'Presentation changed Issues/status rules.'}
            if($text -notmatch '#2 .*5A5AA5A5.*UNVERIFIED' -or $text -notmatch 'demoTrapLeaf \+ 32' -or $text -notmatch 'does not establish'){throw 'Trap presentation lacks address/uncertainty annotations.'}
            if(($report.Variables|ConvertTo-Json -Depth 8 -Compress) -cne ($baseline.Variables|ConvertTo-Json -Depth 8 -Compress)){throw 'Presentation changed decoded variables.'}
            $plain=Get-Content (Join-Path $out 'report.txt') -Raw
            if($plain -notmatch 'UNVERIFIED' -or $plain.Contains([string][char]27)){throw 'Text report lost annotations or contains colors.'}
        }
        if($case -eq 'missing_csr' -and $text -notmatch 'mcause\s+<unavailable> \[Missing\]'){throw 'Unavailable CSR displayed as a valid value.'}
        $cases.Add([ordered]@{Case=$case;ExitCode=$result.ExitCode;Pass=$true})
    }
    if((Get-TreeDigest $capture) -cne $before){throw 'Source capture changed.'}
    $summary=[ordered]@{Pass=$true;PowerShell=$PSVersionTable.PSVersion.ToString();HardwareAccess=$false;Cases=$cases.ToArray()}
    $summary|ConvertTo-Json -Depth 8|Set-Content (Join-Path $OutputRoot 'result.json') -Encoding UTF8
    $summary|ConvertTo-Json -Depth 8
} finally {$env:HAAWKING_IDE_ROOT=$savedIde;$env:NO_COLOR=$savedColor;Remove-Module $module -Force}
