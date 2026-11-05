function Read-HxSecurityWord($Context, [long]$Address) {
    $reply = Assert-HxMi $Context ('-interpreter-exec console "monitor mdw 0x{0:X8} 1"' -f $Address)
    $pattern = '(?im)^\s*(?:0x)?' + ('{0:x8}' -f $Address) + ':\s*(?:0x)?([0-9a-f]{8})\s*$'
    $match = [regex]::Match($reply.Console, $pattern)
    if (-not $match.Success) { throw 'DCSM read did not return exactly one expected word.' }
    return [Convert]::ToInt64($match.Groups[1].Value, 16)
}

function Test-HxSecurityOpen([long]$Control, $Metadata) {
    return ($Control -band $Metadata.OpenMask) -eq $Metadata.OpenMask
}

function Invoke-HxSecurity($Context) {
    Set-HxStage $Context 'Check DCSM protection'
    $metadata = $Context.Configuration.Profile.Security
    $records = $Context.Manifest.Security.Zones
    foreach ($zone in $metadata.Zones) {
        $control = Read-HxSecurityWord $Context ($zone.Base + 0x30)
        $records.Add([ordered]@{ Zone=$zone.Name; Before=('0x{0:X8}' -f $control); After=$null;
            Status=$(if (Test-HxSecurityOpen $control $metadata) {'AlreadyOpen'} else {'Protected'}); Attempted=$false })
    }
    Save-HxCapture $Context
    # Check every required credential before the first authentication write.
    foreach ($record in $records) {
        if ($record.Status -eq 'Protected' -and -not $Context.Configuration.Passwords.ContainsKey($record.Zone)) {
            throw ('DCSM ' + $record.Zone + ' is protected. Configure ATTACH_PASSWORD_FILE with this zone before capture. No unlock attempted.')
        }
    }
    if (@($records | Where-Object { $_.Status -eq 'Protected' }).Count -eq 0) { return }
    Set-HxStage $Context 'Authenticate DCSM'
    # Suppress both streams and host command logging until backend disposal.
    # This also covers delayed native echoes and errors during cleanup.
    $Context.SuppressBackendLogs = $true
    $Context.Manifest.Security.BackendLogsSuppressed = $true
    foreach ($backend in $Context.Backends) { $backend.Log.WriteLine('Backend logging disabled for credential confidentiality.'); $backend.Log.Flush() }
    try {
        for ($index = 0; $index -lt $metadata.Zones.Count; $index++) {
            $zone = $metadata.Zones[$index]; $record = $records[$index]
            if ($record.Status -eq 'AlreadyOpen') { continue }
            $record.Attempted = $true
            $record.Status = 'AuthenticationInProgress'
            Save-HxCapture $Context
            $link = Read-HxSecurityWord $Context $zone.Base
            $zsb = [long]$zone.OtpBase + 0x40
            for ($bit = [int]$metadata.LinkTopBit; $bit -ge 0; $bit--) {
                if (($link -band (1L -shl $bit)) -eq 0) {
                    $zsb = [long]$zone.OtpBase + ($bit + $metadata.LinkBias) * $metadata.LinkStride
                    break
                }
            }
            foreach ($offset in @(0x10,0x14,0x18,0x1c)) { $null = Read-HxSecurityWord $Context ($zsb + $offset) }
            for ($word = 0; $word -lt 4; $word++) {
                $command = '-interpreter-exec console "monitor mww 0x{0:X8} 0x{1}"' -f ($zone.Base + 0x20 + 4 * $word), $Context.Configuration.Passwords[$zone.Name][$word]
                $null = Assert-HxMi $Context $command
            }
            $control = Read-HxSecurityWord $Context ($zone.Base + 0x30)
            $record.After = '0x{0:X8}' -f $control
            if (-not (Test-HxSecurityOpen $control $metadata)) {
                $record.Status = 'Rejected'
                throw 'DCSM authentication was not confirmed.'
            }
            $record.Status = 'Unlocked'
            Save-HxCapture $Context
        }
        # GDB may have cached inaccessible registers during its initial connection.
        $null = Assert-HxMi $Context '-interpreter-exec console "maintenance flush register-cache"'
        $Context.RegisterRefreshRequired = $true
    } catch {
        foreach ($record in $records) { if ($record.Status -eq 'AuthenticationInProgress') { $record.Status = 'Failed' } }
        throw 'DCSM authentication failed or timed out. Capture stopped; no reset, erase or automatic retry was performed. Check local credentials and zone status.'
    } finally {
        $command = $null
        $Context.Configuration.Passwords.Clear()
    }
}
