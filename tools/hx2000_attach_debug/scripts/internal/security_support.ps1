function Read-HxSecurityWord($Context, [long]$Address) {
    $reply = Invoke-HxMonitor $Context ('mdw 0x{0:X8} 1' -f $Address)
    if (-not $reply.Success) { throw 'DCSM read failed.' }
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
        $records.Add([ordered]@{ Zone=$zone.Name; Before=('0x{0:X8}' -f $control); AfterLatch=$null; After=$null; LinkPointer=$null; ZsbAddress=$null;
            Status=$(if (Test-HxSecurityOpen $control $metadata) {'AlreadyOpen'} else {'Protected'}); Attempted=$false })
    }
    Save-HxCapture $Context
    if (@($records | Where-Object { $_.Status -eq 'Protected' }).Count -eq 0) { return }
    Set-HxStage $Context 'Authenticate DCSM'
    # Suppress both streams and host command logging until backend disposal.
    # This also covers delayed native echoes and errors during cleanup.
    $Context.SuppressBackendLogs = $true
    $Context.Manifest.Security.BackendLogsSuppressed = $true
    foreach ($backend in $Context.Backends) { $backend.Log.WriteLine('Backend logging disabled for credential confidentiality.'); $backend.Log.Flush() }
    $credentialError = $null
    try {
        # Host attach cannot assume that boot ROM has loaded OTP shadow pointers.
        # The vendor debugger reads all three physical pointers before using LINKPOINTER.
        foreach ($zone in $metadata.Zones) {
            foreach ($offset in $metadata.OtpLinkOffsets) { $null = Read-HxSecurityWord $Context ($zone.OtpBase + $offset) }
        }
        foreach ($zone in $metadata.Zones) {
            foreach ($offset in $zone.OtpSetupOffsets) { $null = Read-HxSecurityWord $Context ($zone.OtpBase + $offset) }
        }
        for ($index = 0; $index -lt $metadata.Zones.Count; $index++) {
            $zone = $metadata.Zones[$index]; $record = $records[$index]
            $link = Read-HxSecurityWord $Context $zone.Base
            $record.LinkPointer = '0x{0:X8}' -f $link
            $zsb = [long]$zone.OtpBase + 0x40
            for ($bit = [int]$metadata.LinkTopBit; $bit -ge 0; $bit--) {
                if (($link -band (1L -shl $bit)) -eq 0) {
                    $zsb = [long]$zone.OtpBase + ($bit + $metadata.LinkBias) * $metadata.LinkStride
                    break
                }
            }
            $record.ZsbAddress = '0x{0:X8}' -f $zsb
        }
        # Native ordering is cross-zone: configurations of BOTH zones, then
        # password latches of BOTH zones, before any KEY write. Keep the latch
        # reads in one control request; never expose their returned words.
        $latchCommands = @()
        foreach ($field in @('ZsbConfigOffsets','ZsbPasswordOffsets')) {
            for ($index=0; $index -lt $records.Count; $index++) {
                $record=$records[$index]; $zone=$metadata.Zones[$index]
                $zsb = [Convert]::ToInt64($record.ZsbAddress.Substring(2),16)
                # HX2800137 has different ZSB configuration fields per zone.
                $offsets = if ($zone.ContainsKey($field)) { $zone[$field] } else { $metadata[$field] }
                if ($field -eq 'ZsbPasswordOffsets' -and
                    $metadata.ContainsKey('ReloadOtpLinkPointersBeforePassword') -and $metadata.ReloadOtpLinkPointersBeforePassword) {
                    foreach ($offset in $metadata.OtpLinkOffsets) { $latchCommands += 'mdw 0x{0:X8} 1' -f ($zone.OtpBase+$offset) }
                }
                foreach ($offset in $offsets) { $latchCommands += 'mdw 0x{0:X8} 1' -f ($zsb+$offset) }
            }
        }
        $latchReply = Invoke-HxMonitor $Context ($latchCommands -join '; ')
        if (-not $latchReply.Success) { throw 'DCSM latch initialization failed.' }
        for ($index=0; $index -lt $metadata.Zones.Count; $index++) {
            $control = Read-HxSecurityWord $Context ($metadata.Zones[$index].Base+0x30)
            $record = $records[$index]
            $record.AfterLatch = '0x{0:X8}' -f $control
            $record.Status = if (Test-HxSecurityOpen $control $metadata) {'AlreadyOpen'} else {'Protected'}
        }
        Save-HxCapture $Context
        # Only now are security shadows valid. Require all necessary keys before
        # the first write, but allow password-free capture of zones opened by reads.
        foreach ($record in $records) {
            if ($record.Status -eq 'Protected' -and -not $Context.Configuration.Passwords.ContainsKey($record.Zone)) {
                $credentialError = 'DCSM ' + $record.Zone + ' is protected. Configure ATTACH_' + $record.Zone.ToUpperInvariant() + '_KEY0..3 in the user cfg. No KEY write attempted.'
                throw $credentialError
            }
        }
        for ($index=0; $index -lt $metadata.Zones.Count; $index++) {
            $zone=$metadata.Zones[$index]; $record=$records[$index]
            if ($record.Status -eq 'AlreadyOpen') { $record.After=$record.AfterLatch; continue }
            $record.Attempted=$true; $record.Status='AuthenticationInProgress'
            Save-HxCapture $Context
            $keyCommands=@()
            for ($word = 0; $word -lt 4; $word++) {
                $keyCommands += 'mww 0x{0:X8} 0x{1}' -f ($zone.Base+0x20+4*$word),$Context.Configuration.Passwords[$zone.Name][$word]
            }
            $keyReply = Invoke-HxMonitor $Context ($keyCommands -join '; ')
            if (-not $keyReply.Success) { throw 'DCSM KEY write failed.' }
            $control = Read-HxSecurityWord $Context ($zone.Base + 0x30)
            $record.After = '0x{0:X8}' -f $control
            if (-not (Test-HxSecurityOpen $control $metadata)) {
                $record.Status = 'Rejected'
                throw 'DCSM authentication was not confirmed.'
            }
            $record.Status = 'Unlocked'
            Save-HxCapture $Context
        }
        $Context.RegisterRefreshRequired = $true
    } catch {
        foreach ($record in $records) { if ($record.Status -eq 'AuthenticationInProgress') { $record.Status = 'Failed' } }
        if ($credentialError) { throw $credentialError }
        throw 'DCSM authentication failed or timed out. Capture stopped; no reset, erase or automatic retry was performed. Check zone status and vendor authentication prerequisites.'
    } finally {
        $command = $null
        $keyCommands = $null; $keyReply = $null; $latchCommands = $null; $latchReply = $null
        $Context.Configuration.Passwords.Clear()
    }
}
