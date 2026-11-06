[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot, [switch]$DefaultTimeoutProbeOnly, [switch]$ReadbackChecksOnly, [switch]$AuthChecksOnly)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if (Test-Path -LiteralPath $OutputRoot) { throw 'Use a new regression output directory.' }
$null = New-Item -ItemType Directory -Path $OutputRoot
$tool = Join-Path $OutputRoot 'tool with spaces'
$null = New-Item -ItemType Directory -Path $tool
# Copy maintained inputs only; never duplicate the user's real credentials into fixtures.
Copy-Item -LiteralPath (Join-Path $repo 'tools/hx2000_attach_debug/scripts') -Destination $tool -Recurse
$null=New-Item -ItemType Directory -Path (Join-Path $tool 'configs/user') -Force
Copy-Item -LiteralPath (Join-Path $repo 'tools/hx2000_attach_debug/configs/templates') -Destination (Join-Path $tool 'configs') -Recurse
# Certification is simulated ONLY in this disposable fake-backend copy.
foreach ($chip in @('hx2800137','hx280025')) {
    $file = Join-Path $tool ('configs/templates/' + $chip + '/capture.psd1')
    $text = [IO.File]::ReadAllText($file).Replace('ExitHaltVerified = $false','ExitHaltVerified = $true')
    [IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding($false)))
}
$catalogFile = Join-Path $tool 'configs/templates/catalog.json'
$catalog = Get-Content -LiteralPath $catalogFile -Raw | ConvertFrom-Json
foreach ($entry in $catalog.Templates) { $entry.ProfileSha256 = (Get-FileHash -LiteralPath (Join-Path $tool ('configs/templates/' + $entry.Directory + '/capture.psd1'))).Hash.ToLowerInvariant() }
$catalog | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $catalogFile -Encoding UTF8
$fakeIde = Join-Path $OutputRoot 'fake IDE root'
foreach ($rel in @('haawking-tools/openocd/bin/openocd.exe','haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe')) {
    $path = Join-Path $fakeIde $rel
    $null = New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force
    [IO.File]::WriteAllBytes($path, (New-Object byte[] 0))
}
$fake = Join-Path $OutputRoot 'fake backend.ps1'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'fake_capture_backend.ps1') -Destination $fake
$shell = Join-Path $PSHOME 'powershell.exe'
if (-not (Test-Path -LiteralPath $shell)) { $shell = Join-Path $PSHOME 'pwsh.exe' }
$oldIde = $env:HAAWKING_IDE_ROOT
$env:HAAWKING_IDE_ROOT = $fakeIde
$module = Import-Module (Join-Path $tool 'scripts/internal/capture_support.psm1') -Force -PassThru
$state = @{ Scenario='complete'; Calls=(New-Object 'System.Collections.Generic.List[string]') }
$factory = {
    param($Kind, $FileName, $Arguments)
    $state.Calls.Add($Kind)
    $gdbPort = 0; $tclPort = 0
    foreach ($arg in $Arguments) {
        if ($arg -match '^gdb_port ([0-9]+)$') { $gdbPort = [int]$Matches[1] }
        if ($arg -match '^tcl_port ([0-9]+)$') { $tclPort = [int]$Matches[1] }
    }
    return [pscustomobject]@{ FileName=$shell; Arguments=@('-NoLogo','-NoProfile','-NonInteractive','-File',$fake,
        '-Kind',$Kind,'-Scenario',$state.Scenario,'-GdbPort',[string]$gdbPort,'-TclPort',[string]$tclPort) }
}.GetNewClosure()
& $module { param($Factory) $script:HxProcessFactory = $Factory } $factory
$results = New-Object 'System.Collections.Generic.List[object]'
$config = Join-Path $tool 'configs/templates/hx280025/attach.cfg'
$userConfig = Join-Path $tool 'configs/user/customer_fixture.cfg'
[IO.File]::WriteAllText($userConfig, "set ATTACH_TEMPLATE hx2800137_ede`nset ATTACH_TRANSPORT cjtag`nset ATTACH_SPEED_KHZ 500`nset ATTACH_ADAPTER_SERIAL ABC_123`n")
$writer = & $module { (Get-Command Write-HxJson).ScriptBlock }
try {
    $scenarios = if ($AuthChecksOnly) { @('auth_success','auth_137','auth_link025','auth_link137','auth_one_open','auth_rejected','auth_missing','auth_missing137','auth_timeout') } elseif ($ReadbackChecksOnly) { @('vendor_csr_names','zero_readback','zero_pc_sp') } elseif ($DefaultTimeoutProbeOnly) { @('stall') } else { @('vendor_csr_names','zero_readback','zero_pc_sp','no_ready_log','log_only','complete','hx2800137','user_config','partial','malformed','stall','crash','not_halted','flood','cleanup_failure','unsupported','unverified','output_failure') }
    foreach ($scenario in $scenarios) {
        $state.Scenario = $scenario
        $state.Calls.Clear()
        $out = Join-Path $OutputRoot ('captures/' + $scenario)
        $clock = [Diagnostics.Stopwatch]::StartNew()
        # Five seconds keeps the synthetic timeout short without timing out a cold PowerShell startup/version query.
        $limit = if ($DefaultTimeoutProbeOnly) { 120 } elseif ($scenario -in @('stall','log_only')) { 5 } else { 8 }
        $caseConfig = if ($scenario -eq 'hx2800137') { Join-Path $tool 'configs/templates/hx2800137/attach.cfg' } elseif ($scenario -eq 'user_config') { $userConfig } else { $config }
        if ($scenario -like 'auth_*') {
            $chipId = if ($scenario -in @('auth_137','auth_link137','auth_missing137')) {'hx2800137_ede'} else {'hx280025_edd'}
            $caseConfig = Join-Path $tool 'configs/user/auth.cfg'
            $credentialLines=@("set ATTACH_TEMPLATE $chipId",'# A1B2C3D4 should not be archived from comments either.')
            $zones=@(@('A1B2C3D4','11223344','55667788','99AABBCC'),@('1234ABCD','ABCDEF12','98765432','FEDCBA98'))
            $zoneCount=if($scenario -eq 'auth_missing137'){0}elseif($scenario -in @('auth_missing','auth_one_open')){1}else{2}
            for($zone=0;$zone -lt $zoneCount;$zone++) {for($word=0;$word -lt 4;$word++){$credentialLines += 'set ATTACH_ZONE{0}_KEY{1} 0x{2}' -f ($zone+1),$word,$zones[$zone][$word]}}
            [IO.File]::WriteAllText($caseConfig,($credentialLines -join "`n")+"`n")
        }
        if ($scenario -eq 'unverified') {
            & $module { $script:HxForceUnverifiedForTest = $true }
            $profilePath = Join-Path $tool 'configs/templates/hx280025/capture.psd1'
            $profileText = [IO.File]::ReadAllText($profilePath)
            [IO.File]::WriteAllText($profilePath, $profileText.Replace('ExitHaltVerified = $true','ExitHaltVerified = $false'))
            $catalog.Templates[1].ProfileSha256 = (Get-FileHash -LiteralPath $profilePath).Hash.ToLowerInvariant()
            $catalog | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $catalogFile -Encoding UTF8
        }
        if ($scenario -eq 'output_failure') {
            & $module {
                param($Original)
                $script:HxOriginalJsonWriter = $Original
                function script:Write-HxJson([string]$Path, $Value) {
                    if ($Path.EndsWith('manifest.json') -and $Value.ReadRamBytes -ge 1024) { throw 'Simulated output failure.' }
                    & $script:HxOriginalJsonWriter $Path $Value
                }
            } $writer
        }
        try { $result = Invoke-HxCapture -Config $caseConfig -Output $out -NoProgressTimeoutSeconds $limit 6>$null 3>$null }
        finally {
            & $module { param($Original) Set-Item -Path Function:script:Write-HxJson -Value $Original } $writer
            if ($scenario -eq 'unverified') {
                [IO.File]::WriteAllText($profilePath, $profileText)
                $catalog.Templates[1].ProfileSha256 = (Get-FileHash -LiteralPath $profilePath).Hash.ToLowerInvariant()
                $catalog | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $catalogFile -Encoding UTF8
            }
        }
        $manifest = Get-Content -LiteralPath (Join-Path $out 'manifest.json') -Raw | ConvertFrom-Json
        $expectCode = switch ($scenario) { 'auth_link025' {0} 'auth_link137' {0} 'auth_success' {0} 'auth_137' {0} 'auth_one_open' {0} 'vendor_csr_names' {0} 'zero_readback' {1} 'zero_pc_sp' {1} 'no_ready_log' {0} 'complete' {0} 'hx2800137' {0} 'user_config' {0} 'flood' {0} 'partial' {1} 'malformed' {1} 'unverified' {1} default {2} }
        if ($result.ExitCode -ne $expectCode) { throw ($scenario + ': expected exit ' + $expectCode + '; ' + ($result | ConvertTo-Json -Compress)) }
        if ($scenario -in @('no_ready_log','complete','flood','hx2800137','user_config')) {
            $expectedBytes = if ($scenario -in @('hx2800137','user_config')) { 32768 } else { 45056 }
            if ($result.ReadRamBytes -ne $expectedBytes -or -not $result.CleanupComplete -or -not $result.ExitHoldVerified) { throw 'Incomplete complete-case result.' }
        }
        if ($scenario -in @('partial','malformed')) {
            if ($result.ReadRamBytes -ne 44032 -or @($manifest.MemoryBlocks | Where-Object {$_.Status -eq 'Missing'}).Count -ne 1) { throw 'Missing-block accounting failed.' }
        }
        if ($scenario -in @('stall','crash')) {
            if ($result.ReadRamBytes -ne 1024) { throw 'Partial data was lost.' }
            $maxMs = if ($DefaultTimeoutProbeOnly) { 132000 } else { 20000 }
            if ($scenario -eq 'stall' -and $clock.ElapsedMilliseconds -gt $maxMs) { throw 'No-progress path was not bounded.' }
            if ($DefaultTimeoutProbeOnly -and ($clock.ElapsedMilliseconds -lt 120000 -or $manifest.StatusUpdates -lt 100)) { throw 'Default timeout/UI cadence was not exercised.' }
        }
        if ($scenario -eq 'unverified' -and ($result.ExitHoldVerified -or $result.ReadRamBytes -ne 45056)) { throw 'Unverified hardware was marked complete.' }
        if ($scenario -eq 'output_failure' -and ($result.ReadRamBytes -ne 1024 -or -not $result.CleanupComplete)) { throw 'Output failure lost partial data or left a backend.' }
        if ($scenario -ne 'output_failure') {
            $missingBytes=0L
            foreach($range in $manifest.MissingRanges) { $missingBytes += [long]$range.End - [long]$range.Start }
            if($missingBytes -ne ($manifest.PlannedRamBytes - $result.ReadRamBytes)) { throw 'Missing range accounting is inconsistent.' }
        }
        if ($scenario -eq 'not_halted' -and $manifest.MemoryBlocks.Count -ne 0) { throw 'Memory read without confirmed halt.' }
        if ($scenario -eq 'vendor_csr_names') {
            $regs=Get-Content (Join-Path $out 'registers.json') -Raw|ConvertFrom-Json
            if ($manifest.MissingRegisterCount -ne 0 -or $regs.Csrs[3].GdbName -ne 'hx_mepc') { throw 'Vendor CSR alias lookup failed.' }
        }
        if ($scenario -in @('zero_readback','zero_pc_sp') -and ($manifest.ReadbackWarnings.Count -ne 1 -or $manifest.MissingRegisterCount -ne 0 -or $result.ReadRamBytes -ne 45056)) { throw 'Suspicious readback was silently certified or raw bytes lost.' }
        if ($scenario -eq 'no_ready_log') {
            if (-not $manifest.Connection.ReadyObserved -or (Get-Content (Join-Path $out 'logs/OpenOcd.log') -Raw) -match 'Listening on port') { throw 'Readiness still depends on a log message.' }
        }
        if ($scenario -eq 'log_only' -and ($state.Calls.Contains('Gdb') -or $manifest.Connection.ReadyObserved -or -not $manifest.Connection.LastTclListening -or $manifest.Connection.LastGdbListening)) { throw 'A readiness log was trusted without an actual GDB listener.' }
        if ($scenario -eq 'unsupported' -and $state.Calls.Contains('OpenOcd')) { throw 'Unsupported version reached target backend.' }
        foreach ($block in @($manifest.MemoryBlocks | Where-Object {$_.Status -eq 'Read'})) {
            $path = Join-Path $out $block.File
            if ((Get-Item -LiteralPath $path).Length -ne $block.Length -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -ne $block.Sha256) { throw 'Capture block hash/length mismatch.' }
        }
        if ($scenario -like 'auth_*') {
            foreach ($evidence in Get-ChildItem -LiteralPath $out -File -Recurse) {
                if ($evidence.Extension -ne '.bin' -and [IO.File]::ReadAllText($evidence.FullName) -match 'A1B2C3D4|11223344|55667788|99AABBCC|1234ABCD|ABCDEF12|98765432|FEDCBA98') { throw 'Credential leaked into evidence.' }
            }
            if ($result.ExitCode -ne 0 -and $state.Calls.Contains('Gdb')) { throw 'GDB accessed protected core registers before authentication.' }
            $archivedCfg=Join-Path $out 'configuration/selected_input.cfg'
            if($manifest.Configuration.InputFingerprintScope -ne 'SanitizedConfiguration' -or (Get-FileHash -LiteralPath $archivedCfg).Hash.ToLowerInvariant() -ne $manifest.Configuration.InputSha256) {throw 'Sanitized configuration fingerprint mismatch.'}
            if((Get-Content -LiteralPath $archivedCfg -Raw) -match 'ATTACH_ZONE[12]_KEY|should not be archived') {throw 'Credential fields or raw comments were archived.'}
            $tracePath = Join-Path $out 'auth_trace.txt'
            if ($scenario -in @('auth_missing','auth_missing137')) {
                if (@(Get-Content $tracePath | Where-Object {$_ -like 'write *'}).Count -ne 0) { throw 'KEY write began before all required credentials were available.' }
                if ($result.ReadRamBytes -ne 0) { throw 'Captured protected RAM.' }
            } else {
                $trace = @(Get-Content $tracePath)
                $base = if ($scenario -in @('auth_137','auth_link137','auth_missing137')) {0x219400} else {0x39400}
                $otp = if ($scenario -in @('auth_137','auth_link137','auth_missing137')) {0x640000} else {0x7a0000}
                $zsb = if ($scenario -eq 'auth_link025') {$otp+0x3e0} elseif ($scenario -eq 'auth_link137') {$otp+0x3c0} else {$otp+0x40}
                $offsets = if ($scenario -in @('auth_137','auth_link137','auth_missing137')) {@(0,4,8)} else {@(0,8,16)}
                $expected = @()
                foreach ($zoneOtp in @($otp, ($otp+0x400))) { foreach ($offset in $offsets) { $expected += 'read {0:X8}' -f ($zoneOtp+$offset) } }
                $setup1 = if ($scenario -in @('auth_137','auth_link137','auth_missing137')) {@(12,16,20,24,28,32,36,40,44)} else {@(32,40,24,28,56,60)}
                $setup2 = if ($scenario -in @('auth_137','auth_link137','auth_missing137')) {@(16,20,24,28,32,36)} else {$setup1}
                foreach ($offset in $setup1) { $expected += 'read {0:X8}' -f ($otp+$offset) }
                foreach ($offset in $setup2) { $expected += 'read {0:X8}' -f ($otp+0x400+$offset) }
                $expected += 'read {0:X8}' -f $base
                $secondBase=if($scenario -in @('auth_137','auth_link137','auth_missing137')){$base+0x80}else{$base+0x50}
                $expected += 'read {0:X8}' -f $secondBase
                if($scenario -in @('auth_137','auth_link137','auth_missing137')) {
                    # Independent transcription of OpenOCD 2.5.32 native reads:
                    # Z1 configuration differs from Z2; no +0x20/+0x24 ZSB reads.
                    foreach($offset in @(16,20,24,28,40,44,48,56,60)){$expected += 'read {0:X8}' -f ($zsb+$offset)}
                    foreach($offset in @(16,20,24,28,40,44,48)){$expected += 'read {0:X8}' -f ($zsb+0x400+$offset)}
                    foreach($zoneIndex in 0..1) {
                        foreach($offset in @(0,4,8)){$expected += 'read {0:X8}' -f ($otp+0x400*$zoneIndex+$offset)}
                        foreach($offset in @(0,4,8,12)){$expected += 'read {0:X8}' -f ($zsb+0x400*$zoneIndex+$offset)}
                    }
                } else {
                    foreach($block in @($zsb,($zsb+0x400))){foreach($offset in @(0,4,8,12)){$expected += 'read {0:X8}' -f ($block+$offset)}}
                    foreach($block in @($zsb,($zsb+0x400))){foreach($offset in @(16,20,24,28)){$expected += 'read {0:X8}' -f ($block+$offset)}}
                }
                foreach ($offset in @(0x20,0x24,0x28,0x2c)) { $expected += 'write {0:X8}' -f ($base+$offset) }
                $count = if ($scenario -eq 'auth_timeout') {$expected.Count-3} else {$expected.Count}
                if (($trace[0..($count-1)] -join ',') -cne ($expected[0..($count-1)] -join ',')) { throw 'Authentication address/ordering differs from the qualified native sequence.' }
                $expectedWrites = switch ($scenario) {'auth_timeout' {1} 'auth_rejected' {4} 'auth_one_open' {4} default {8}}
                if (@($trace | Where-Object {$_ -like 'write *'}).Count -ne $expectedWrites) { throw 'Unexpected authentication writes/retry.' }
                if ($result.ExitCode -eq 0 -and @(Get-Content (Join-Path $out 'refresh_trace.txt')).Count -ne 40) { throw 'Post-authentication register refresh missing.' }
                if (-not $manifest.Security.BackendLogsSuppressed) { throw 'No confidentiality marker.' }
            }
        }
        $results.Add([pscustomobject]@{ Scenario=$scenario; ExitCode=$result.ExitCode; ReadBytes=$result.ReadRamBytes;
            DurationMs=$clock.ElapsedMilliseconds; UiUpdates=$manifest.StatusUpdates; Pass=$true })
    }
    if (-not $DefaultTimeoutProbeOnly -and -not $ReadbackChecksOnly -and -not $AuthChecksOnly) {
    # Strict config rejection before any process creation.
    $state.Scenario='complete'; $state.Calls.Clear()
    $bad = Join-Path $tool 'configs/user/bad.cfg'
    [IO.File]::WriteAllText($bad, "set ATTACH_TEMPLATE hx280025_edd`nsource evil.cfg`n")
    $rejected = Invoke-HxCapture -Config $bad -PrepareOnly
    if ($rejected.ExitCode -ne 2 -or $state.Calls.Count -ne 0) { throw 'Unsafe user config was accepted.' }
    $good = Join-Path $tool 'configs/user/good.cfg'
    [IO.File]::WriteAllText($good, "set ATTACH_TEMPLATE hx2800137_ede`nset ATTACH_TRANSPORT cjtag`nset ATTACH_SPEED_KHZ 500`nset ATTACH_ADAPTER_SERIAL ABC_123`n")
    $prepared = Invoke-HxCapture -Config $good -PrepareOnly
    if ($prepared.ExitCode -ne 0 -or $prepared.Plan.TotalRamBytes -ne 32768 -or $prepared.Plan.SpeedKHz -ne 500 -or $state.Calls.Count -ne 0) { throw 'User config association failed.' }
    $original = [IO.File]::ReadAllBytes($config)
    [IO.File]::AppendAllText($config, "`n# changed template`n")
    $tampered = Invoke-HxCapture -Config $config -PrepareOnly
    [IO.File]::WriteAllBytes($config, $original)
    if ($tampered.ExitCode -ne 2 -or $state.Calls.Count -ne 0) { throw 'Template integrity check failed.' }
    $env:HAAWKING_IDE_ROOT = ''
    $noIde = Invoke-HxCapture -Config $config -PrepareOnly
    $env:HAAWKING_IDE_ROOT = $fakeIde
    if ($noIde.ExitCode -ne 2 -or $state.Calls.Count -ne 0) { throw 'Missing IDE was not rejected.' }
    $existing = Join-Path $OutputRoot 'captures/complete'
    $before = (Get-FileHash -LiteralPath (Join-Path $existing 'manifest.json')).Hash
    $reuse = Invoke-HxCapture -Config $config -Output $existing
    if ($reuse.ExitCode -ne 2 -or (Get-FileHash -LiteralPath (Join-Path $existing 'manifest.json')).Hash -ne $before -or $state.Calls.Count -ne 0) { throw 'Existing capture was overwritten.' }
    $results.Add([pscustomobject]@{ Scenario='configuration_and_preflight'; Pass=$true; RejectedUnsafeTcl=$true; TemplateIntegrity=$true; ExistingOutputPreserved=$true; ProcessesStarted=0 })
    }
}
finally { $env:HAAWKING_IDE_ROOT = $oldIde; Remove-Module $module -Force }
$report = [ordered]@{ Pass=$true; PowerShell=$PSVersionTable.PSVersion.ToString(); HardwareAccess=$false; Backend='isolated mock processes'; DefaultTimeoutProbeOnly=[bool]$DefaultTimeoutProbeOnly; Cases=$results.ToArray() }
$report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $OutputRoot 'result.json') -Encoding UTF8
$report | ConvertTo-Json -Depth 6
