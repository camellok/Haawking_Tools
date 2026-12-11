[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[Parameter(Mandatory)][string]$Fixture,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$Fixture=(Resolve-Path -LiteralPath $Fixture).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use a fresh test output root.'}
$null=New-Item -ItemType Directory -Path $OutputRoot
$savedIde=$env:HAAWKING_IDE_ROOT;$env:HAAWKING_IDE_ROOT=$IdeRoot
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/analyze_support.psm1') -Force -PassThru
function Save-Json($Path,$Value){$Value|ConvertTo-Json -Depth 16|Set-Content -LiteralPath $Path -Encoding UTF8}
function New-Capture([string]$Name){
    $path=Join-Path $OutputRoot ('inputs/'+$Name);$null=New-Item -ItemType Directory -Path (Join-Path $path 'memory') -Force
    $fixtureInfo=Get-Content -LiteralPath (Join-Path $Fixture 'fixture_snapshot.json') -Raw|ConvertFrom-Json
    $ram=[IO.File]::ReadAllBytes((Join-Path $Fixture 'ram.bin'))
    $blocks=@()
    for($i=0;$i -lt $ram.Length;$i+=1024){
        $start=65536+$i;$file='memory/fixture_{0:X8}.bin' -f $start;$bytes=New-Object byte[] 1024
        [Array]::Copy($ram,$i,$bytes,0,1024);[IO.File]::WriteAllBytes((Join-Path $path $file),$bytes)
        $blocks+=[ordered]@{Region='fixture_ram';Start=$start;End=($start+1024);Length=1024;Status='Read';File=$file;Sha256=(Get-FileHash -LiteralPath (Join-Path $path $file)).Hash.ToLowerInvariant();Error=$null}
    }
    $registers=[ordered]@{SchemaVersion=1;Pc=[ordered]@{Name='pc';Status='Read';Value=$fixtureInfo.registers[0];Hex=('0x{0:X8}' -f [long]$fixtureInfo.registers[0])};Gpr=@();Csrs=@()}
    for($i=0;$i -lt 32;$i++){$value=if($i -eq 0){0}else{[long]$fixtureInfo.registers[$i]};$registers.Gpr+=[ordered]@{Name=('x'+$i);Status='Read';Value=$value;Hex=('0x{0:X8}' -f $value)}}
    foreach($name in @('mstatus','mie','mtvec','mepc','mcause','mtval','mip')){$value=if($name -eq 'mcause'){2}else{0};$registers.Csrs+=[ordered]@{Name=$name;Status='Read';Value=$value;Hex=('0x{0:X8}' -f $value)}}
    Save-Json (Join-Path $path 'registers.json') $registers
    Save-Json (Join-Path $path 'manifest.json') ([ordered]@{SchemaVersion=1;CaptureId='synthetic_fixture';Status='Complete';RegistersFile='registers.json';SnapshotAtomic=$false;Target=@{Xlen=32;ByteOrder='little';Chip='Synthetic_RV32'};MemoryRegions=@(@{Name='fixture_ram';Start=65536;End=81920});MemoryBlocks=$blocks;PlannedRamBytes=16384;ReadRamBytes=16384})
    return $path
}
function Get-TreeHash([string]$Root){return (@(Get-ChildItem -LiteralPath $Root -File -Recurse|Sort-Object FullName|ForEach-Object {$_.FullName+':'+(Get-FileHash -LiteralPath $_.FullName).Hash}) -join "`n")}
$results=New-Object 'System.Collections.Generic.List[object]'
try {
    $original=New-Capture 'original'
    $originalHash=Get-TreeHash $original
    $elf=Join-Path $Fixture 'fixture.elf'
    $cases=@('no_elf','legacy_hold_true','legacy_hold_false','legacy_partial','symbols','variables','ambiguous','qualified','missing_block','corrupt_block','missing_stack','missing_register','no_debug','no_unwind','adjacent_regions','wrong_arch','wrong_layout','malformed_elf','expression','unknown_object','local_object','path_escape','overlap','bad_register','unknown_schema','existing_output','no_ide','inside_capture')
    foreach($case in $cases) {
        $capture=$original;$caseElf=$elf;$names=@();$qualifier=$null;$expected=0;$confirmed=$true
        if($case -in @('legacy_hold_true','legacy_hold_false','legacy_partial')) {
            $capture=New-Capture $case
            $legacy=Get-Content (Join-Path $capture 'manifest.json') -Raw|ConvertFrom-Json
            $legacy.Target|Add-Member -NotePropertyName ExitHoldVerified -NotePropertyValue ($case -eq 'legacy_hold_true')
            if($case -eq 'legacy_partial'){$legacy.Status='Partial';$expected=1}
            Save-Json (Join-Path $capture 'manifest.json') $legacy
        }
        if($case -in @('missing_block','corrupt_block','missing_stack','missing_register','path_escape','overlap','bad_register','unknown_schema')){
            $capture=New-Capture $case;$manifest=Get-Content (Join-Path $capture 'manifest.json') -Raw|ConvertFrom-Json;$regs=Get-Content (Join-Path $capture 'registers.json') -Raw|ConvertFrom-Json
            switch($case){
                'missing_block' {Remove-Item -LiteralPath (Join-Path $capture $manifest.MemoryBlocks[0].File);$names=@('fixture_counter');$expected=1}
                'corrupt_block' {[IO.File]::WriteAllBytes((Join-Path $capture $manifest.MemoryBlocks[0].File),(New-Object byte[] 1024));$names=@('fixture_counter');$expected=1}
                'missing_stack' {Remove-Item -LiteralPath (Join-Path $capture $manifest.MemoryBlocks[11].File);$expected=1}
                'missing_register' {$regs.Gpr[8].Status='Missing';$regs.Gpr[8].Value=$null;$regs.Gpr[8].Hex=$null;Save-Json (Join-Path $capture 'registers.json') $regs;$names=@('fixture_counter');$expected=1}
                'path_escape' {$manifest.MemoryBlocks[0].File='../outside.bin';Save-Json (Join-Path $capture 'manifest.json') $manifest;$names=@('fixture_counter');$expected=1}
                'overlap' {$manifest.MemoryBlocks[1].Start=$manifest.MemoryBlocks[0].Start;Save-Json (Join-Path $capture 'manifest.json') $manifest;$expected=2}
                'bad_register' {$regs.Pc.Hex='0xFFFFFFFF';Save-Json (Join-Path $capture 'registers.json') $regs;$expected=1}
                'unknown_schema' {$manifest.SchemaVersion=99;Save-Json (Join-Path $capture 'manifest.json') $manifest;$expected=2}
            }
        }
        switch($case){
            'no_elf' {$caseElf=$null;$confirmed=$false;$env:HAAWKING_IDE_ROOT=''}
            'symbols' {$confirmed=$false;$expected=1}
            'variables' {$names=@('fixture_counter','fixture_static_state','fixture_status','fixture_array','fixture_pointer')}
            'ambiguous' {$names=@('fixture_duplicate');$expected=1}
            'qualified' {$names=@('fixture_duplicate');$qualifier='offline_duplicate.c'}
            'no_debug' {$caseElf=Join-Path $OutputRoot 'no_debug.elf';Copy-Item $elf $caseElf;& (Join-Path $IdeRoot 'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-objcopy.exe') --strip-debug $caseElf;if($LASTEXITCODE -ne 0){throw 'objcopy failed'};$names=@('fixture_counter');$expected=1}
            'no_unwind' {$caseElf=Join-Path $OutputRoot 'no_debug.elf';$expected=1}
            'adjacent_regions' {
                $capture=New-Capture 'adjacent_regions';$manifest=Get-Content (Join-Path $capture 'manifest.json') -Raw|ConvertFrom-Json
                $manifest.MemoryRegions=@(@{Name='first';Start=65536;End=65540},@{Name='second';Start=65540;End=81920})
                $first=$manifest.MemoryBlocks[0];$firstFile=Join-Path $capture $first.File;$data=[IO.File]::ReadAllBytes($firstFile)
                $head=New-Object byte[] 4;$tail=New-Object byte[] 1020;[Array]::Copy($data,0,$head,0,4);[Array]::Copy($data,4,$tail,0,1020)
                $first.Region='first';$first.End=65540;$first.Length=4;[IO.File]::WriteAllBytes($firstFile,$head);$first.Sha256=(Get-FileHash $firstFile).Hash.ToLowerInvariant()
                $nextFile='memory/fixture_00010004.bin';[IO.File]::WriteAllBytes((Join-Path $capture $nextFile),$tail)
                foreach($block in $manifest.MemoryBlocks|Select-Object -Skip 1){$block.Region='second'}
                $manifest.MemoryBlocks=@($first)+@(@{Region='second';Start=65540;End=66560;Length=1020;Status='Read';File=$nextFile;Sha256=(Get-FileHash (Join-Path $capture $nextFile)).Hash.ToLowerInvariant();Error=$null})+@($manifest.MemoryBlocks|Select-Object -Skip 1)
                Save-Json (Join-Path $capture 'manifest.json') $manifest;$names=@('fixture_array')
            }
            'wrong_arch' {$caseElf=Join-Path $OutputRoot 'wrong_arch.elf';$bytes=[IO.File]::ReadAllBytes($elf);$bytes[18]=3;[IO.File]::WriteAllBytes($caseElf,$bytes);$expected=2}
            'wrong_layout' {$capture=New-Capture 'wrong_layout';$regs=Get-Content (Join-Path $capture 'registers.json') -Raw|ConvertFrom-Json;$regs.Pc.Value=0x500000;$regs.Pc.Hex='0x00500000';Save-Json (Join-Path $capture 'registers.json') $regs;$expected=2}
            'malformed_elf' {$caseElf=Join-Path $OutputRoot 'malformed.elf';[IO.File]::WriteAllBytes($caseElf,[byte[]]@(1,2,3));$expected=2}
            'expression' {$names=@('fixture_counter=1');$expected=2}
            'unknown_object' {$names=@('fixture_nonexistent');$expected=1}
            'local_object' {$names=@('fixture_local');$expected=1}
            'existing_output' {$expected=2}
            'no_ide' {$env:HAAWKING_IDE_ROOT='';$expected=2}
            'inside_capture' {$expected=2}
        }
        $out=Join-Path $OutputRoot ('reports/'+$case)
        if($case -eq 'existing_output'){$out=Join-Path $OutputRoot 'reports/no_elf'}
        if($case -eq 'inside_capture'){$out=Join-Path $capture 'analysis'}
        $before=Get-TreeHash $capture
        $result=Invoke-HxAnalyze -Capture $capture -Elf $caseElf -Variable $names -VariableFile $qualifier -ElfMatchConfirmed:$confirmed -Output $out 6>$null 3>$null
        $env:HAAWKING_IDE_ROOT=$IdeRoot
        if($result.ExitCode -ne $expected){throw ($case+': expected '+$expected+'; '+($result|ConvertTo-Json -Compress))}
        if((Get-TreeHash $capture) -cne $before){throw ($case+': source capture changed.')}
        $report=if($result.Output){Get-Content (Join-Path $result.Output 'report.json') -Raw|ConvertFrom-Json}else{$null}
        if($case -eq 'no_elf' -and ($report.VerifiedRamBytes -ne 16384 -or $report.Csrs[4].Fields.StandardMeaning -ne 'Illegal instruction' -or (Test-Path (Join-Path $out 'snapshot.core')))){throw 'Base report failed.'}
        if($case -eq 'symbols'){
            if($report.Elf.MatchStatus -ne 'Unverified' -or $report.Stack.Frames.Count -ne 3 -or $report.Stack.Frames[0].Function -ne 'fixture_leaf' -or $report.Stack.Frames[1].Function -ne 'fixture_middle' -or $report.Stack.Frames[2].Function -ne 'fixture_root'){throw 'Function/CFI stack recovery failed.'}
        }
        if($case -eq 'variables'){
            foreach($item in $report.Variables){if($item.Status -ne 'Decoded'){throw ('Variable decoding failed: '+($item|ConvertTo-Json -Compress))}}
            if($report.Variables[0].Value -notmatch 'aabbccdd' -or $report.Variables[1].Value -notmatch '12345678' -or $report.Variables[2].Value -notmatch 'state = 0x44, count = 0x55' -or $report.Variables[3].Value -notmatch '0x10, 0x20, 0x30, 0x40' -or $report.Variables[4].Value -ne '0x20000000'){throw 'Decoded values differ from captured data.'}
        }
        if($case -eq 'ambiguous' -and ($report.Variables[0].Status -ne 'Ambiguous' -or $report.Variables[0].Candidates.Count -ne 2)){throw 'Static ambiguity not preserved.'}
        if($case -eq 'qualified' -and $report.Variables[0].Status -ne 'Decoded'){throw 'Static file qualification failed.'}
        if($case -in @('missing_block','corrupt_block','path_escape') -and ($report.VerifiedRamBytes -ne 15360 -or $report.Variables[0].Status -ne 'Unavailable' -or $null -ne $report.Variables[0].Value)){throw 'Missing memory used ELF initial values.'}
        if($case -in @('missing_register','bad_register') -and $report.Stack.Status -ne 'Unavailable'){throw 'Invented registers were used to unwind.'}
        if($case -eq 'missing_register' -and $report.Variables[0].Status -ne 'Decoded'){throw 'Memory-only core variable query failed.'}
        if($case -eq 'missing_stack' -and $report.Stack.StopReason -notmatch 'Cannot access memory'){throw 'Missing stack stop reason was lost.'}
        if($case -eq 'no_debug' -and $report.Variables[0].Status -ne 'RawOnly'){throw 'Absent type information was invented.'}
        if($case -eq 'no_unwind' -and ($report.Stack.Frames.Count -ne 1 -or @($report.Issues|Where-Object {$_ -match 'No caller frame'}).Count -ne 1)){throw 'Insufficient unwind was hidden.'}
        if($case -eq 'adjacent_regions' -and ($report.VerifiedRamBytes -ne 16384 -or $report.Variables[0].Status -ne 'Decoded')){throw 'Contiguous regions were treated as a hole.'}
        if($null -ne $report -and -not $report.CleanupComplete){throw 'Owned offline backend was not cleaned up.'}
        $results.Add([pscustomobject]@{Case=$case;ExitCode=$result.ExitCode;Pass=$true})
    }
    if((Get-TreeHash $original) -cne $originalHash){throw 'Original fixture was modified.'}
    $summary=[ordered]@{Pass=$true;HardwareAccess=$false;PowerShell=$PSVersionTable.PSVersion.ToString();Backend='real vendor GDB, synthetic SRAM/registers';Cases=$results.ToArray()}
    Save-Json (Join-Path $OutputRoot 'result.json') $summary;$summary|ConvertTo-Json -Depth 6
}finally{$env:HAAWKING_IDE_ROOT=$savedIde;Remove-Module $module -Force}
