[CmdletBinding()]
param([string]$OutputRoot,
      [string]$Config,
      # Historical name: RequireUnprotected selects a no-credentials test mode;
      # it does not establish that the physical target is unencrypted. Inspect
      # CR observations and the SecurityGate fields for the actual conclusion.
      [Alias('NoCredentials')][switch]$RequireUnprotected,
      [Alias('SkipElf')][switch]$NoFirmware,
      [switch]$AllowUnconfirmedReads,
      [switch]$PrepareOnly,
      [string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
if($AllowUnconfirmedReads -and (-not $RequireUnprotected -or -not $NoFirmware)){throw 'AllowUnconfirmedReads requires both RequireUnprotected and NoFirmware; target writes and ELF loading remain forbidden.'}
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
if(-not $PrepareOnly -and [string]::IsNullOrWhiteSpace($OutputRoot)){throw 'OutputRoot is required unless PrepareOnly is selected.'}
if(-not [string]::IsNullOrWhiteSpace($OutputRoot)){$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)}
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -Force -PassThru
$oldIde=$env:HAAWKING_IDE_ROOT
$env:HAAWKING_IDE_ROOT=$IdeRoot
try {
    $summary=& $module {
        param($Output,$Repo,$RequestedConfig,[bool]$UnprotectedOnly,[bool]$WithoutFirmware,[bool]$Prepare,[bool]$ReadUnconfirmed)
        # Reuse process transport and the audited credential delivery only.
        # This program deliberately never invokes Invoke-HxCapture.
        function Save-HxCapture($Context) {Write-HxJson (Join-Path $Context.Output 'security_state.json') $Context.Manifest}
        if([string]::IsNullOrWhiteSpace($RequestedConfig)) {
            $RequestedConfig=if($UnprotectedOnly){Join-Path $script:HxToolRoot 'configs/templates/hx280025/attach.cfg'}else{Join-Path $script:HxToolRoot 'configs/user/hx280025_board.cfg'}
        }
        $resolvedConfig=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RequestedConfig)
        if($UnprotectedOnly) {
            # Refuse every user cfg before reading it; no real password file is
            # opened or parsed in this mode, even if accidentally requested.
            $published=@('hx280025','hx2800137')|ForEach-Object{[IO.Path]::GetFullPath((Join-Path $script:HxToolRoot ('configs/templates/'+$_+'/attach.cfg')))}
            if(@($published|Where-Object{[string]::Equals($_,$resolvedConfig,[StringComparison]::OrdinalIgnoreCase)}).Count -ne 1){throw 'RequireUnprotected accepts only a published attach.cfg; no user credentials will be read.'}
        }
        $config=Get-HxConfiguration $resolvedConfig
        $credentialCount=$config.Passwords.Count
        if($UnprotectedOnly -and $config.Passwords.Count -ne 0){$config.Passwords.Clear();throw 'Unprotected mode cannot contain credentials.'}
        $tools=Get-HxTools
        $templateText=Get-Content -LiteralPath $config.ConfigPath -Raw
        $idMatch=[regex]::Match($templateText,'-expected-id\s+(0x[0-9a-fA-F]+)')
        if(-not $idMatch.Success){throw 'Published target ID was not found.'}
        $expectedId=$idMatch.Groups[1].Value
        $demoChip=if($config.Profile.TemplateId -eq 'hx2800137_ede'){'hx2800137'}else{'hx280025'}
        $elf=Join-Path $script:HxToolRoot ('demos/'+$demoChip+'_attach_demo/Debug/'+$demoChip+'_attach_demo.elf')
        $memoryStart=[long]$config.Profile.RamRegions[0].Start
        $memoryLength=48
        if(-not $WithoutFirmware) {
            # Read ELF symbols on the host only; never reuse 025 addresses for 137.
            $nm=Join-Path $tools.IdeRoot 'haawking-tools/compiler/Haawking-RISCV-LLVM/bin/llvm-nm.exe'
            if(-not(Test-Path -LiteralPath $elf) -or -not(Test-Path -LiteralPath $nm)){throw 'Host demo ELF or symbol reader is missing. Select NoFirmware for an unidentified target image.'}
            $symbols=@(& $nm --defined-only --format=posix $elf 2>$null)
            $counter=@($symbols|Where-Object{$_ -match '^g_demo_counter\s+[A-Za-z]\s+([0-9a-fA-F]+)(?:\s|$)'})
            if($counter.Count -ne 1 -or $counter[0] -notmatch '^g_demo_counter\s+[A-Za-z]\s+([0-9a-fA-F]+)(?:\s|$)'){throw 'Demo counter symbol was not found.'}
            $memoryStart=[Convert]::ToInt64($Matches[1],16)
        }
        $inRam=@($config.Profile.RamRegions|Where-Object{$memoryStart -ge $_.Start -and ($memoryStart+$memoryLength) -le $_.End})
        if($inRam.Count -ne 1){throw 'Diagnostic memory range is outside declared SRAM.'}
        if($Prepare) {
            $config.Passwords.Clear()
            return [pscustomobject]@{Prepared=$true;HardwareAccess=$false;BackendStarted=$false;Config=$config.ConfigPath;TemplateId=$config.Profile.TemplateId;Chip=$config.Profile.Chip;ExpectedId=$expectedId;RequireUnprotected=$UnprotectedOnly;NoFirmware=$WithoutFirmware;AllowUnconfirmedReads=$ReadUnconfirmed;CredentialCount=$credentialCount;MemoryStart=('0x{0:X8}' -f $memoryStart);MemoryBytes=$memoryLength;ElfLoaded=$false}
        }
        if(Test-Path -LiteralPath $Output){throw 'Use a new diagnostic output directory.'}
        $null=New-Item -ItemType Directory -Path (Join-Path $Output 'logs')
        $ports=Get-HxPorts
        $context=[pscustomobject]@{Output=$Output;Configuration=$config;Clock=[Diagnostics.Stopwatch]::StartNew();TimeoutSeconds=120;
            LastProgress=0L;LastUi=-1000L;LastTextUi=0L;UiUpdates=0;Stage='Direct PowerShell/GDB validation';ReadBytes=0L;TotalBytes=0L;
            Backends=(New-Object 'System.Collections.Generic.List[object]');OpenOcd=$null;Gdb=$null;Connected=$false;
            GdbPort=$ports[0];TclPort=$ports[1];HaltConfirmed=$false;NextToken=0;SuppressBackendLogs=$false;RegisterRefreshRequired=$false;
            Manifest=[ordered]@{Security=[ordered]@{Method='SdkDcsmKeyRegisters';BackendLogsSuppressed=$false;Zones=(New-Object 'System.Collections.Generic.List[object]')}}}
        $entries=New-Object 'System.Collections.Generic.List[object]'
        $clean=$false;$failed=$false;$errorType=$null;$ocdVersion=$null;$gdbVersion=$null;$accessNotConfirmed=$false;$ls0Access=$null
        $script:DirectKeyWrites=0
        $script:DirectUnprotectedOnly=$UnprotectedOnly
        $script:DirectOriginalMonitor=(Get-Command Invoke-HxMonitor).ScriptBlock
        function Invoke-HxMonitor($Context,[string]$Command) {
            $writes=[regex]::Matches($Command,'(?i)(?:^|;)\s*(?:mww|mwh|mwb|write_memory)\b').Count
            if($script:DirectUnprotectedOnly -and $writes -gt 0){throw 'All target writes are forbidden by RequireUnprotected.'}
            $script:DirectKeyWrites+=$writes
            return & $script:DirectOriginalMonitor $Context $Command
        }
        function Add-Native([string]$Stage,[string]$Command) {
            $reply=Invoke-HxMonitor $context $Command
            $entries.Add([ordered]@{Stage=$Stage;Interface='Tcl';Command=$Command;Success=$reply.Success;Console=$reply.Console})
        }
        function Add-Mi([string]$Stage,[string]$Command) {
            $reply=Invoke-HxMi $context $Command
            $entries.Add([ordered]@{Stage=$Stage;Interface='GdbMi';Command=$Command;Success=$reply.Success;Class=$reply.Class;Payload=$reply.Payload;Console=$reply.Console})
            if($reply.Success){Set-HxProgress $context}
            return $reply
        }
        function Read-GdbSet([string]$Stage) {
            $null=Add-Mi $Stage '-interpreter-exec console "info registers pc sp ra"'
            $null=Add-Mi $Stage '-data-evaluate-expression "$pc"'
            $null=Add-Mi $Stage '-data-evaluate-expression "$sp"'
            $null=Add-Mi $Stage ('-data-list-register-values x '+$script:pcIndex+' '+$script:spIndex)
            $null=Add-Mi $Stage ('-data-read-memory-bytes 0x{0:X8} {1}' -f $memoryStart,$memoryLength)
            $null=Add-Mi $Stage '-interpreter-exec console "monitor reg pc force"'
            $null=Add-Mi $Stage '-interpreter-exec console "monitor reg sp force"'
            $null=Add-Mi $Stage ('-data-list-register-values x '+$script:pcIndex+' '+$script:spIndex)
            $null=Add-Mi $Stage '-interpreter-exec console "maintenance flush register-cache"'
            $null=Add-Mi $Stage ('-data-list-register-values x '+$script:pcIndex+' '+$script:spIndex)
        }
        try {
            Set-HxStage $context 'Direct validation: start owned backend'
            $ocdVersion=Get-HxVersion $context 'OpenOcdVersion' $tools.OpenOcd
            $gdbVersion=Get-HxVersion $context 'GdbVersion' $tools.Gdb
            $args=@('-c','debug_level 2','-c',('set ATTACH_TRANSPORT '+$config.Transport),'-c',('set ATTACH_SPEED_KHZ '+$config.SpeedKHz))
            if($config.Serial -ne ''){$args+=@('-c',('set ATTACH_ADAPTER_SERIAL '+$config.Serial))}
            $args+=@('-f',$config.ConfigPath.Replace('\','/'),'-c',('gdb_port '+$context.GdbPort),'-c',('tcl_port '+$context.TclPort),'-c','init')
            $context.OpenOcd=Start-HxManagedProcess $context 'OpenOcd' $tools.OpenOcd $args
            do {
                Update-HxProcesses $context
                if($context.OpenOcd.Process.HasExited){throw 'Owned OpenOCD exited before ready.'}
                $listeners=Get-HxServerListeners $context
                if($listeners.Gdb -and $listeners.Tcl){break}
                Start-Sleep -Milliseconds 30
            }while($true)
            Set-HxProgress $context
            Add-Native 'AfterInitBeforeExplicitHalt' 'targets'
            Test-HxHalt $context
            Set-HxStage $context 'Direct validation: authenticate before GDB'
            try {Invoke-HxSecurity $context}
            catch {
                $zones=@($context.Manifest.Security.Zones.ToArray())
                $gateRejected=$zones.Count -eq 2 -and @($zones|Where-Object{$null -eq $_.AfterLatch -or $_.Attempted}).Count -eq 0 -and @($zones|Where-Object{$_.Status -eq 'Protected'}).Count -gt 0
                if(-not $ReadUnconfirmed -or -not $gateRejected -or $script:DirectKeyWrites -ne 0){throw}
                $accessNotConfirmed=$true
                Set-HxStage $context 'Direct validation: READ ONLY, security access NOT confirmed'
            }
            $nativeStage=if($accessNotConfirmed){'AccessNotConfirmedBeforeGdb'}else{'AuthenticatedBeforeGdb'}
            if($WithoutFirmware -and $config.Profile.TemplateId -eq 'hx2800137_ede') {
                foreach($zone in $config.Profile.Security.Zones){Add-Native $nativeStage ('mdw 0x{0:X8} 1' -f ($zone.Base+0x40))}
                Add-Native $nativeStage 'mdw 0x00219520 1'
                $ramStatReply=$entries[$entries.Count-1]
                if($ramStatReply.Success -and $ramStatReply.Console -match '(?i)0x00219520:\s*([0-9a-f]{8})') {
                    $ls0Field=[Convert]::ToUInt32($Matches[1],16) -band 3
                    $ls0Access=[ordered]@{Register='RAMSTAT1';Address='0x00219520';Scope='LS0 two-bit field only';FieldValue=$ls0Field;FullAccess=($ls0Field -eq 3);OtherRegionsNotInferred=$true}
                }
            }
            foreach($command in @('targets','reg pc force','reg sp force','reg ra force','reg mstatus force','reg misa force',('mdw 0x{0:X8} {1}' -f $memoryStart,($memoryLength/4)),'riscv dmi_read 0x10','riscv dmi_read 0x11','riscv dmi_read 0x16','riscv dmi_read 0x38')){Add-Native $nativeStage $command}
            Set-HxStage $context 'Direct validation: GDB without ELF'
            $context.Gdb=Start-HxManagedProcess $context 'Gdb' $tools.Gdb @('-nx','-q','--interpreter=mi2')
            foreach($command in @('-gdb-set pagination off','-gdb-set confirm off','-gdb-set auto-load off','-gdb-set remotetimeout 10','-gdb-set architecture riscv:rv32')){$null=Assert-HxMi $context $command}
            $null=Add-Mi 'Connection' ('-target-select remote 127.0.0.1:'+$context.GdbPort)
            $context.Connected=$true
            $namesReply=Assert-HxMi $context '-data-list-register-names'
            $names=Get-HxRegisterNames $namesReply.Payload
            $script:pcIndex=[Array]::IndexOf($names,'pc')
            $script:spIndex=[Array]::IndexOf($names,'sp')
            if($script:spIndex -lt 0){$script:spIndex=[Array]::IndexOf($names,'x2')}
            if($script:pcIndex -lt 0 -or $script:spIndex -lt 0){throw 'Expected PC/SP names not exposed.'}
            Read-GdbSet 'WithoutElf'
            $null=Add-Mi 'WithoutElfCsrs' '-interpreter-exec console "info registers mstatus misa"'
            if(-not $WithoutFirmware) {
            Set-HxStage $context 'Direct validation: load host symbols only'
            $elfMi=$elf.Replace('\','/').Replace('"','\"')
            $null=Add-Mi 'SymbolsOnly' ('-file-symbol-file "'+$elfMi+'"')
            Read-GdbSet 'WithElf'
            foreach($name in @('g_demo_counter','g_demo_sample_ptr','g_demo_status','g_demo_samples')) {
                $null=Add-Mi 'WithElfVariables' ('-data-evaluate-expression "&'+$name+'"')
                $null=Add-Mi 'WithElfVariables' ('-data-evaluate-expression "'+$name+'"')
            }
            }
            foreach($command in @('reg pc force','reg sp force',('mdw 0x{0:X8} {1}' -f $memoryStart,($memoryLength/4)),'targets')){Add-Native 'AfterGdbRead' $command}
            Test-HxHalt $context
        } catch {$failed=$true;$errorType=$_.Exception.GetType().FullName}
        finally {
            $clean=Stop-HxBackends $context
            $config.Passwords.Clear()
            $failureReason=if($failed -and $UnprotectedOnly -and @($context.Manifest.Security.Zones|Where-Object{$_.Status -eq 'Protected'}).Count -gt 0){'Protection remains after permitted read initialization; RequireUnprotected forbids all KEY writes.'}elseif($failed){'Direct validation failed; inspect non-secret stage and response evidence.'}else{$null}
            $report=[ordered]@{HardwareAccess=$true;CaptureCliInvoked=$false;ResetProgramEraseResumeIssued=$false;
                Chip=$config.Profile.Chip;TemplateId=$config.Profile.TemplateId;ExpectedId=$expectedId;RequireUnprotected=$UnprotectedOnly;NoFirmware=$WithoutFirmware;
                AllowUnconfirmedReads=$ReadUnconfirmed;AccessNotConfirmed=$accessNotConfirmed;SecurityGateNotSatisfied=$accessNotConfirmed;SecurityGateSatisfied=(-not $accessNotConfirmed -and -not $failed);
                CredentialsLoaded=($credentialCount -gt 0);KeyWritesIssued=$script:DirectKeyWrites;KeyWriteAttempted=($script:DirectKeyWrites -gt 0);
                ApplicationStateValidationApplicable=(-not $WithoutFirmware);UninitializedSramMayBeZero=$WithoutFirmware;
                Ls0AccessStatus=$ls0Access;
                MemoryStart=$memoryStart;MemoryBytes=$memoryLength;
                Failed=$failed;ErrorType=$errorType;FailureReason=$failureReason;CleanupComplete=$clean;HaltBeforeExit=$context.HaltConfirmed;
                OpenOcdVersion=$ocdVersion;GdbVersion=$gdbVersion;Security=$context.Manifest.Security;Cleanup=$context.Manifest.CleanupDiagnostics;
                Entries=$entries.ToArray()}
            Write-HxJson (Join-Path $Output 'direct_gdb_result.json') $report
        }
        return [pscustomobject]@{Output=$Output;Failed=$failed;ErrorType=$errorType;AccessNotConfirmed=$accessNotConfirmed;NoFirmware=$WithoutFirmware;KeyWritesIssued=$script:DirectKeyWrites;CleanupComplete=$clean;Entries=$entries.Count;HaltBeforeExit=$context.HaltConfirmed}
    } $OutputRoot $repo $Config ([bool]$RequireUnprotected) ([bool]$NoFirmware) ([bool]$PrepareOnly) ([bool]$AllowUnconfirmedReads)
    $summary|ConvertTo-Json
} finally {$env:HAAWKING_IDE_ROOT=$oldIde;Remove-Module $module -Force}
