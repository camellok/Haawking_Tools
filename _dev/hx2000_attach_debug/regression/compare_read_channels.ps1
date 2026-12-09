[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[string]$IdeRoot='D:\Haawking-IDE-2.3.17',[switch]$RawRegisterProbe)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use a new diagnostic output directory.'}
if(@(Get-Process | Where-Object {$_.ProcessName -match 'openocd|gdb'}).Count){throw 'A debug backend is already running.'}
$null=New-Item -ItemType Directory -Path (Join-Path $OutputRoot 'logs')
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -Force -PassThru
$oldIde=$env:HAAWKING_IDE_ROOT;$env:HAAWKING_IDE_ROOT=$IdeRoot
try {
    & $module {
        param($Output,[bool]$ProbeRaw)
        function Save-HxCapture($Context){Write-HxJson (Join-Path $Context.Output 'security_state.json') $Context.Manifest}
        $config=Get-HxConfiguration (Join-Path $script:HxToolRoot 'configs/user/hx280025_board.cfg')
        if($config.Profile.TemplateId -ne 'hx280025_edd'){throw 'This diagnostic is limited to HX280025.'}
        $tools=Get-HxTools;$ports=Get-HxPorts
        $context=[pscustomobject]@{Output=$Output;Configuration=$config;Clock=[Diagnostics.Stopwatch]::StartNew();TimeoutSeconds=120;LastProgress=0L;LastUi=-1000L;LastTextUi=0L;UiUpdates=0;
            Stage='Read channel comparison';ReadBytes=0L;TotalBytes=0L;Backends=(New-Object 'System.Collections.Generic.List[object]');OpenOcd=$null;Gdb=$null;Connected=$false;
            GdbPort=$ports[0];TclPort=$ports[1];HaltConfirmed=$false;NextToken=0;SuppressBackendLogs=$true;RegisterRefreshRequired=$false;
            Manifest=[ordered]@{Security=[ordered]@{Method='SdkDcsmKeyRegisters';BackendLogsSuppressed=$true;Zones=(New-Object 'System.Collections.Generic.List[object]')}}}
        $reads=New-Object 'System.Collections.Generic.List[object]'
        $failed=$false;$errorType=$null;$errorMessage=$null;$clean=$false
        try {
            Set-HxStage $context 'Read channels: initialize owned backend (logs suppressed)'
            $args=@('-c','debug_level 2','-c',('set ATTACH_TRANSPORT '+$config.Transport),'-c',('set ATTACH_SPEED_KHZ '+$config.SpeedKHz))
            if($config.Serial -ne ''){$args+=@('-c',('set ATTACH_ADAPTER_SERIAL '+$config.Serial))}
            $args+=@('-f',$config.ConfigPath.Replace('\','/'),'-c',('gdb_port '+$context.GdbPort),'-c',('tcl_port '+$context.TclPort),'-c','init')
            $context.OpenOcd=Start-HxManagedProcess $context 'OpenOcd' $tools.OpenOcd $args
            do {Update-HxProcesses $context;if($context.OpenOcd.Process.HasExited){throw 'Owned backend exited.'};$ready=Get-HxServerListeners $context;if($ready.Gdb -and $ready.Tcl){break};Start-Sleep -Milliseconds 30}while($true)
            Set-HxProgress $context;Test-HxHalt $context;Invoke-HxSecurity $context
            foreach($command in @('reg pc force','reg sp force','reg dcsr force','reg mcause force','reg mepc force','reg mtval force',
                'riscv dmi_read 0x11','riscv dmi_read 0x16','riscv dmi_read 0x38')) {
                $reply=Invoke-HxMonitor $context $command
                $reads.Add([ordered]@{Mode='register';Command=$command;Success=$reply.Success;Console=$reply.Console})
            }
            if($ProbeRaw) {
                # Access Register: aarsize=32, transfer=1, write=0, postexec=0.
                # DMI COMMAND is a read request; no architectural register is written.
                foreach($number in @(0x7b1,0x1002,0x7b0,0x342,0x341,0x343,0x1001)) {
                    $command=('riscv dmi_write 0x17 0x{0:X8}' -f (0x00220000 -bor $number))
                    $reply=Invoke-HxMonitor $context $command
                    $reads.Add([ordered]@{Mode='raw-register';Command=$command;Success=$reply.Success;Console=$reply.Console})
                    if(-not $reply.Success){break}
                    $timer=[Diagnostics.Stopwatch]::StartNew()
                    do {
                        $status=Invoke-HxMonitor $context 'riscv dmi_read 0x16'
                        if(-not $status.Success -or $status.Console.Trim() -notmatch '^0x([0-9a-fA-F]+)$'){throw 'Cannot validate raw register read status.'}
                        $value=[Convert]::ToUInt32($Matches[1],16)
                        if(($value -band 0x1000) -eq 0){break}
                        if($timer.ElapsedMilliseconds -gt 2000){throw 'Raw register read busy timeout.'}
                        Start-Sleep -Milliseconds 10
                    }while($true)
                    $reads.Add([ordered]@{Mode='raw-register';Command='riscv dmi_read 0x16';Success=$status.Success;Console=$status.Console})
                    if(($value -band 0x700) -ne 0){break}
                    $reply=Invoke-HxMonitor $context 'riscv dmi_read 0x04'
                    $reads.Add([ordered]@{Mode='raw-register';Command=('data0 after read register 0x{0:X4}' -f $number);Success=$reply.Success;Console=$reply.Console})
                }
            }
            # Select a single method, preventing fallback to program-buffer execution.
            foreach($mode in @('sysbus','abstract')) {
                Set-HxStage $context ('Read channels: '+$mode)
                $select=Invoke-HxMonitor $context ('riscv set_mem_access '+$mode)
                $reads.Add([ordered]@{Mode=$mode;Command='select host read method';Success=$select.Success;Console=$select.Console})
                if(-not $select.Success){continue}
                foreach($command in @('mdw 0x00000000 8','mdw 0x00010320 12','mdw 0x00012000 4','mdw 0x00018000 4',
                    'mdw 0x00600244 6','mdw 0x000394A4 2','mdw 0x00038E48 1','mdw 0x00038E50 1')) {
                    $reply=Invoke-HxMonitor $context $command
                    $reads.Add([ordered]@{Mode=$mode;Command=$command;Success=$reply.Success;Console=$reply.Console})
                }
            }
            Test-HxHalt $context
        } catch {
            $failed=$true;$errorType=$_.Exception.GetType().FullName
            if($context.Stage -match '^Read channels: (sysbus|abstract)$'){$errorMessage=$_.Exception.Message}
        }
        finally {
            $clean=Stop-HxBackends $context
            Write-HxJson (Join-Path $Output 'read_channels.json') ([ordered]@{HardwareAccess=$true;CaptureCliInvoked=$false;Failed=$failed;ErrorType=$errorType;ReadStageError=$errorMessage;
                Security=$context.Manifest.Security;Reads=$reads.ToArray();CleanupComplete=$clean;Cleanup=$context.Manifest.CleanupDiagnostics;HaltBeforeExit=$context.HaltConfirmed;
                ProgramBufferSelected=$false;ResetProgramEraseSetPcResumeIssued=$false})
            $config.Passwords.Clear()
        }
        [pscustomobject]@{Output=$Output;Failed=$failed;ErrorType=$errorType;ReadCount=$reads.Count;CleanupComplete=$clean;HaltBeforeExit=$context.HaltConfirmed}|ConvertTo-Json
    } $OutputRoot ([bool]$RawRegisterProbe)
} finally {$env:HAAWKING_IDE_ROOT=$oldIde;Remove-Module $module -Force}
