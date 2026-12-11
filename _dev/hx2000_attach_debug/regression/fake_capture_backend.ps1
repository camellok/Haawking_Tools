param([string]$Kind, [string]$Scenario, [int]$GdbPort = 0, [int]$TclPort = 0, [string]$Fixture)
$ErrorActionPreference = 'Stop'
$snapshot = if ($Fixture) { Get-Content -LiteralPath $Fixture -Raw | ConvertFrom-Json } else { $null }
$script:fakeDmControl = 0L
$script:fakeDmiHalted = $false
$script:fakeExamined = $false
$script:fakeInstruction = 0
function Invoke-FakeControl([string]$Commands) {
    if ($Commands.StartsWith('# Standard DMI')) { return '' }
    $output = New-Object Text.StringBuilder
    foreach ($command in ($Commands -split ';\s*')) {
        [IO.File]::AppendAllText('startup_trace.txt', $command + "`n")
        if ($command -in @('poll off','poll on')) { continue }
        if ($command -eq 'riscv.cpu was_examined') { $null = $output.AppendLine([string][int]$script:fakeExamined); continue }
        if ($command -eq 'riscv.cpu arp_examine') { $script:fakeExamined = $true; continue }
        if ($command -eq 'cmsis-dap cmd 0x12 0x08 0xFF') { continue }
        if ($command -match '^irscan riscv.cpu 0x([0-9a-fA-F]+)$') {
            $script:fakeInstruction = [Convert]::ToInt32($Matches[1],16); continue
        }
        if ($command -like 'format 0x%08x *drscan*') {
            $value = if ($script:fakeInstruction -eq 1) { if ($Scenario -eq 'wrong_id') {0x12345678} else {0x35c03} } else {if ($Scenario -eq 'wrong_dtm') {0x1061} else {0x1071}}
            $null = $output.AppendLine(('0x{0:x8}' -f $value)); continue
        }
        if ($command -match '^format 0x%08x \[hx_attach_read_dmi 0x(10|11)\]$') {
            $value = if ($Matches[1] -eq '10') {$script:fakeDmControl} elseif ($script:fakeDmiHalted) {0x000c0382} else {0x000c0c82}
            $null = $output.AppendLine(('0x{0:x8}' -f $value)); continue
        }
        if ($command -match '^hx_attach_scan 2 0x10 0x(00000001|80000001)$') {
            $script:fakeDmControl = [Convert]::ToInt64($Matches[1],16)
            $script:fakeDmiHalted = $Matches[1] -eq '80000001' -and $Scenario -ne 'not_halted'
            continue
        }
        if ($command -match '^format 0x%08x \[hx_attach_read_register 0x([0-9a-fA-F]+)\]$') {
            $number = [Convert]::ToInt32($Matches[1],16)
            $value = switch ($number) { 0x7b1 {0x600058} 0x1002 {0x800} 0x1001 {1} 0x7b0 {0x400000c3} 0x300 {33} 0x305 {35} 0x341 {36} 0x342 {37} 0x343 {38} default {throw 'Unexpected raw register.'} }
            if ($null -ne $snapshot -and $number -ne 0x7b0) {
                $index = switch ($number) { 0x7b1 {32} 0x1002 {2} 0x1001 {1} 0x300 {33} 0x305 {35} 0x341 {36} 0x342 {37} 0x343 {38} }
                $value = [uint32]$snapshot.Registers[$index]
            }
            if ($Scenario -eq 'zero_readback') {$value = if ($number -eq 0x300) {0x1800} else {0}}
            if ($Scenario -eq 'zero_pc_sp' -and $number -in @(0x7b1,0x1002)) {$value=0}
            $null = $output.AppendLine(('0x{0:x8}' -f $value)); continue
        }
        if ($command -eq 'halt') { continue }
        if ($command -eq 'targets') {
            $state = if ($Scenario -eq 'not_halted') {'running'} else {'halted'}
            $null = $output.AppendLine('0* riscv.cpu riscv little riscv.cpu ' + $state)
            continue
        }
        throw 'Unexpected fake control command.'
    }
    return $output.ToString()
}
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
    $client=$null; $request=''
    try {
        while($true) {
            if($null -eq $client -and $listener.Pending()) { $client=$listener.AcceptTcpClient(); $request=''; $client.SendTimeout=500 }
            if($null -ne $client) {
                if($client.GetStream().DataAvailable) {
                    $buffer=New-Object byte[] 8192
                    $count=$client.GetStream().Read($buffer,0,$buffer.Length)
                    $request += [Text.Encoding]::ASCII.GetString($buffer,0,$count)
                    $separator=$request.IndexOf([char]26)
                    if($separator -ge 0) {
                        $packet=$request.Substring(0,$separator)
                        $request=$request.Substring($separator+1)
                        if($packet -eq 'shutdown' -and $Scenario -ne 'cleanup_failure') {
                            $endBytes=[byte[]]@(26); $client.GetStream().Write($endBytes,0,1); break
                        }
                        if($packet -match '(?s)^set hx_rc \[catch \{capture \{(.*)\}\} hx_reply\]; format') {
                            $commands=$Matches[1]
                            try {$reply="0`n"+(Invoke-FakeControl $commands)} catch {$reply="1`nFake control error"}
                            $bytes=[Text.Encoding]::UTF8.GetBytes($reply+[char]26)
                            $client.GetStream().Write($bytes,0,$bytes.Length)
                        }
                    }
                } elseif($client.Client.Poll(0,[Net.Sockets.SelectMode]::SelectRead) -and $client.Available -eq 0) {
                    $client.Close(); $client=$null
                }
            }
            Start-Sleep -Milliseconds 10
        }
    } finally {if($null -ne $client){$client.Close()};$listener.Stop();$gdbListener.Stop()}
    exit 0
}
if ($Kind -ne 'Gdb') { throw 'Unknown fake backend kind.' }
$names = @('zero','ra','sp','gp','tp','t0','t1','t2','s0','s1','a0','a1','a2','a3','a4','a5','a6','a7','s2','s3','s4','s5','s6','s7','s8','s9','s10','s11','t3','t4','t5','t6',
    'pc','mstatus','mie','mtvec','mepc','mcause','mtval','mip')
$memoryRequests = 0
if ($Scenario -eq 'vendor_csr_names') { foreach ($index in @(34,36,37,38,39)) { $names[$index] = 'hx_' + $names[$index] } }
while ($null -ne ($line = [Console]::ReadLine())) {
    if ($line -notmatch '^(\d+)(-.+)$') { throw 'Malformed MI request.' }
    $token = $Matches[1]
    $command = $Matches[2]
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
        if ($Scenario -eq 'initial_context_mismatch' -and $index -eq 32) { $value = 0x60005c }
        if ($index -eq 2) { $value = 0x800 }
        if ($Scenario -eq 'zero_pc_sp' -and $index -in @(2,32)) { $value=0 }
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
