function ConvertTo-HxNativeArgument([string]$Value) {
    if ($Value -eq '') { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    $escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
    return '"' + $escaped + '"'
}

function ConvertFrom-HxCString([string]$Text) {
    $builder = New-Object Text.StringBuilder
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $ch = $Text[$i]
        if ($ch -ne '\') { $null = $builder.Append($ch); continue }
        $i++
        if ($i -ge $Text.Length) { throw 'Incomplete MI escape.' }
        $ch = $Text[$i]
        switch -CaseSensitive ($ch) {
            'n' { $null = $builder.Append("`n") }
            'r' { $null = $builder.Append("`r") }
            't' { $null = $builder.Append("`t") }
            'b' { $null = $builder.Append([char]8) }
            'f' { $null = $builder.Append([char]12) }
            'v' { $null = $builder.Append([char]11) }
            'a' { $null = $builder.Append([char]7) }
            'e' { $null = $builder.Append([char]27) }
            '"' { $null = $builder.Append('"') }
            '\' { $null = $builder.Append('\') }
            default {
                if ($ch -cmatch '[0-7]') {
                    $digits = [string]$ch
                    while ($digits.Length -lt 3 -and ($i + 1) -lt $Text.Length -and $Text[$i + 1] -cmatch '[0-7]') { $i++; $digits += $Text[$i] }
                    $null = $builder.Append([char][Convert]::ToInt32($digits, 8))
                } else { throw 'Unsupported MI escape.' }
            }
        }
    }
    return $builder.ToString()
}

function Get-HxMiString([string]$Payload, [string]$Key) {
    $pattern = '(?:^|[,\{])' + [regex]::Escape($Key) + '="((?:\\.|[^"\\])*)"'
    $match = [regex]::Match($Payload, $pattern)
    if (-not $match.Success) { return $null }
    return ConvertFrom-HxCString $match.Groups[1].Value
}

function Get-HxRegisterNames([string]$Payload) {
    $field = [regex]::Match($Payload, '(?:^|,)register-names=\[')
    if (-not $field.Success) { throw 'Register names were not returned.' }
    $position = $field.Index + $field.Length
    $names = New-Object 'System.Collections.Generic.List[string]'
    while ($position -lt $Payload.Length) {
        if ($Payload[$position] -eq ']') { return ,$names.ToArray() }
        if ($Payload[$position] -ne '"') { throw 'Malformed MI register-name list.' }
        $position++
        $start = $position
        while ($position -lt $Payload.Length -and $Payload[$position] -ne '"') {
            if ($Payload[$position] -eq '\') { $position++ }
            $position++
        }
        if ($position -ge $Payload.Length) { throw 'Unterminated MI register name.' }
        $names.Add((ConvertFrom-HxCString $Payload.Substring($start, $position - $start)))
        $position++
        if ($position -lt $Payload.Length -and $Payload[$position] -eq ',') { $position++ }
        elseif ($position -ge $Payload.Length -or $Payload[$position] -ne ']') { throw 'Invalid MI list separator.' }
    }
    throw 'Incomplete MI register-name list.'
}

function Update-HxStatus($Context, [switch]$Force) {
    $now = $Context.Clock.ElapsedMilliseconds
    if (-not $Force -and ($now - $Context.LastUi) -lt 1000) { return }
    $Context.LastUi = $now
    $Context.UiUpdates++
    $idle = [Math]::Max(0, [Math]::Floor(($now - $Context.LastProgress) / 1000))
    $remaining = [Math]::Max(0, $Context.TimeoutSeconds - $idle)
    $status = '{0} | {1}/{2} bytes | elapsed {3}s | idle {4}s, timeout in {5}s' -f $Context.Stage, $Context.ReadBytes, $Context.TotalBytes, [Math]::Floor($now / 1000), $idle, $remaining
    $percent = -1
    if ($Context.Stage -eq 'Read SRAM' -and $Context.TotalBytes -gt 0) { $percent = [int](100 * $Context.ReadBytes / $Context.TotalBytes) }
    try { Write-Progress -Id 1 -Activity 'HX2000 capture' -Status $status -PercentComplete $percent } catch { Write-Host $status }
    if (($now - $Context.LastTextUi) -ge 5000) { Write-Host $status; $Context.LastTextUi = $now }
}

function Set-HxStage($Context, [string]$Stage) {
    $Context.Stage = $Stage
    Write-Host ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Stage)
    Update-HxStatus $Context -Force
}

function Set-HxProgress($Context) { $Context.LastProgress = $Context.Clock.ElapsedMilliseconds }

function Start-HxManagedProcess($Context, [string]$Kind, [string]$FileName, [string[]]$Arguments) {
    $spec = [pscustomobject]@{ FileName=$FileName; Arguments=$Arguments }
    # Private test injection: the shipped CLI never accepts a backend script/config.
    if ($null -ne $script:HxProcessFactory) { $spec = & $script:HxProcessFactory $Kind $FileName $Arguments }
    $process = New-Object Diagnostics.Process
    $process.StartInfo.FileName = $spec.FileName
    $process.StartInfo.Arguments = (@($spec.Arguments | ForEach-Object { ConvertTo-HxNativeArgument ([string]$_) }) -join ' ')
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    $process.StartInfo.RedirectStandardInput = $true
    $process.StartInfo.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)
    $process.StartInfo.StandardErrorEncoding = New-Object Text.UTF8Encoding($false)
    $process.StartInfo.WorkingDirectory = $Context.Output
    $log = New-Object IO.StreamWriter((Join-Path $Context.Output ('logs/' + $Kind + '.log')), $false, (New-Object Text.UTF8Encoding($false)))
    try { $null = $process.Start() }
    catch { $log.Dispose(); $process.Dispose(); throw }
    $backend = [pscustomobject]@{ Kind=$Kind; Process=$process; Log=$log; OutTask=$process.StandardOutput.ReadLineAsync();
        ErrTask=$process.StandardError.ReadLineAsync(); Text=(New-Object Text.StringBuilder); Console=(New-Object Text.StringBuilder);
        PendingToken=''; PendingResult=$null; Ready=$false; Disposed=$false }
    $Context.Backends.Add($backend)
    return $backend
}

function Read-HxLine($Context, $Backend, [string]$Line, [string]$Stream) {
    if (-not ($Context.PSObject.Properties['SuppressBackendLogs'] -and $Context.SuppressBackendLogs)) {
        $Backend.Log.WriteLine(('{0:o} {1} {2}' -f [DateTime]::UtcNow, $Stream, $Line))
    }
    if ($Backend.Kind.EndsWith('Version') -and $Backend.Text.Length -lt 65536) { $null = $Backend.Text.AppendLine($Line) }
    if ($Backend.Kind -ne 'Gdb' -or $Stream -ne 'stdout') { return }
    if ($Line -match '^(\d+)\^([a-z-]+)(?:,(.*))?$') {
        if ($Matches[1] -eq $Backend.PendingToken) {
            $Backend.PendingResult = [pscustomobject]@{ Class=$Matches[2]; Payload=$Matches[3] }
        }
    } elseif ($Line -match '^[~@&]"((?:\\.|[^"\\])*)"$' -and $Backend.Console.Length -lt 65536) {
        $decoded = ConvertFrom-HxCString $Matches[1]
        $length = [Math]::Min($decoded.Length, 65536 - $Backend.Console.Length)
        $null = $Backend.Console.Append($decoded.Substring(0, $length))
    }
}

function Update-HxProcesses($Context, [switch]$IgnoreTimeout) {
    foreach ($backend in $Context.Backends) {
        if ($backend.Disposed) { continue }
        for ($i = 0; $i -lt 250 -and $null -ne $backend.OutTask -and $backend.OutTask.IsCompleted; $i++) {
            $line = $backend.OutTask.GetAwaiter().GetResult()
            if ($null -eq $line) { $backend.OutTask = $null; break }
            Read-HxLine $Context $backend $line 'stdout'
            $backend.OutTask = $backend.Process.StandardOutput.ReadLineAsync()
        }
        for ($i = 0; $i -lt 250 -and $null -ne $backend.ErrTask -and $backend.ErrTask.IsCompleted; $i++) {
            $line = $backend.ErrTask.GetAwaiter().GetResult()
            if ($null -eq $line) { $backend.ErrTask = $null; break }
            Read-HxLine $Context $backend $line 'stderr'
            $backend.ErrTask = $backend.Process.StandardError.ReadLineAsync()
        }
        $backend.Log.Flush()
    }
    Update-HxStatus $Context
    if (-not $IgnoreTimeout -and ($Context.Clock.ElapsedMilliseconds - $Context.LastProgress) -ge (1000L * $Context.TimeoutSeconds)) {
        throw (New-Object TimeoutException('No effective progress within the configured limit.'))
    }
}

function Get-HxVersion($Context, [string]$Kind, [string]$Path) {
    $backend = Start-HxManagedProcess $Context $Kind $Path @('--version')
    while ($true) {
        Update-HxProcesses $Context
        if ($backend.Process.HasExited -and $null -eq $backend.OutTask -and $null -eq $backend.ErrTask) { break }
        Start-Sleep -Milliseconds 20
    }
    if ($backend.Process.ExitCode -ne 0) { throw "Cannot query $Kind (exit $($backend.Process.ExitCode))." }
    Set-HxProgress $Context
    return $backend.Text.ToString().Trim()
}

function Invoke-HxMi($Context, [string]$Command, [switch]$Cleanup) {
    $backend = $Context.Gdb
    if ($null -eq $backend -or $backend.Process.HasExited) { throw 'GDB exited before the next command.' }
    $Context.NextToken++
    $backend.PendingToken = [string]$Context.NextToken
    $backend.PendingResult = $null
    $null = $backend.Console.Clear()
    $private = $Context.PSObject.Properties['SuppressBackendLogs'] -and $Context.SuppressBackendLogs
    if (-not $private) { $backend.Log.WriteLine(('HOST ' + $backend.PendingToken + $Command)) }
    $backend.Process.StandardInput.WriteLine($backend.PendingToken + $Command)
    $backend.Process.StandardInput.Flush()
    $cleanupStart = $Context.Clock.ElapsedMilliseconds
    while ($true) {
        Update-HxProcesses $Context -IgnoreTimeout:$Cleanup
        if ($null -ne $backend.PendingResult) {
            $result = $backend.PendingResult
            return [pscustomobject]@{ Success=($result.Class -in @('done','connected','exit')); Class=$result.Class;
                Payload=$result.Payload; Console=$backend.Console.ToString() }
        }
        if ($backend.Process.HasExited) {
            if ($private) { throw 'GDB exited during a private backend operation.' }
            throw "GDB exited while executing $Command"
        }
        if ($Cleanup -and ($Context.Clock.ElapsedMilliseconds - $cleanupStart) -ge 1000) { throw 'GDB cleanup response timed out.' }
        Start-Sleep -Milliseconds 20
    }
}

function Assert-HxMi($Context, [string]$Command) {
    $result = Invoke-HxMi $Context $Command
    if (-not $result.Success) {
        if ($Context.PSObject.Properties['SuppressBackendLogs'] -and $Context.SuppressBackendLogs) { throw 'Private backend operation failed.' }
        throw ('GDB command failed: ' + (Get-HxMiString $result.Payload 'msg'))
    }
    Set-HxProgress $Context
    return $result
}

function Test-HxHalt($Context) {
    $Context.HaltConfirmed = $false
    $halt = Invoke-HxMonitor $Context 'halt'
    if (-not $halt.Success) { throw 'Target halt command failed.' }
    $result = Invoke-HxMonitor $Context 'targets'
    if (-not $result.Success) { throw 'Target state query failed.' }
    $name = [regex]::Escape($Context.Configuration.Profile.TargetName)
    if ($result.Console -notmatch ('(?m)\b' + $name + '\b[^\r\n]*\bhalted\s*$')) { throw 'The selected target was not confirmed halted.' }
    $Context.HaltConfirmed = $true
}

function Invoke-HxMonitor($Context, [string]$Command) {
    # Tcl control does not establish a GDB connection or read protected core registers.
    # All callers supply maintained commands and validated numeric literals.
    if (-not $Context.PSObject.Properties['ControlClient']) { $Context | Add-Member -NotePropertyName ControlClient -NotePropertyValue $null }
    if ($null -eq $Context.ControlClient) {
        $Context.ControlClient = New-Object Net.Sockets.TcpClient
        $client = $Context.ControlClient
        $connect = $client.BeginConnect('127.0.0.1', $Context.TclPort, $null, $null)
        while (-not $connect.IsCompleted) { Update-HxProcesses $Context; Start-Sleep -Milliseconds 20 }
        $client.EndConnect($connect)
        $client.SendTimeout = 1000
    }
    $client = $Context.ControlClient
        $request = 'set hx_rc [catch {capture {' + $Command + '}} hx_reply]; format "%d\n%s" $hx_rc $hx_reply'
        $bytes = [Text.Encoding]::ASCII.GetBytes($request + [char]26)
        $stream = $client.GetStream()
        $stream.Write($bytes, 0, $bytes.Length)
        $buffer = New-Object byte[] 4096
        $reply = New-Object Text.StringBuilder
        while ($true) {
            $read = $stream.ReadAsync($buffer, 0, $buffer.Length)
            while (-not $read.IsCompleted) { Update-HxProcesses $Context; Start-Sleep -Milliseconds 20 }
            $count = $read.GetAwaiter().GetResult()
            if ($count -eq 0) { throw 'Control connection closed before its response.' }
            $null = $reply.Append([Text.Encoding]::UTF8.GetString($buffer, 0, $count))
            if ($reply.Length -gt 65536) { throw 'Control response exceeded its limit.' }
            if ($reply.ToString().IndexOf([char]26) -ge 0) { break }
        }
        $text = $reply.ToString().TrimEnd([char]26).Replace("`r",'')
        # Vendor commands can propagate negative Jim return codes (e.g. -4).
        # Only zero means success; preserve valid failure responses for callers.
        $match = [regex]::Match($text, '^(-?\d+)\n(.*)$', [Text.RegularExpressions.RegexOptions]::Singleline)
        if (-not $match.Success) { throw 'Malformed control response.' }
        Set-HxProgress $Context
        return [pscustomobject]@{ Success=($match.Groups[1].Value -eq '0'); Console=$match.Groups[2].Value }
}

function Stop-HxBackends($Context) {
    $clean = $true
    $diagnostics=New-Object 'System.Collections.Generic.List[object]'
    if ($null -ne $Context.Gdb -and -not $Context.Gdb.Process.HasExited) {
        if ($Context.Connected) {
            try {
                $reply = Invoke-HxMi $Context '-target-disconnect' -Cleanup
                if (-not $reply.Success) { $clean = $false; $diagnostics.Add(@{Step='GdbDisconnect';Status='Rejected'}) }
            } catch { $clean = $false; $diagnostics.Add(@{Step='GdbDisconnect';Status='Exception'}) }
        }
        try { $null = Invoke-HxMi $Context '-gdb-exit' -Cleanup } catch { $clean = $false; $diagnostics.Add(@{Step='GdbExit';Status='Exception'}) }
    }
    if ($null -ne $Context.OpenOcd -and -not $Context.OpenOcd.Process.HasExited) {
        $client = if ($Context.PSObject.Properties['ControlClient'] -and $null -ne $Context.ControlClient) {
            $Context.ControlClient
        } else { New-Object Net.Sockets.TcpClient }
        try {
            if (-not $client.Connected) {
                $connection = $client.BeginConnect('127.0.0.1', $Context.TclPort, $null, $null)
                if (-not $connection.AsyncWaitHandle.WaitOne(500)) { throw 'Control port did not respond.' }
                $client.EndConnect($connection)
            }
            $client.SendTimeout = 500
            $client.ReceiveTimeout = 500
            $bytes = [Text.Encoding]::ASCII.GetBytes('shutdown' + [char]26)
            $client.GetStream().Write($bytes, 0, $bytes.Length)
            # Let Tcl consume shutdown and finish its reply before closing the socket.
            # A peer close here can race the vendor's final write and produce a nonzero exit.
            try { $null = $client.GetStream().ReadByte() } catch { }
        } catch { $clean = $false; $diagnostics.Add(@{Step='OpenOcdShutdown';Status='Exception'}) }
        finally {
            $client.Close()
            if ($Context.PSObject.Properties['ControlClient']) { $Context.ControlClient=$null }
        }
    }
    $deadline = $Context.Clock.ElapsedMilliseconds + 2000
    while ($Context.Clock.ElapsedMilliseconds -lt $deadline) {
        try { Update-HxProcesses $Context -IgnoreTimeout } catch { $clean = $false }
        $alive = @($Context.Backends | Where-Object { -not $_.Process.HasExited })
        if ($alive.Count -eq 0) { break }
        Start-Sleep -Milliseconds 20
    }
    foreach ($backend in $Context.Backends) {
        try {
            if (-not $backend.Process.HasExited) {
                $clean = $false
                $diagnostics.Add(@{Step=$backend.Kind;Status='ForcedTermination'})
                $backend.Process.Kill()
                $null = $backend.Process.WaitForExit(500)
            }
            if ($backend.Kind -eq 'OpenOcd' -and $backend.Process.HasExited -and $backend.Process.ExitCode -ne 0) { $clean = $false }
            if ($backend.Process.HasExited) { $diagnostics.Add(@{Step=$backend.Kind;Status='Exited';ExitCode=$backend.Process.ExitCode}) }
        } catch { $clean = $false }
    }
    try { Update-HxProcesses $Context -IgnoreTimeout } catch { $clean = $false }
    foreach ($backend in $Context.Backends) {
        try { $backend.Log.Dispose() } catch { $clean = $false }
        try { $backend.Process.Dispose() } catch { $clean = $false }
        $backend.Disposed = $true
    }
    if ($Context.PSObject.Properties['ControlClient'] -and $null -ne $Context.ControlClient) {
        $Context.ControlClient.Close()
        $Context.ControlClient=$null
    }
    if ($Context.PSObject.Properties['Manifest']) { $Context.Manifest.CleanupDiagnostics=$diagnostics.ToArray() }
    return $clean
}
