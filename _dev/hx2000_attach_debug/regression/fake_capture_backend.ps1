param([string]$Kind, [string]$Scenario, [int]$GdbPort = 0, [int]$TclPort = 0, [string]$Fixture)
$ErrorActionPreference = 'Stop'
if ($Kind -eq 'OpenOcdVersion') {
    if ($Scenario -eq 'unsupported') { [Console]::Out.WriteLine('Open On-Chip Debugger V9.9.9') }
    else { [Console]::Out.WriteLine('Open On-Chip Debugger V2.5.32') }
    exit 0
}
if ($Kind -eq 'GdbVersion') { [Console]::Out.WriteLine('GNU gdb (fixture) 12.1'); exit 0 }
if ($Kind -eq 'OpenOcd') {
    $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $TclPort)
    $listener.Start()
    $gdbListener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $GdbPort)
    if ($Scenario -ne 'log_only') { $gdbListener.Start() }
    if ($Scenario -ne 'no_ready_log') { [Console]::Error.WriteLine(('Info : Listening on port {0} for gdb connections' -f $GdbPort)) }
    try {
        while ($true) {
            if ($listener.Pending()) {
                $client = $listener.AcceptTcpClient()
                try {
                    $client.ReceiveTimeout = 500
                    $buffer = New-Object byte[] 64
                    $request = ''
                    while ($request.IndexOf([char]26) -lt 0) {
                        $count = $client.GetStream().Read($buffer, 0, $buffer.Length)
                        if ($count -eq 0) { break }
                        $request += [Text.Encoding]::ASCII.GetString($buffer, 0, $count)
                    }
                    if ($request -eq ('shutdown' + [char]26) -and $Scenario -ne 'cleanup_failure') { break }
                } finally { $client.Close() }
            }
            Start-Sleep -Milliseconds 10
        }
    } finally { $listener.Stop(); $gdbListener.Stop() }
    exit 0
}
if ($Kind -ne 'Gdb') { throw 'Unknown fake backend kind.' }
$snapshot = if ($Fixture) { Get-Content -LiteralPath $Fixture -Raw | ConvertFrom-Json } else { $null }
$names = @('zero','ra','sp','gp','tp','t0','t1','t2','s0','s1','a0','a1','a2','a3','a4','a5','a6','a7','s2','s3','s4','s5','s6','s7','s8','s9','s10','s11','t3','t4','t5','t6',
    'pc','mstatus','mie','mtvec','mepc','mcause','mtval','mip')
$memoryRequests = 0
$authenticated = @{}
$otpReads = @{}
$keyCounts = @{}
if ($Scenario -eq 'vendor_csr_names') { foreach ($index in @(34,36,37,38,39)) { $names[$index] = 'hx_' + $names[$index] } }
while ($null -ne ($line = [Console]::ReadLine())) {
    if ($line -notmatch '^(\d+)(-.+)$') { throw 'Malformed MI request.' }
    $token = $Matches[1]
    $command = $Matches[2]
    if ($command -match '^auth_') { throw 'Invalid request.' }
    if ($command -match '^\-interpreter-exec console "monitor mdw 0x([0-9A-Fa-f]+) 1"$') {
        $address = [Convert]::ToInt64($Matches[1],16)
        $is137 = $address -ge 0x219400 -and $address -lt 0x219500
        $isControl = $address -in @(0x39430,0x39480,0x219430,0x2194b0)
        $value = if ($isControl) { if ($is137) {0x600000} else {0x60} } else { 0x1fffffff }
        if (-not $isControl -and $Scenario -eq 'auth_link025') { $value = 0x0fffffff }
        if (-not $isControl -and $Scenario -eq 'auth_link137') { $value = 0x1fff }
        foreach ($otpBase in @(0x7a0000L,0x7a0400L,0x640000L,0x640400L)) {
            if ($address -ge $otpBase -and $address -lt ($otpBase + 0x14)) { $otpReads[$address] = $true }
        }
        if ($address -in @(0x39400,0x39450,0x219400,0x219480) -and $Scenario -like 'auth_*') {
            $otpBase = if ($address -eq 0x39400) {0x7a0000L} elseif ($address -eq 0x39450) {0x7a0400L} elseif ($address -eq 0x219400) {0x640000L} else {0x640400L}
            $offsets = if ($is137) {@(0L,4L,8L)} else {@(0L,8L,16L)}
            foreach ($offset in $offsets) { if (-not $otpReads.ContainsKey(($otpBase + $offset))) { $value = 0 } }
        }
        if ($isControl -and $Scenario -like 'auth_*' -and -not $authenticated.ContainsKey($address)) { $value = 8 }
        if ($Scenario -eq 'auth_one_open' -and $address -in @(0x39480,0x2194b0)) { $value = if ($is137) {0x600000} else {0x60} }
        if (-not $isControl) { [IO.File]::AppendAllText('auth_trace.txt', ('read {0:X8}' -f $address) + "`n") }
        [Console]::Out.WriteLine(('~"0x{0:x8}: {1:x8}\n"' -f $address,$value))
        [Console]::Out.WriteLine($token + '^done')
        continue
    }
    if ($command -match '^-interpreter-exec console "monitor reg ([a-z0-9_]+) force"$') {
        [IO.File]::AppendAllText('refresh_trace.txt', $Matches[1] + "`n")
        [Console]::Out.WriteLine($token + '^done')
        continue
    }
    if ($command -match '^\-interpreter-exec console "monitor mww 0x([0-9A-Fa-f]+) 0x([0-9A-Fa-f]{8})"$') {
        $address = [Convert]::ToInt64($Matches[1],16)
        [IO.File]::AppendAllText('auth_trace.txt', ('write {0:X8}' -f $address) + "`n")
        # Deliberately echo credentials on every channel; none may reach saved output.
        [Console]::Error.WriteLine($command)
        [Console]::Out.WriteLine('~"' + $Matches[2] + '\n"')
        $control = 0L
        foreach ($candidate in @(0x39430L,0x39480L,0x219430L,0x2194b0L)) { if ($address -eq ($candidate - 4)) { $control = $candidate } }
        if ($control -and $Scenario -ne 'auth_rejected') { $authenticated[$control] = $true }
        if ($Scenario -eq 'auth_timeout') { while ($true) { [Console]::Error.WriteLine($command); Start-Sleep -Milliseconds 100 } }
        [Console]::Out.WriteLine($token + '^done')
        continue
    }
    if ($command -eq '-gdb-exit') { [Console]::Out.WriteLine($token + '^exit'); break }
    if ($command -eq '-interpreter-exec console "monitor targets"') {
        $targetState = if ($Scenario -eq 'not_halted') { 'running' } else { 'halted' }
        [Console]::Out.WriteLine('~"    0* riscv.cpu riscv little riscv.cpu ' + $targetState + '\n"')
    }
    if ($command -eq '-data-list-register-names') {
        [Console]::Out.WriteLine($token + '^done,register-names=["' + ($names -join '","') + '"]')
        continue
    }
    if ($command -match '^-data-list-register-values x ([0-9]+)$') {
        $index = [int]$Matches[1]
        if ($Scenario -eq 'partial' -and $index -eq 38) { [Console]::Out.WriteLine($token + '^error,msg="CSR unavailable"'); continue }
        $value = [uint32]$index
        if ($index -eq 32) { $value = 0x600058 }
        if ($index -eq 2) { $value = 0x800 }
        if ($Scenario -eq 'zero_readback') { $value = 0; if ($index -eq 33) { $value = 0x1800 } }
        if ($null -ne $snapshot) { $value = [uint32]$snapshot.Registers[$index] }
        [Console]::Out.WriteLine($token + '^done,register-values=[{number="' + $index + '",value="0x' + $value.ToString('x') + '"}]')
        continue
    }
    if ($command -match '^-data-read-memory-bytes 0x([0-9a-fA-F]+) ([0-9]+)$') {
        $start = [Convert]::ToInt64($Matches[1], 16)
        $length = [int]$Matches[2]
        $memoryRequests++
        if ($null -ne $snapshot) {
            $region = @($snapshot.Regions | Where-Object { $start -ge $_.Start -and ($start + $length) -le $_.End })
            if ($region.Count -ne 1) { [Console]::Out.WriteLine($token + '^error,msg="No synthetic bytes"'); continue }
            $bytes = [IO.File]::ReadAllBytes((Join-Path (Split-Path $Fixture -Parent) $region[0].File))
            $hex = ([BitConverter]::ToString($bytes, [int]($start - $region[0].Start), $length)).Replace('-','')
            [Console]::Out.WriteLine($token + ('^done,memory=[{{begin="0x{0:x}",offset="0x0",end="0x{1:x}",contents="{2}"}}]' -f $start, ($start + $length), $hex))
            continue
        }
        if ($Scenario -eq 'stall' -and $memoryRequests -eq 2) {
            while ($true) {
                [Console]::Out.WriteLine('~"backend still waiting\n"')
                [Console]::Error.WriteLine('repeated error without new data')
                Start-Sleep -Milliseconds 100
            }
        }
        if ($Scenario -eq 'crash' -and $memoryRequests -eq 2) { [Console]::Error.WriteLine('simulated native crash'); exit 23 }
        if ($Scenario -eq 'partial' -and $start -eq 0x10000) { [Console]::Out.WriteLine($token + '^error,msg="protected block"'); continue }
        if ($Scenario -eq 'flood' -and $memoryRequests -eq 1) {
            foreach ($i in 1..1600) {
                [Console]::Out.WriteLine('~"' + ('x' * 160) + '\n"')
                [Console]::Error.WriteLine('err_' + ('y' * 160))
            }
        }
        $hex = New-Object Text.StringBuilder
        $returned = if ($Scenario -eq 'malformed' -and $memoryRequests -eq 2) { 4 } else { $length }
        for ($i = 0; $i -lt $returned; $i++) { $null = $hex.Append((($start + $i) % 256).ToString('x2')) }
        [Console]::Out.WriteLine($token + ('^done,memory=[{{begin="0x{0:x}",offset="0x0",end="0x{1:x}",contents="{2}"}}]' -f $start, ($start + $length), $hex.ToString()))
        continue
    }
    [Console]::Out.WriteLine($token + '^done')
}
