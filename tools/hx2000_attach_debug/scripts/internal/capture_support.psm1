Set-StrictMode -Version 2
$script:HxToolRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$script:HxProcessFactory = $null
. (Join-Path $PSScriptRoot 'config_support.ps1')
. (Join-Path $PSScriptRoot 'process_support.ps1')
. (Join-Path $PSScriptRoot 'startup_support.ps1')

function Save-HxCapture($Context) {
    $Context.Manifest.Stage = $Context.Stage
    $Context.Manifest.ReadRamBytes = $Context.ReadBytes
    $Context.Manifest.StatusUpdates = $Context.UiUpdates
    Write-HxJson (Join-Path $Context.Output 'registers.json') $Context.Registers
    Write-HxJson (Join-Path $Context.Output 'manifest.json') $Context.Manifest
}

function Get-HxServerListeners($Context) {
    # Passive OS table lookup: never connect to GDB merely to probe readiness.
    # A GDB connection can trigger the target's gdb-attach/halt event.
    $gdb = $false; $tcl = $false
    foreach ($endpoint in [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()) {
        if (-not $endpoint.Address.Equals([Net.IPAddress]::Loopback)) { continue }
        if ($endpoint.Port -eq $Context.GdbPort) { $gdb = $true }
        if ($endpoint.Port -eq $Context.TclPort) { $tcl = $true }
    }
    return [pscustomobject]@{ Gdb=$gdb; Tcl=$tcl }
}

function Read-HxRegister($Context, [string]$Name, [string[]]$Aliases, [object]$CsrNumber = $null) {
    $entry = [ordered]@{ Name=$Name; Status='Missing'; Value=$null; Hex=$null; Error=$null; GdbName=$null; GdbNumber=$null }
    if ($null -ne $CsrNumber) { $entry.Number = [int]$CsrNumber }
    $index = -1
    foreach ($alias in $Aliases) {
        for ($i = 0; $i -lt $Context.RegisterNames.Count; $i++) {
            if ($Context.RegisterNames[$i] -ceq $alias) { $index = $i; break }
        }
        if ($index -ge 0) { break }
    }
    if ($index -lt 0) { $entry.Error = 'RegisterNotExposed' }
    else {
        $entry.GdbName = $Context.RegisterNames[$index]
        $entry.GdbNumber = $index
        $reply = Invoke-HxMi $Context ('-data-list-register-values x ' + $index)
        $value = Get-HxMiString $reply.Payload 'value'
        if ($reply.Success -and $value -match '^0[xX]([0-9a-fA-F]{1,8})$') {
            $entry.Status = 'Read'
            $entry.Value = [Convert]::ToUInt64($Matches[1], 16)
            $entry.Hex = '0x{0:X8}' -f $entry.Value
        } else {
            $entry.Error = if ($reply.Success) { 'ValueUnavailable: ' + $value } else { Get-HxMiString $reply.Payload 'msg' }
        }
    }
    Set-HxProgress $Context # A bounded register item was completed (including a recorded failure).
    return $entry
}

function Read-HxMemory($Context) {
    foreach ($region in $Context.Configuration.Profile.RamRegions) {
        for ($start = [long]$region.Start; $start -lt [long]$region.End; $start += 1024) {
            $length = [int][Math]::Min(1024, [long]$region.End - $start)
            $record = [ordered]@{ Region=$region.Name; Start=$start; End=($start + $length); Length=$length;
                Status='Missing'; File=$null; Sha256=$null; Error=$null }
            $reply = Invoke-HxMi $Context ('-data-read-memory-bytes 0x{0:X8} {1}' -f $start, $length)
            if ($reply.Success) {
                $chunks = [regex]::Matches($reply.Payload, '\{begin="(0x[0-9a-fA-F]+)",offset="(?:0x[0-9a-fA-F]+|[0-9]+)",end="(0x[0-9a-fA-F]+)",contents="([0-9a-fA-F]*)"\}')
                $bytes = New-Object 'System.Collections.Generic.List[byte]'
                $cursor = $start
                $valid = $chunks.Count -gt 0
                foreach ($chunk in $chunks) {
                    $begin = [Convert]::ToInt64($chunk.Groups[1].Value.Substring(2), 16)
                    $end = [Convert]::ToInt64($chunk.Groups[2].Value.Substring(2), 16)
                    $hex = $chunk.Groups[3].Value
                    if ($begin -ne $cursor -or $end -le $begin -or $end -gt ($start + $length) -or $hex.Length -ne (2 * ($end - $begin))) { $valid = $false; break }
                    for ($i = 0; $i -lt $hex.Length; $i += 2) { $bytes.Add([Convert]::ToByte($hex.Substring($i, 2), 16)) }
                    $cursor = $end
                }
                if ($valid -and $cursor -eq ($start + $length) -and $bytes.Count -eq $length) {
                    $relative = 'memory/{0}_{1:X8}.bin' -f $region.Name, $start
                    $path = Join-Path $Context.Output $relative
                    [IO.File]::WriteAllBytes(($path + '.tmp'), $bytes.ToArray())
                    [IO.File]::Move(($path + '.tmp'), $path)
                    $record.Status = 'Read'
                    $record.File = $relative
                    $record.Sha256 = Get-HxSha256 $path
                    $Context.ReadBytes += $length
                } else { $record.Error = 'MalformedOrIncompleteMemoryResponse' }
            } else { $record.Error = Get-HxMiString $reply.Payload 'msg' }
            $Context.Manifest.MemoryBlocks.Add($record)
            Set-HxProgress $Context
            Save-HxCapture $Context
        }
    }
}

function Get-HxMissingRanges($Context) {
    $ranges = New-Object 'System.Collections.Generic.List[object]'
    foreach ($region in $Context.Configuration.Profile.RamRegions) {
        $cursor = [long]$region.Start
        foreach ($block in @($Context.Manifest.MemoryBlocks | Where-Object { $_.Region -eq $region.Name } | Sort-Object { [long]$_.Start })) {
            if ($block.Start -gt $cursor) { $ranges.Add([ordered]@{Region=$region.Name; Start=$cursor; End=$block.Start; Reason='NotAttempted'}) }
            if ($block.Status -ne 'Read') { $ranges.Add([ordered]@{Region=$region.Name; Start=$block.Start; End=$block.End; Reason=$block.Error}) }
            $cursor = [long]$block.End
        }
        if ($cursor -lt $region.End) { $ranges.Add([ordered]@{Region=$region.Name; Start=$cursor; End=$region.End; Reason='NotAttempted'}) }
    }
    return ,$ranges.ToArray()
}

function Invoke-HxCapture {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Config, [string]$Output,
          [ValidateRange(1, 3600)][int]$NoProgressTimeoutSeconds = 120, [switch]$PrepareOnly)
    $ErrorActionPreference = 'Stop'
    $context = $null
    $configuration = $null
    $fatal = $null
    $clean = $true
    try {
        if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { throw 'This build requires FullLanguage PowerShell permitted by your IT policy.' }
        if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'This build supports Windows PowerShell 5.1 or PowerShell 7 on Windows.' }
        $configuration = Get-HxConfiguration $Config
        $directJtag = $configuration.Profile.ContainsKey('JtagAttach') -and $configuration.Transport -eq 'jtag'
        $tools = Get-HxTools
        if ($PrepareOnly) {
            return [pscustomobject]@{ ExitCode=0; Status='Prepared'; Output=$null; Plan=[ordered]@{
                Chip=$configuration.Profile.Chip; TemplateId=$configuration.Profile.TemplateId; Transport=$configuration.Transport;
                SpeedKHz=$configuration.SpeedKHz; Serial=$configuration.Serial; TotalRamBytes=$configuration.TotalBytes;
                Tools=$tools; VersionsChecked=$false; HardwareAccess=$false; ExitHaltVerified=$configuration.Profile.ExitHaltVerified } }
        }
        if ([string]::IsNullOrWhiteSpace($Output)) {
            $Output = Join-Path (Get-Location).ProviderPath ('captures/capture_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0,8))
        }
        $outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
        if (Test-Path -LiteralPath $outputPath) { throw 'Output already exists; choose a new capture directory.' }
        $null = New-Item -ItemType Directory -Path $outputPath
        foreach ($folder in @('memory','logs','configuration')) { $null = New-Item -ItemType Directory -Path (Join-Path $outputPath $folder) }
        $registers = [ordered]@{ SchemaVersion=1; Pc=$null; Gpr=(New-Object 'System.Collections.Generic.List[object]'); Csrs=(New-Object 'System.Collections.Generic.List[object]') }
        $registers.Pc = [ordered]@{ Name='pc'; Status='NotAttempted'; Value=$null; Hex=$null; Error=$null }
        for ($i = 0; $i -lt 32; $i++) {
            $registers.Gpr.Add([ordered]@{ Name=('x' + $i); Status='NotAttempted'; Value=$null; Hex=$null; Error=$null })
        }
        foreach ($csr in $configuration.Profile.Csrs) {
            $registers.Csrs.Add([ordered]@{ Name=$csr.Name; Number=[int]$csr.Number; Status='NotAttempted'; Value=$null; Hex=$null; Error=$null })
        }
        $manifest = [ordered]@{ SchemaVersion=1; Tool='HX2000 Attach Debug'; ToolVersion='0.5.1-dev';
            CaptureId=[guid]::NewGuid().ToString('N'); StartedUtc=[DateTime]::UtcNow.ToString('o'); FinishedUtc=$null;
            Status='InProgress'; ExitCode=$null; Error=$null; Stage='Preflight';
            Target=[ordered]@{ Chip=$configuration.Profile.Chip; Xlen=32; ByteOrder='little'; HaltBeforeExit=$false; ExitHoldVerified=$false };
            Configuration=[ordered]@{ TemplateId=$configuration.Profile.TemplateId; InputSha256=$configuration.InputSha256;
                InputFingerprintScope=$configuration.InputFingerprintScope;
                ConfigSha256=$configuration.ConfigSha256; ProfileSha256=$configuration.ProfileSha256; Transport=$configuration.Transport;
                SpeedKHz=$configuration.SpeedKHz; Serial=$configuration.Serial; Qualification=$configuration.Profile.VerificationStatus };
            Environment=[ordered]@{ PowerShell=$PSVersionTable.PSVersion.ToString(); IdeRoot=$tools.IdeRoot; Tools=$tools; Versions=$null };
            NoProgressTimeoutSeconds=$NoProgressTimeoutSeconds; PlannedRamBytes=$configuration.TotalBytes; ReadRamBytes=0L;
            Connection=[ordered]@{ ReadinessMethod='PassiveLoopbackListeners'; GdbPort=$null; TclPort=$null; LastGdbListening=$false; LastTclListening=$false; ReadyObserved=$false;
                InitializationMode=$(if ($directJtag) {'DirectDmiJtag'} else {'VendorInit'}); InitialContext=$null; InitializationHelperSha256=$null };
            RegistersFile='registers.json'; MemoryRegions=@($configuration.Profile.RamRegions); MemoryBlocks=(New-Object 'System.Collections.Generic.List[object]');
            MissingRanges=@(); ReadbackWarnings=@(); CleanupComplete=$false; StatusUpdates=0; SnapshotAtomic=$false }
        $context = [pscustomobject]@{ Output=$outputPath; Configuration=$configuration; Clock=[Diagnostics.Stopwatch]::StartNew();
            TimeoutSeconds=$NoProgressTimeoutSeconds; LastProgress=0L; LastUi=-1000L; LastTextUi=0L; UiUpdates=0;
            Stage='Preflight'; ReadBytes=0L; TotalBytes=$configuration.TotalBytes; Backends=(New-Object 'System.Collections.Generic.List[object]');
            Manifest=$manifest; Registers=$registers; RegisterNames=@(); Gdb=$null; OpenOcd=$null; Connected=$false;
            HaltConfirmed=$false; NextToken=0; GdbPort=0; TclPort=0 }
        Save-HxCapture $context
        # Verify same-directory atomic replacement rights before touching a target.
        Save-HxCapture $context
        Copy-Item -LiteralPath $configuration.ConfigPath -Destination (Join-Path $outputPath 'configuration/attach.cfg')
        Copy-Item -LiteralPath $configuration.ProfilePath -Destination (Join-Path $outputPath 'configuration/capture.psd1')
        [IO.File]::WriteAllText((Join-Path $outputPath 'configuration/selected_input.cfg'), $configuration.SanitizedInput, (New-Object Text.UTF8Encoding($false)))
        Set-HxStage $context 'Check tool versions'
        $ocdVersion = Get-HxVersion $context 'OpenOcdVersion' $tools.OpenOcd
        $gdbVersion = Get-HxVersion $context 'GdbVersion' $tools.Gdb
        $ocdMatch = [regex]::Match($ocdVersion, 'Open On-Chip Debugger\s+V?([0-9]+\.[0-9]+\.[0-9]+)')
        $gdbMatch = [regex]::Match($gdbVersion, '(?m)^GNU gdb[^\r\n]*?\s([0-9]+)\.[0-9]+(?:\s|$)')
        if (-not $ocdMatch.Success -or $configuration.Profile.SupportedOpenOcdVersions -notcontains $ocdMatch.Groups[1].Value -or
            -not $gdbMatch.Success -or $configuration.Profile.SupportedGdbMajorVersions -notcontains [int]$gdbMatch.Groups[1].Value) {
            throw 'Vendor backend version is not qualified by this template; no target connection was attempted.'
        }
        $manifest.Environment.Versions = [ordered]@{ OpenOcd=$ocdVersion; Gdb=$gdbVersion }
        $ports = Get-HxPorts
        $context.GdbPort = $ports[0]; $context.TclPort = $ports[1]
        $manifest.Connection.GdbPort = $context.GdbPort
        $manifest.Connection.TclPort = $context.TclPort
        Save-HxCapture $context
        Set-HxStage $context 'Start debug server'
        if (-not $configuration.Profile.ExitHaltVerified) { Write-Warning 'Template has no board certification yet. Exit hold will remain unverified and the result cannot be Complete.' }
        # Keep native logs on stdout/stderr; vendor 2.5.32 omits the usual listener-ready message.
        $ocdArgs = @('-c','noinit','-c','debug_level 2',
            '-c', ('set ATTACH_TRANSPORT ' + $configuration.Transport), '-c', ('set ATTACH_SPEED_KHZ ' + $configuration.SpeedKHz))
        if ($configuration.Serial -ne '') { $ocdArgs += @('-c', ('set ATTACH_ADAPTER_SERIAL ' + $configuration.Serial)) }
        $ocdArgs += @('-f', $configuration.ConfigPath.Replace('\','/'))
        if ($directJtag) {
            $ocdArgs += @('-c','riscv.cpu configure -defer-examine', '-c','proc jtag_init {} {}', '-c','jtag init')
        }
        $ocdArgs += @('-c', ('gdb_port ' + $context.GdbPort),
            '-c', ('tcl_port ' + $context.TclPort), '-c', 'init')
        $context.OpenOcd = Start-HxManagedProcess $context 'OpenOcd' $tools.OpenOcd $ocdArgs
        $lastListenerCheck = -1000L
        while (-not $context.OpenOcd.Ready) {
            Update-HxProcesses $context
            if ($context.OpenOcd.Process.HasExited) { throw ('OpenOCD exited during startup: ' + $context.OpenOcd.Process.ExitCode) }
            if (($context.Clock.ElapsedMilliseconds - $lastListenerCheck) -ge 200) {
                $lastListenerCheck = $context.Clock.ElapsedMilliseconds
                $listeners = Get-HxServerListeners $context
                $changed = $manifest.Connection.LastGdbListening -ne $listeners.Gdb -or $manifest.Connection.LastTclListening -ne $listeners.Tcl
                $manifest.Connection.LastGdbListening = $listeners.Gdb
                $manifest.Connection.LastTclListening = $listeners.Tcl
                $context.OpenOcd.Ready = $listeners.Gdb -and $listeners.Tcl
                $manifest.Connection.ReadyObserved = $context.OpenOcd.Ready
                if ($changed) { Save-HxCapture $context }
            }
            Start-Sleep -Milliseconds 20
        }
        if ($context.OpenOcd.Process.HasExited) { throw ('OpenOCD exited during startup: ' + $context.OpenOcd.Process.ExitCode) }
        Write-Host ('Debug server listening on loopback: GDB {0}, Tcl {1}.' -f $context.GdbPort, $context.TclPort)
        Set-HxProgress $context
        if ($directJtag) { Initialize-HxDirectJtag $context }
        Set-HxStage $context 'Halt target'
        Test-HxHalt $context
        $manifest.Target.HaltBeforeExit = $true
        Save-HxCapture $context
        Set-HxStage $context 'Connect GDB'
        $context.Gdb = Start-HxManagedProcess $context 'Gdb' $tools.Gdb @('-nx','-q','--interpreter=mi2')
        foreach ($command in @('-gdb-set pagination off','-gdb-set confirm off','-gdb-set auto-load off',
            '-gdb-set remotetimeout 10','-gdb-set architecture riscv:rv32')) { $null = Assert-HxMi $context $command }
        $null = Assert-HxMi $context ('-target-select remote 127.0.0.1:' + $context.GdbPort)
        $context.Connected = $true
        Test-HxHalt $context
        $manifest.Target.HaltBeforeExit = $true
        Save-HxCapture $context
        Set-HxStage $context 'Read registers'
        $names = Assert-HxMi $context '-data-list-register-names'
        $context.RegisterNames = Get-HxRegisterNames $names.Payload
        $registers.Pc = Read-HxRegister $context 'pc' @('pc')
        Save-HxCapture $context
        $abi = @('zero','ra','sp','gp','tp','t0','t1','t2','s0','s1','a0','a1','a2','a3','a4','a5','a6','a7','s2','s3','s4','s5','s6','s7','s8','s9','s10','s11','t3','t4','t5','t6')
        for ($i = 0; $i -lt 32; $i++) {
            $aliases = @(('x' + $i), $abi[$i])
            if ($i -eq 8) { $aliases += 'fp' }
            $registers.Gpr[$i] = Read-HxRegister $context ('x' + $i) $aliases
            Save-HxCapture $context
        }
        for ($i = 0; $i -lt $configuration.Profile.Csrs.Count; $i++) {
            $csr = $configuration.Profile.Csrs[$i]
            $registers.Csrs[$i] = Read-HxRegister $context $csr.Name @($csr.Name, ('hx_' + $csr.Name), ('csr' + $csr.Number), ('csr0x{0:x}' -f $csr.Number)) $csr.Number
            Save-HxCapture $context
        }
        Set-HxStage $context 'Read SRAM'
        Read-HxMemory $context
        Set-HxStage $context 'Confirm final halt'
        Test-HxHalt $context
    }
    catch { $fatal = $_.Exception.Message }
    finally {
        if ($null -ne $context) {
            try { Set-HxStage $context 'Close owned backends' } catch { $clean = $false }
            try { $clean = Stop-HxBackends $context } catch { $clean = $false; if (-not $fatal) { $fatal = $_.Exception.Message } }
            if (-not $clean -and -not $fatal) { $fatal='Owned backend cleanup failed; inspect manifest CleanupDiagnostics.' }
            $manifest.CleanupComplete = $clean
            $manifest.Target.HaltBeforeExit = $context.HaltConfirmed
            $manifest.Target.ExitHoldVerified = $clean -and $context.HaltConfirmed -and $configuration.Profile.ExitHaltVerified
            $manifest.FinishedUtc = [DateTime]::UtcNow.ToString('o')
            $manifest.Error = $fatal
            $missingRegisters = @(@($registers.Pc) + @($registers.Gpr.ToArray()) + @($registers.Csrs.ToArray()) | Where-Object { $null -eq $_ -or $_.Status -ne 'Read' }).Count
            if ($registers.Pc.Status -eq 'Read' -and $registers.Pc.Value -eq 0 -and
                (($registers.Gpr[2].Status -eq 'Read' -and $registers.Gpr[2].Value -eq 0) -or
                @($registers.Gpr | Where-Object { $_.Status -ne 'Read' -or $_.Value -ne 0 }).Count -eq 0)) {
                $manifest.ReadbackWarnings = @('PC and SP (or all GPRs) are zero. Transfer success does not establish valid application state; check debug access/security and boot state. Raw values are preserved.')
                Write-Warning $manifest.ReadbackWarnings[0]
            }
            if ($directJtag -and $null -ne $manifest.Connection.InitialContext) {
                foreach ($pair in @(@{Name='pc'; Entry=$registers.Pc}, @{Name='sp'; Entry=$registers.Gpr[2]}, @{Name='ra'; Entry=$registers.Gpr[1]})) {
                    if ($manifest.Connection.InitialContext.Contains($pair.Name) -and $pair.Entry.Status -eq 'Read' -and
                        $manifest.Connection.InitialContext[$pair.Name] -cne $pair.Entry.Hex) {
                        $warning = 'CPU context differs between direct DMI halt and GDB readback; inspect Connection.InitialContext.'
                        $manifest.ReadbackWarnings += $warning
                        Write-Warning $warning
                        break
                    }
                }
            }
            if ($fatal -or -not $clean -or -not $context.HaltConfirmed) { $manifest.Status='Failed'; $manifest.ExitCode=2 }
            elseif ($missingRegisters -gt 0 -or $context.ReadBytes -ne $context.TotalBytes -or -not $manifest.Target.ExitHoldVerified -or $manifest.ReadbackWarnings.Count -gt 0) { $manifest.Status='Partial'; $manifest.ExitCode=1 }
            else { $manifest.Status='Complete'; $manifest.ExitCode=0 }
            $manifest.MissingRegisterCount = $missingRegisters
            $manifest.MissingRamBytes = $context.TotalBytes - $context.ReadBytes
            $manifest.MissingRanges = Get-HxMissingRanges $context
            $context.Stage = 'Finished'
            try {
                Save-HxCapture $context
                $summary = @(('Status: ' + $manifest.Status), ('Output: ' + $context.Output),
                    ('SRAM: {0}/{1} bytes' -f $context.ReadBytes, $context.TotalBytes), ('Halt confirmed before exit: ' + $context.HaltConfirmed),
                    ('Exit hold board-verified: ' + $manifest.Target.ExitHoldVerified), ('Cleanup complete: ' + $clean), ('Error: ' + $fatal))
                $summary += @($manifest.ReadbackWarnings | ForEach-Object { 'Readback warning: ' + $_ })
                [IO.File]::WriteAllLines((Join-Path $context.Output 'summary.txt'), [string[]]$summary, (New-Object Text.UTF8Encoding($false)))
            } catch { $fatal = 'Output finalization failed: ' + $_.Exception.Message; $manifest.Status='Failed'; $manifest.ExitCode=2 }
            Write-Progress -Id 1 -Activity 'HX2000 capture' -Completed
        }
    }
    if ($null -eq $context) { return [pscustomobject]@{ ExitCode=2; Status='Failed'; Output=$null; Error=$fatal } }
    return [pscustomobject]@{ ExitCode=$manifest.ExitCode; Status=$manifest.Status; Output=$context.Output; Error=$fatal;
        ReadRamBytes=$context.ReadBytes; PlannedRamBytes=$context.TotalBytes; HaltBeforeExit=$context.HaltConfirmed;
        ExitHoldVerified=$manifest.Target.ExitHoldVerified; CleanupComplete=$clean }
}

Export-ModuleMember -Function Invoke-HxCapture
