[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[switch]$CompareDemoFunctions,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use a new private-comparison output directory.'}
$null=New-Item -ItemType Directory -Path (Join-Path $OutputRoot 'logs')
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -Force -PassThru
$oldIde=$env:HAAWKING_IDE_ROOT;$env:HAAWKING_IDE_ROOT=$IdeRoot
try {
    & $module {
        param($Output,[bool]$CompareFirmware)
        function Save-HxCapture($Context){Write-HxJson (Join-Path $Context.Output 'security_state.json') $Context.Manifest}
        function Read-PrivateBytes($Context,[long]$Address,[int]$Length,[bool]$Words) {
            $unit=if($Words){4}else{1};$verb=if($Words){'mdw'}else{'mdb'}
            $reply=Invoke-HxMonitor $Context ('{0} 0x{1:X8} {2}' -f $verb,$Address,($Length/$unit))
            if(-not $reply.Success){throw 'Private comparison read failed.'}
            $bytes=New-Object 'System.Collections.Generic.List[byte]';$cursor=$Address
            foreach($line in ($reply.Console -split '[\r\n]+')) {
                if(-not $line.Trim()){continue}
                if($line -notmatch '^\s*(?:0x)?([0-9a-fA-F]{8}):\s*(.*)$'){throw 'Private response format invalid.'}
                if([Convert]::ToInt64($Matches[1],16) -ne $cursor){throw 'Private response address invalid.'}
                $tokens=$Matches[2].Trim() -split '\s+'
                foreach($token in $tokens) {
                    if($token -notmatch ('^[0-9a-fA-F]{'+(2*$unit)+'}$')){throw 'Private response length invalid.'}
                    $value=[Convert]::ToUInt32($token,16)
                    for($i=0;$i -lt $unit;$i++){$bytes.Add([byte](($value -shr (8*$i)) -band 255));$cursor++}
                }
            }
            $reply=$null;$tokens=$null;$token=$null;$value=0
            if($bytes.Count -ne $Length){throw 'Private response incomplete.'}
            return ,$bytes.ToArray()
        }
        function Compare-PrivateRow([long]$Address,[byte[]]$Target,[string[]]$Expected,[bool]$Selected,[string]$Zone) {
            $wordMatches=@();$byteMatches=@()
            for($word=0;$word -lt 4;$word++) {
                $expectedWord=[Convert]::ToUInt32($Expected[$word],16)
                $targetWord=[BitConverter]::ToUInt32($Target,4*$word)
                $wordMatches+=($targetWord -eq $expectedWord)
                for($b=0;$b -lt 4;$b++){$byteMatches+=($Target[4*$word+$b] -eq [byte](($expectedWord -shr (8*$b)) -band 255))}
            }
            $expectedWord=0;$targetWord=0
            return [ordered]@{Zone=$Zone;Address=('0x{0:X8}' -f $Address);SelectedPasswordRow=$Selected;WordMatches=$wordMatches;LittleEndianByteMatches=$byteMatches;AllWordsMatch=(@($wordMatches|Where-Object{-not $_}).Count -eq 0)}
        }
        function Get-HostFunctionRanges([string]$Elf,[string]$Nm) {
            $image=[IO.File]::ReadAllBytes($Elf)
            if($image.Length -lt 52 -or $image[0] -ne 127 -or $image[1] -ne 69 -or $image[2] -ne 76 -or $image[3] -ne 70 -or $image[4] -ne 1 -or $image[5] -ne 1){throw 'Expected a host RV32 little-endian ELF.'}
            $sectionOffset=[BitConverter]::ToUInt32($image,32);$entrySize=[BitConverter]::ToUInt16($image,46);$sectionCount=[BitConverter]::ToUInt16($image,48)
            if($entrySize -lt 40 -or ($sectionOffset+[long]$entrySize*$sectionCount) -gt $image.Length){throw 'Invalid ELF section table.'}
            $symbols=@(& $Nm --defined-only --print-size --format=posix $Elf 2>$null)
            $ranges=@()
            foreach($name in @('main','DEMO_run')) {
                $pattern='^'+[regex]::Escape($name)+'\s+T\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)\s*$'
                $found=@($symbols|Where-Object{$_ -match $pattern})
                if($found.Count -ne 1 -or $found[0] -notmatch $pattern){throw 'Expected demo function symbol missing.'}
                $address=[Convert]::ToInt64($Matches[1],16);$length=[Convert]::ToInt32($Matches[2],16)
                if($length -lt 1 -or $length -gt 1024 -or $address -lt 0x600000 -or ($address+$length) -gt 0x640000){throw 'Demo function is outside bounded Flash range.'}
                $expectedBytes=$null
                for($i=0;$i -lt $sectionCount;$i++) {
                    $offset=[int]($sectionOffset+$entrySize*$i)
                    $type=[BitConverter]::ToUInt32($image,$offset+4);$vma=[BitConverter]::ToUInt32($image,$offset+12);$fileOffset=[BitConverter]::ToUInt32($image,$offset+16);$size=[BitConverter]::ToUInt32($image,$offset+20)
                    if($type -eq 8 -or $address -lt $vma -or ($address+$length) -gt ([long]$vma+$size)){continue}
                    $sourceOffset=[long]$fileOffset+$address-$vma
                    if(($sourceOffset+$length) -gt $image.Length){throw 'ELF function file range invalid.'}
                    $expectedBytes=New-Object byte[] $length;[Array]::Copy($image,$sourceOffset,$expectedBytes,0,$length);break
                }
                if($null -eq $expectedBytes){throw 'ELF function section not found.'}
                $ranges+=@{Name=$name;Address=$address;Length=$length;Expected=$expectedBytes}
            }
            return $ranges
        }
        $config=Get-HxConfiguration (Join-Path $script:HxToolRoot 'configs/user/hx280025_board.cfg')
        if($config.Profile.TemplateId -ne 'hx280025_edd'){throw 'This private diagnostic is limited to HX280025.'}
        $expected=@{}
        foreach($zone in @('Zone1','Zone2')) {
            if(-not $config.Passwords.ContainsKey($zone) -or $config.Passwords[$zone].Count -ne 4){throw 'Both local zone credentials are required.'}
            $expected[$zone]=[string[]]@($config.Passwords[$zone])
        }
        $tools=Get-HxTools;$ports=Get-HxPorts
        $context=[pscustomobject]@{Output=$Output;Configuration=$config;Clock=[Diagnostics.Stopwatch]::StartNew();TimeoutSeconds=120;LastProgress=0L;LastUi=-1000L;LastTextUi=0L;UiUpdates=0;
            Stage='Private DCSM comparison';ReadBytes=0L;TotalBytes=0L;Backends=(New-Object 'System.Collections.Generic.List[object]');OpenOcd=$null;Gdb=$null;Connected=$false;
            GdbPort=$ports[0];TclPort=$ports[1];HaltConfirmed=$false;NextToken=0;SuppressBackendLogs=$true;RegisterRefreshRequired=$false;
            Manifest=[ordered]@{Security=[ordered]@{Method='SdkDcsmKeyRegisters';BackendLogsSuppressed=$true;Zones=(New-Object 'System.Collections.Generic.List[object]')}}}
        $rows=New-Object 'System.Collections.Generic.List[object]';$public=New-Object 'System.Collections.Generic.List[object]'
        $failed=$false;$errorType=$null;$clean=$false;$rangeAgreement=$null;$zone2Agreement=$null;$ls4=$null;$targetBytes=$null;$wordBytes=$null;$zone2Bytes=$null;$zone2Words=$null;$functionRanges=@();$firmwareComparisons=@()
        try {
            Set-HxStage $context 'Private comparison: initialize owned backend (logs suppressed)'
            $args=@('-c','debug_level 2','-c',('set ATTACH_TRANSPORT '+$config.Transport),'-c',('set ATTACH_SPEED_KHZ '+$config.SpeedKHz))
            if($config.Serial -ne ''){$args+=@('-c',('set ATTACH_ADAPTER_SERIAL '+$config.Serial))}
            $args+=@('-f',$config.ConfigPath.Replace('\','/'),'-c',('gdb_port '+$context.GdbPort),'-c',('tcl_port '+$context.TclPort),'-c','init')
            $context.OpenOcd=Start-HxManagedProcess $context 'OpenOcd' $tools.OpenOcd $args
            do {Update-HxProcesses $context;if($context.OpenOcd.Process.HasExited){throw 'Owned backend exited.'};$ready=Get-HxServerListeners $context;if($ready.Gdb -and $ready.Tcl){break};Start-Sleep -Milliseconds 30}while($true)
            Set-HxProgress $context;Test-HxHalt $context;Invoke-HxSecurity $context
            $z1=[Convert]::ToInt64($context.Manifest.Security.Zones[0].ZsbAddress.Substring(2),16)
            $z2=[Convert]::ToInt64($context.Manifest.Security.Zones[1].ZsbAddress.Substring(2),16)
            Set-HxStage $context 'Private comparison: compare bytes in memory only'
            $targetBytes=Read-PrivateBytes $context 0x7a0080 128 $false
            $wordBytes=Read-PrivateBytes $context 0x7a0080 128 $true
            $rangeAgreement=$true;for($i=0;$i -lt 128;$i++){if($targetBytes[$i] -ne $wordBytes[$i]){$rangeAgreement=$false}}
            foreach($address in @(0x7a0090L,0x7a00b0L,0x7a00d0L)) {
                $row=New-Object byte[] 16;[Array]::Copy($targetBytes,[int]($address-0x7a0080),$row,0,16)
                $rows.Add((Compare-PrivateRow $address $row $expected.Zone1 ($address -eq ($z1+0x10)) 'Zone1'))
                [Array]::Clear($row,0,$row.Length)
            }
            if(($z1+0x10) -notin @(0x7a0090L,0x7a00b0L,0x7a00d0L)){
                $row=Read-PrivateBytes $context ($z1+0x10) 16 $false
                $rows.Add((Compare-PrivateRow ($z1+0x10) $row $expected.Zone1 $true 'Zone1'));[Array]::Clear($row,0,$row.Length)
            }
            $zone2Bytes=Read-PrivateBytes $context ($z2+0x10) 16 $false
            $zone2Words=Read-PrivateBytes $context ($z2+0x10) 16 $true
            $zone2Agreement=$true;for($i=0;$i -lt 16;$i++){if($zone2Bytes[$i] -ne $zone2Words[$i]){$zone2Agreement=$false}}
            $rows.Add((Compare-PrivateRow ($z2+0x10) $zone2Bytes $expected.Zone2 $true 'Zone2'))
            Set-HxStage $context 'Private comparison: non-password state'
            foreach($command in @('reg pc force','reg sp force','reg mstatus force','reg misa force','mdw 0x00010320 12',
                'mdw 0x00039434 4','mdw 0x00039484 4','mdw 0x000394A4 2','mdw 0x00038E50 1')) {
                $reply=Invoke-HxMonitor $context $command
                $public.Add([ordered]@{Command=$command;Success=$reply.Success;Console=$reply.Console})
            }
            $ramStat=Read-HxSecurityWord $context 0x394a8
            $field=($ramStat -shr 8) -band 3
            $ls4=[ordered]@{RamStatAddress='0x000394A8';RamStat=('0x{0:X8}' -f $ramStat);Scope='LS4 only';FieldValue=$field;FullAccess=($field -eq 3);Owner=$null;OwnerExeOnlyBit4=$null;ExecuteOnlyProtected=$null}
            if($field -in @(1,2)){
                $ownerAddress=if($field -eq 1){0x39440}else{0x39490}
                $exe=Read-HxSecurityWord $context $ownerAddress;$bit=($exe -shr 4) -band 1
                $ls4.Owner='Zone'+$field;$ls4.OwnerExeOnlyBit4=$bit;$ls4.ExecuteOnlyProtected=($bit -eq 0)
            }
            if($CompareFirmware) {
                $elf=Join-Path $script:HxToolRoot 'demos/hx280025_attach_demo/Debug/hx280025_attach_demo.elf'
                $nm=Join-Path $tools.IdeRoot 'haawking-tools/compiler/Haawking-RISCV-LLVM/bin/llvm-nm.exe'
                $functionRanges=Get-HostFunctionRanges $elf $nm
                foreach($function in $functionRanges) {
                    $actual=Read-PrivateBytes $context $function.Address $function.Length $false
                    $same=$true;for($i=0;$i -lt $function.Length;$i++){if($actual[$i] -ne $function.Expected[$i]){$same=$false}}
                    $firmwareComparisons+=@{Function=$function.Name;Address=('0x{0:X8}' -f $function.Address);Length=$function.Length;MatchesHostDemoElf=$same}
                    [Array]::Clear($actual,0,$actual.Length)
                }
            }
            Test-HxHalt $context
        } catch {$failed=$true;$errorType=$_.Exception.GetType().FullName}
        finally {
            $clean=Stop-HxBackends $context
            $report=[ordered]@{HardwareAccess=$true;CaptureCliInvoked=$false;Failed=$failed;ErrorType=$errorType;LogsSuppressedFromStart=$true;
                PasswordRawValuesOrHashesSaved=$false;RangeAddress='0x007A0080';RangeBytes=128;RangeMdbMdwAgree=$rangeAgreement;ActiveZone2MdbMdwAgree=$zone2Agreement;
                Security=$context.Manifest.Security;Rows=$rows.ToArray();NonPasswordReads=$public.ToArray();Ls4Access=$ls4;FirmwareFunctionComparisons=$firmwareComparisons;
                CleanupComplete=$clean;Cleanup=$context.Manifest.CleanupDiagnostics;HaltBeforeExit=$context.HaltConfirmed;ResetProgramEraseSetPcResumeIssued=$false}
            Write-HxJson (Join-Path $Output 'comparison_result.json') $report
            foreach($bytes in @($targetBytes,$wordBytes,$zone2Bytes,$zone2Words)){if($null -ne $bytes){[Array]::Clear($bytes,0,$bytes.Length)}}
            foreach($zone in @('Zone1','Zone2')){if($expected.ContainsKey($zone)){for($i=0;$i -lt $expected[$zone].Length;$i++){$expected[$zone][$i]=''}}}
            $expected.Clear();$config.Passwords.Clear()
            foreach($function in $functionRanges){[Array]::Clear($function.Expected,0,$function.Expected.Length)}
        }
        [pscustomobject]@{Output=$Output;Failed=$failed;ErrorType=$errorType;RangeReadMethodsAgree=$rangeAgreement;RowsCompared=$rows.Count;CleanupComplete=$clean;HaltBeforeExit=$context.HaltConfirmed}|ConvertTo-Json
    } $OutputRoot ([bool]$CompareDemoFunctions)
} finally {$env:HAAWKING_IDE_ROOT=$oldIde;Remove-Module $module -Force}
