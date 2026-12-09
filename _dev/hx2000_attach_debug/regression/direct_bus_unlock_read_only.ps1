[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[string]$IdeRoot='D:\Haawking-IDE-2.3.17',[switch]$ObserveLed,[switch]$WithGdb,[switch]$ObserveUnlock,[switch]$UseArmedKeysOnly,[switch]$ObserveAuthStages)
# Skip vendor chain initialization; use verified DMI halt request. Development only.
$ErrorActionPreference='Stop'
if(@(Get-Process | Where-Object {$_.ProcessName -match 'openocd|gdb'}).Count){throw 'Existing debugger detected; leave it untouched.'}
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Choose a new output directory.'}
$null=New-Item -ItemType Directory -Path $OutputRoot
$records=New-Object 'System.Collections.Generic.List[object]'
$security=New-Object 'System.Collections.Generic.List[object]'
$ramBlocks=New-Object 'System.Collections.Generic.List[object]'
$ramReadBytes=0L
$script:UseRawBus=$false;$script:AuthenticatedBeforeHalt=$false
function Authenticate-Private([bool]$RawBus=$false) {
    $script:UseRawBus=$RawBus
    $script:phase='authentication';Write-Host 'Standalone PowerShell: authenticate (private output suppressed)'
    $zones=@(@{Name='ZONE1';Base=0x39400L;Otp=0x7a0000L},@{Name='ZONE2';Base=0x39450L;Otp=0x7a0400L})
    foreach($z in $zones){$z.Before=Read-Word ($z.Base+0x30)}
    if($RawBus){Wait-LedObservation 'after_dcsm_status_before_keys'}
    if($RawBus -and $UseArmedKeysOnly){
        # Boot has already latched the active password row. Do not re-read OTP/ZSB.
        # Preflight both zones before writing any configured KEY; never auto-fallback.
        foreach($z in $zones){
            if(($z.Before -band 0x60) -eq 0x60){continue}
            if(($z.Before -band 0x40) -eq 0){throw 'Zone is not armed; KEY-only experiment stopped without OTP reads.'}
            for($i=0;$i -lt 4;$i++){if(-not $keys.ContainsKey(('ATTACH_'+$z.Name+'_KEY'+$i))){throw 'Missing configured zone credential.'}}
        }
        foreach($z in $zones){
            if(($z.Before -band 0x60) -ne 0x60){
                $commands=for($i=0;$i -lt 4;$i++){'hx_write_bus_word 0x{0:X8} 0x{1}' -f ($z.Base+0x20+4*$i),$keys[('ATTACH_'+$z.Name+'_KEY'+$i)]}
                $r=Invoke-Control ($commands -join '; ') $true
                if(-not $r.Success){throw 'KEY-only bus authentication write failed.'}
            }
            $after=Read-Word ($z.Base+0x30)
            $security.Add([ordered]@{Zone=$z.Name;Before=('0x{0:X8}' -f $z.Before);After=('0x{0:X8}' -f $after);Method='AlreadyArmedKeyOnly';OtpReadsIssued=$false})
            if(($after -band 0x60) -ne 0x60){throw 'KEY-only authentication rejected; no retry.'}
        }
        $keys.Clear();$commands=$null;$value=$null;$script:UseRawBus=$false
        return
    }
    if(@($zones | Where-Object {($_.Before -band 0x60) -ne 0x60}).Count) {
        foreach($z in $zones){foreach($off in @(0,8,0x10)){$null=Read-Word ($z.Otp+$off)}}
        foreach($z in $zones){foreach($off in @(0x20,0x28,0x18,0x1c,0x38,0x3c)){$null=Read-Word ($z.Otp+$off)}}
        foreach($z in $zones){$link=Read-Word $z.Base;$z.Zsb=$z.Otp+0x40;for($bit=28;$bit -ge 0;$bit--){if(($link -band (1L -shl $bit)) -eq 0){$z.Zsb=$z.Otp+($bit+3)*0x20;break}}}
        # Cross-zone configuration reads, then cross-zone password latch reads.
        foreach($offsets in @(@(0,4,8,12),@(0x10,0x14,0x18,0x1c))){foreach($z in $zones){foreach($off in $offsets){$null=Read-Word ($z.Zsb+$off)}}}
        foreach($z in $zones){
            if(((Read-Word ($z.Base+0x30)) -band 0x60) -eq 0x60){continue}
            for($i=0;$i -lt 4;$i++){if(-not $keys.ContainsKey(('ATTACH_'+$z.Name+'_KEY'+$i))){throw 'Missing configured zone credential.'}}
        }
        foreach($z in $zones){
            if(((Read-Word ($z.Base+0x30)) -band 0x60) -eq 0x60){continue}
            $writeVerb=if($RawBus){'hx_write_bus_word'}else{'mww'}
            $commands=for($i=0;$i -lt 4;$i++){'{0} 0x{1:X8} 0x{2}' -f $writeVerb,($z.Base+0x20+4*$i),$keys[('ATTACH_'+$z.Name+'_KEY'+$i)]}
            $r=Invoke-Control ($commands -join '; ') $true
            if(-not $r.Success -or ((Read-Word ($z.Base+0x30)) -band 0x60) -ne 0x60){throw 'Authentication failed; no retry.'}
        }
    }
    foreach($z in $zones){$security.Add([ordered]@{Zone=$z.Name;Before=('0x{0:X8}' -f $z.Before);After=('0x{0:X8}' -f (Read-Word ($z.Base+0x30)))})}
    $keys.Clear();$commands=$null;$value=$null
    $script:UseRawBus=$false
}
function Read-PreExamine([string]$Label='raw before target examine') {
    $script:phase=$Label
    $helperPath=Join-Path $PSScriptRoot 'read_dmi_before_examine.tcl'
    $helper=[IO.File]::ReadAllText($helperPath)
    $boundary=$helper.IndexOf('# The public template')
    if($boundary -lt 1){throw 'Raw helper boundary missing.'}
    $r=Invoke-Control $helper.Substring(0,$boundary)
    if(-not $r.Success){throw 'Cannot define raw DMI helpers.'}
    # Standard DAP_SWJ_Sequence: eight TMS-high clocks synchronize the TAP only.
    # Send directly, bypassing vendor JTAG_TLR_RESET queue's extra target-halt frame.
    $r=Invoke-Control 'cmsis-dap cmd 0x12 0x08 0xFF'
    if(-not $r.Success){throw 'TAP state synchronization failed.'}
    $r=Invoke-Control 'irscan riscv.cpu 0x01; format 0x%08x [expr "0x[drscan riscv.cpu 32 0]"]'
    if(-not $r.Success -or $r.Console.Trim() -ne '0x00035c03'){throw 'Direct IDCODE verification failed; no reset fallback.'}
    $r=Invoke-Control 'irscan riscv.cpu 0x10; format 0x%08x [expr "0x[drscan riscv.cpu 32 0]"]'
    if(-not $r.Success -or $r.Console.Trim() -notmatch '^0x([0-9a-fA-F]+)$'){throw 'Invalid DTMCS response.'}
    if((([Convert]::ToUInt32($Matches[1],16) -shr 4) -band 0x3f) -ne 7){throw 'Unexpected DMI width.'}
    $r=Invoke-Control 'format 0x%08x [hx_read_dmi 0x10]'
    if(-not $r.Success -or $r.Console.Trim() -notmatch '^0x([0-9a-fA-F]+)$'){throw 'Invalid raw DMCONTROL response.'}
    $control=[Convert]::ToUInt32($Matches[1],16)
    $r=Invoke-Control 'format 0x%08x [hx_read_dmi 0x11]'
    if(-not $r.Success -or $r.Console.Trim() -notmatch '^0x([0-9a-fA-F]+)$'){throw 'Invalid raw DMSTATUS response.'}
    $status=[Convert]::ToUInt32($Matches[1],16)
    if($Label -eq 'raw before target examine'){Wait-LedObservation 'after_tap_sync_before_dmi_halt'}
    if(($control -band 1) -eq 0){
        if($control -ne 0){throw 'Unexpected inactive DM control; stop.'}
    }
    if(-not $script:AuthenticatedBeforeHalt){
        # Clear any stale haltreq while authenticating; this is not a resume request.
        $r=Invoke-Control 'hx_dmi_scan 2 0x10 0x00000001';if(-not $r.Success){throw 'Cannot select active hart0.'}
        Wait-LedObservation 'after_dm_activation_before_sba'
        $r=Invoke-Control ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'raw_sba_helpers.tcl')))
        if(-not $r.Success){throw 'Cannot define raw system bus helpers.'}
        $r=Invoke-Control 'format 0x%08x [hx_read_dmi 0x38]'
        if(-not $r.Success){throw 'Cannot query system bus capabilities.'}
        Authenticate-Private $true
        $script:AuthenticatedBeforeHalt=$true
        $script:phase='raw authenticated before halt'
        $null=Invoke-Control 'format 0x%08x [hx_read_dmi 0x11]'
        Wait-LedObservation 'after_raw_bus_auth_before_halt'
        $script:phase='raw standard halt after authentication'
    }
    # Hart0: dmactive and haltreq only; no reset or resumereq bits, no PC write.
    $r=Invoke-Control 'hx_dmi_scan 2 0x10 0x80000001';if(-not $r.Success){throw 'Standard DMI halt request failed.'}
    $haltWait=[Diagnostics.Stopwatch]::StartNew()
    do {
        $r=Invoke-Control 'format 0x%08x [hx_read_dmi 0x11]'
        if(-not $r.Success -or $r.Console.Trim() -notmatch '^0x([0-9a-fA-F]+)$'){throw 'Invalid DMI halt status.'}
        $status=[Convert]::ToUInt32($Matches[1],16)
        if(($status -band 0x380) -eq 0x380){break}
        if($haltWait.ElapsedMilliseconds -gt 2000){throw 'Hart not confirmed halted/authenticated.'}
        Start-Sleep -Milliseconds 10
    }while($true)
    foreach($number in @(0x7b1,0x1002,0x1001,0x7b0,0x300,0x305,0x341,0x342,0x343)) {
        $r=Invoke-Control ('format 0x%08x [hx_read_register 0x{0:X4}]' -f $number)
        if(-not $r.Success){throw 'Pre-examine raw register read failed.'}
    }
}
function Wait-LedObservation([string]$Checkpoint) {
    $authCheckpoint=$Checkpoint -in @('after_tap_sync_before_dmi_halt','after_dm_activation_before_sba','after_dcsm_status_before_keys','after_raw_bus_auth_before_halt')
    if(-not $ObserveLed -and -not($ObserveUnlock -and $Checkpoint -eq 'after_raw_bus_auth_before_halt') -and -not($ObserveAuthStages -and $authCheckpoint)){return}
    $marker=Join-Path $OutputRoot ('observe_'+$Checkpoint+'.json')
    [ordered]@{Checkpoint=$Checkpoint;WaitingForUser=$true} | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding UTF8
    $release=Join-Path $OutputRoot ('continue_'+$Checkpoint+'.txt')
    Write-Host ('LED_OBSERVATION_WAIT: '+$Checkpoint)
    $wait=[Diagnostics.Stopwatch]::StartNew();$nextNotice=10000
    while(-not(Test-Path -LiteralPath $release)) {
        if(Test-Path -LiteralPath (Join-Path $OutputRoot 'stop_observation.txt')){throw 'Observation ended before the next hardware operation.'}
        if($process.HasExited){throw 'Owned backend exited while awaiting LED observation.'}
        if($wait.ElapsedMilliseconds -gt 300000){throw 'LED observation wait timed out.'}
        if($wait.ElapsedMilliseconds -ge $nextNotice){Write-Host ('Still waiting for LED observation: '+$Checkpoint);$nextNotice+=10000}
        Start-Sleep -Milliseconds 200
    }
}
$keys=@{};$client=$null;$process=$null;$failed=$false;$errorType=$null;$finalHalt=$false;$clean=$false;$stepIssued=$false;$resumeIssued=$false
function Invoke-Control([string]$Command,[bool]$Private=$false) {
    $request='set ps_rc [catch {capture {'+$Command+'}} ps_reply]; format "%d\n%s" $ps_rc $ps_reply'
    $bytes=[Text.Encoding]::ASCII.GetBytes($request+[char]26);$stream=$client.GetStream();$stream.Write($bytes,0,$bytes.Length)
    $reply=New-Object Text.StringBuilder;$buffer=New-Object byte[] 4096
    do {$count=$stream.Read($buffer,0,$buffer.Length);if($count -eq 0){throw 'Control socket closed.'};$null=$reply.Append([Text.Encoding]::UTF8.GetString($buffer,0,$count));if($reply.Length -gt 65536){throw 'Oversized response.'}}while($reply.ToString().IndexOf([char]26) -lt 0)
    $match=[regex]::Match($reply.ToString().TrimEnd([char]26).Replace("`r",''),'^(-?\d+)\n(.*)$',[Text.RegularExpressions.RegexOptions]::Singleline)
    if(-not $match.Success){throw 'Malformed response.'}
    $result=[pscustomobject]@{Success=($match.Groups[1].Value -eq '0');Console=$match.Groups[2].Value}
    if(-not $Private){$records.Add([ordered]@{Stage=$script:phase;Command=$Command;Success=$result.Success;Console=$result.Console})}
    return $result
}
function Read-Word([long]$Address) {
    if($script:UseRawBus){
        $r=Invoke-Control ('format 0x%08x [hx_read_bus_word 0x{0:X8}]' -f $Address) $true
        if(-not $r.Success -or $r.Console.Trim() -notmatch '^0x([0-9a-fA-F]{8})$'){throw 'Private raw bus read failed.'}
        return [Convert]::ToInt64($Matches[1],16)
    }
    $r=Invoke-Control ('mdw 0x{0:X8} 1' -f $Address) $true
    $pattern='(?im)^\s*0x'+('{0:x8}' -f $Address)+':\s*([0-9a-f]{8})\s*$'
    if(-not $r.Success -or $r.Console -notmatch $pattern){throw 'Private word read failed.'}
    return [Convert]::ToInt64($Matches[1],16)
}
function Read-State([string]$Label) {
    $script:phase=$Label;Write-Host ('Standalone PowerShell: '+$Label)
    foreach($cmd in @('targets','reg pc force','reg sp force','reg ra force','reg dcsr force',
        'mdw 0x00039430 1','mdw 0x00039480 1','mdw 0x00038E50 1','riscv dmi_read 0x10','riscv dmi_read 0x11')){$null=Invoke-Control $cmd}
    foreach($number in @(0x300,0x305,0x341,0x342,0x343)) {
        # Debug COMMAND requests a CSR read: transfer=1, write/postexec=0.
        $cmd='riscv dmi_write 0x17 0x{0:X8}' -f (0x00220000 -bor $number)
        $r=Invoke-Control $cmd;if(-not $r.Success){throw 'CSR read request failed.'}
        $timer=[Diagnostics.Stopwatch]::StartNew()
        do {
            $r=Invoke-Control 'riscv dmi_read 0x16'
            if(-not $r.Success -or $r.Console.Trim() -notmatch '^0x([0-9a-fA-F]+)$'){throw 'Cannot validate CSR read status.'}
            $status=[Convert]::ToUInt32($Matches[1],16)
            if(($status -band 0x1000) -eq 0){break}
            if($timer.ElapsedMilliseconds -gt 2000){throw 'CSR read busy timeout.'}
            Start-Sleep -Milliseconds 10
        }while($true)
        if(($status -band 0x700) -ne 0){throw 'CSR abstract command error.'}
        $r=Invoke-Control 'riscv dmi_read 0x04';if(-not $r.Success){throw 'CSR DATA0 read failed.'}
        $records.Add([ordered]@{Stage=$script:phase;CsrNumber=('0x{0:X3}' -f $number);Value=$r.Console.Trim();AbstractStatus=('0x{0:X8}' -f $status)})
    }
}
function Read-SramSnapshot {
    $script:phase='read SRAM';$null=New-Item -ItemType Directory -Path (Join-Path $OutputRoot 'memory')
    foreach($range in @(@{Start=0L;End=0x1000L},@{Start=0x10000L;End=0x18000L},@{Start=0x18000L;End=0x1a000L})) {
        for($address=$range.Start;$address -lt $range.End;$address+=1024) {
            $length=[int][Math]::Min(1024,$range.End-$address)
            $r=Invoke-Control ('mdw 0x{0:X8} {1}' -f $address,($length/4)) $true
            if(-not $r.Success){throw 'SRAM read failed.'}
            $bytes=New-Object 'System.Collections.Generic.List[byte]';$cursor=$address
            foreach($line in ($r.Console -split '[\r\n]+')) {
                if(-not $line.Trim()){continue}
                if($line -notmatch '^\s*0x([0-9a-fA-F]{8}):\s*(.*)$'){throw 'Invalid SRAM response format.'}
                if([Convert]::ToInt64($Matches[1],16) -ne $cursor){throw 'Invalid SRAM response address.'}
                foreach($word in ($Matches[2].Trim() -split '\s+')) {
                    if($word -notmatch '^[0-9a-fA-F]{8}$'){throw 'Invalid SRAM response word.'}
                    $value=[Convert]::ToUInt32($word,16)
                    foreach($byte in [BitConverter]::GetBytes($value)){$bytes.Add($byte);$cursor++}
                }
            }
            if($bytes.Count -ne $length){throw 'SRAM block length mismatch.'}
            $file='memory/ram_{0:X8}.bin' -f $address;$path=Join-Path $OutputRoot $file
            [IO.File]::WriteAllBytes($path,$bytes.ToArray())
            $nonzero=0;foreach($byte in $bytes){if($byte -ne 0){$nonzero++}}
            $ramBlocks.Add([ordered]@{Start=('0x{0:X8}' -f $address);Length=$length;File=$file;Sha256=(Get-FileHash -LiteralPath $path).Hash;NonzeroBytes=$nonzero})
            $script:ramReadBytes+=$length
            Write-Host ('Standalone read only: SRAM {0}/45056 bytes' -f $script:ramReadBytes)
        }
    }
    Read-State 'after SRAM snapshot'
}
try {
    # Parse only local credential data; never execute the local cfg as Tcl.
    foreach($line in [IO.File]::ReadAllLines((Join-Path $repo 'tools/hx2000_attach_debug/configs/user/hx280025_board.cfg'))) {
        if($line -match '^\s*set\s+(ATTACH_ZONE[12]_KEY[0-3])\s+(.+?)\s*$') {
            $name=$Matches[1];$value=($Matches[2] -split '\s+#',2)[0].Trim().Trim([char[]]@('{','}','"',"'"))
            if($value -notmatch '^(?:0x)?([0-9a-fA-F]{8})$'){throw 'Invalid private credential syntax.'}
            if($keys.ContainsKey($name)){throw 'Duplicate private credential field.'};$keys[$name]=$Matches[1]
        }
    }
    $listener=New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
    $listener=New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,0);$listener.Start();$gdbPort=$listener.LocalEndpoint.Port;$listener.Stop()
    if($gdbPort -eq $port){throw 'Port allocation collision.'}
    $exe=Join-Path $IdeRoot 'haawking-tools/openocd/bin/openocd.exe'
    $template=Join-Path $repo 'tools/hx2000_attach_debug/configs/templates/hx280025/attach.cfg'
    $publicText=[IO.File]::ReadAllText($template)
    $create='target create riscv.cpu riscv -chain-position riscv.cpu -coreid 0'
    if(([regex]::Matches($publicText,[regex]::Escape($create))).Count -ne 1){throw 'Public template target declaration changed.'}
    $deferred=Join-Path $OutputRoot 'deferred_public_template.cfg'
    [IO.File]::WriteAllText($deferred,$publicText.Replace($create,$create+' -defer-examine'),(New-Object Text.UTF8Encoding($false)))
    # jtag init invokes adapter_init, then the hook. Empty hook prevents chain scans.
    # Vendor adapter setup may still emit firmware-specific protocol setup/pin commands.
    $gdbSetting=if($WithGdb){'gdb_port '+$gdbPort}else{'gdb_port disabled'}
    $nativeArgs=@('-c','noinit','-f',$deferred,'-c',$gdbSetting,'-c',('tcl_port '+$port),'-c','riscv set_command_timeout_sec 3',
        '-c','proc jtag_init {} {}','-c','jtag init')
    $start=New-Object Diagnostics.ProcessStartInfo;$start.FileName=$exe
    $start.Arguments=(@($nativeArgs | ForEach-Object {'"'+$_+'"'}) -join ' ')
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process;$process.StartInfo=$start;$null=$process.Start()
    # Backend output is kept private in memory, including delayed credential echoes.
    $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do {
        if($process.HasExited){throw 'Owned OpenOCD exited during startup.'}
        $client=New-Object Net.Sockets.TcpClient
        try {$client.Connect('127.0.0.1',$port)}catch{$client.Close();$client=$null;Start-Sleep -Milliseconds 50}
        if($timer.ElapsedMilliseconds -gt 20000){throw 'Startup timed out.'}
    }while($null -eq $client)
    $client.ReceiveTimeout=12000;$client.SendTimeout=2000
    $script:phase='deferred init without vendor chain scan'
    $r=Invoke-Control 'init';if(-not $r.Success){throw 'Deferred initialization failed.'}
    $r=Invoke-Control 'poll off';if(-not $r.Success){throw 'Cannot disable host polling.'}
    $r=Invoke-Control 'riscv.cpu was_examined'
    if(-not $r.Success -or $r.Console.Trim() -ne '0'){throw 'Unexpected target examine before observation.'}
    Wait-LedObservation 'after_init_without_chain_scan'
    Read-PreExamine
    Wait-LedObservation 'after_standard_dmi_halt'
    $script:phase='target examine'
    $r=Invoke-Control 'riscv.cpu arp_examine';if(-not $r.Success){throw 'Target examine failed.'}
    $script:phase='initial halt';$r=Invoke-Control 'halt';if(-not $r.Success){throw 'Initial halt failed.'}
    Read-State 'after initial standard halt'
    if(-not $script:AuthenticatedBeforeHalt){Authenticate-Private}
    Read-State 'after authentication'
    Read-PreExamine 'raw after authentication'
    Read-SramSnapshot
    if($WithGdb){
        $script:phase='independent GDB comparison'
        $gdb=Join-Path $IdeRoot 'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe'
        $commandFile=Join-Path $OutputRoot 'gdb_read_only.txt'
        @('set pagination off','set confirm off','set remotetimeout 5',('target remote 127.0.0.1:'+$gdbPort),
            'info registers pc sp ra mstatus','if $pc >= 0x600000 && $pc < 0x63ffe0','x/8wx $pc','x/8i $pc','end',
            'monitor targets','disconnect','quit') | Set-Content -LiteralPath $commandFile -Encoding ASCII
        $gdbInfo=New-Object Diagnostics.ProcessStartInfo;$gdbInfo.FileName=$gdb
        $gdbInfo.Arguments='-nx -nh -q -batch -x "'+$commandFile+'"'
        $gdbInfo.UseShellExecute=$false;$gdbInfo.CreateNoWindow=$true;$gdbInfo.RedirectStandardOutput=$true;$gdbInfo.RedirectStandardError=$true
        $gdbProcess=New-Object Diagnostics.Process;$gdbProcess.StartInfo=$gdbInfo
        try {
            $null=$gdbProcess.Start();$go=$gdbProcess.StandardOutput.ReadToEndAsync();$ge=$gdbProcess.StandardError.ReadToEndAsync()
            if(-not $gdbProcess.WaitForExit(15000)){$gdbProcess.Kill();$gdbProcess.WaitForExit();throw 'Independent GDB timed out.'}
            $gdbText=$go.GetAwaiter().GetResult()+$ge.GetAwaiter().GetResult()
            $gdbText | Set-Content (Join-Path $OutputRoot 'gdb_read_only.log') -Encoding UTF8
            $records.Add([ordered]@{Stage=$script:phase;GdbExitCode=$gdbProcess.ExitCode;Log='gdb_read_only.log'})
            if($gdbProcess.ExitCode -ne 0){throw 'Independent GDB read failed.'}
        }finally{if($gdbProcess.Id -and -not $gdbProcess.HasExited){$gdbProcess.Kill();$gdbProcess.WaitForExit()};$gdbProcess.Dispose()}
    }
} catch {$failed=$true;$errorType=$_.Exception.GetType().FullName}
finally {
    $script:phase='cleanup'
    if($null -ne $client -and $client.Connected){
        # Halt only after a successful target examine; never initialize on error.
        try {$r=Invoke-Control 'riscv.cpu was_examined';if($r.Success -and $r.Console.Trim() -eq '1'){$null=Invoke-Control 'halt';$r=Invoke-Control 'targets';$finalHalt=$r.Success -and $r.Console -match '\briscv.cpu\b[^\r\n]*\bhalted\s*'}}catch{}
        try {$null=Invoke-Control 'shutdown'}catch{}
        $client.Close()
    }
    if($null -ne $process){
        if(-not $process.HasExited -and -not $process.WaitForExit(5000)){$process.Kill();$process.WaitForExit()}
        $clean=$process.HasExited;$backendExit=$process.ExitCode
        $discard=$stdout.GetAwaiter().GetResult();$discard=$null;$discard=$stderr.GetAwaiter().GetResult();$discard=$null
        $process.Dispose()
    }
    $keys.Clear();$commands=$null;$value=$null
    $report=[ordered]@{Failed=$failed;ErrorType=$errorType;IndependentPowerShell=$true;CaptureCodeImported=$false;GdbRequested=[bool]$WithGdb;ElfUsed=$false;VendorChainScanSkipped=$true;
        StepIssued=$stepIssued;ResumeIssued=$resumeIssued;SystemResetProgramEraseSetPcIssued=$false;TapStateSynchronizationClocksIssued=$true;Security=$security.ToArray();
        Reads=$records.ToArray();RamReadBytes=$ramReadBytes;RamBlocks=$ramBlocks.ToArray();FinalHaltConfirmed=$finalHalt;CleanupComplete=$clean;BackendExitCode=$backendExit;BackendLogsSaved=$false}
    $report | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $OutputRoot 'direct_bus_result.json') -Encoding UTF8
}
[pscustomobject]@{Output=$OutputRoot;Failed=$failed;StepIssued=$stepIssued;ResumeIssued=$resumeIssued;FinalHaltConfirmed=$finalHalt;CleanupComplete=$clean}|ConvertTo-Json
