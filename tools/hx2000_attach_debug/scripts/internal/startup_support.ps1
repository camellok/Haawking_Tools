function Read-HxAttachWord($Context, [string]$Command) {
    $reply = Invoke-HxMonitor $Context $Command
    if (-not $reply.Success -or $reply.Console.Trim() -notmatch '^0x([0-9a-fA-F]{8})$') {
        throw ('Direct attach read failed: ' + $Command)
    }
    return [Convert]::ToUInt32($Matches[1], 16)
}

function Initialize-HxDirectJtag($Context) {
    Set-HxStage $Context 'Synchronize JTAG TAP'
    $initial = [ordered]@{}
    $Context.Manifest.Connection.InitialContext = $initial
    $reply = Invoke-HxMonitor $Context 'poll off; riscv.cpu was_examined'
    if (-not $reply.Success -or $reply.Console.Trim() -ne '0') {
        throw 'Target was examined before direct attach initialization.'
    }
    $helper = Join-Path $PSScriptRoot 'attach_dmi.tcl'
    $archivedHelper = Join-Path $Context.Output 'configuration/attach_dmi.tcl'
    Copy-Item -LiteralPath $helper -Destination $archivedHelper
    $Context.Manifest.Connection.InitializationHelperSha256 = Get-HxSha256 $archivedHelper
    $reply = Invoke-HxMonitor $Context ([IO.File]::ReadAllText($archivedHelper))
    if (-not $reply.Success) { throw 'Cannot load direct DMI helpers.' }

    # Standard DAP_SWJ_Sequence: eight TMS-high clocks synchronize the TAP.
    # This bypasses the vendor TLR queue's additional first-connection halt frame.
    $reply = Invoke-HxMonitor $Context 'cmsis-dap cmd 0x12 0x08 0xFF'
    if (-not $reply.Success) { throw 'Direct TAP synchronization failed.' }
    $id = Read-HxAttachWord $Context 'irscan riscv.cpu 0x01; format 0x%08x [expr "0x[drscan riscv.cpu 32 0]"]'
    $initial.IdCode = '0x{0:X8}' -f $id
    Save-HxCapture $Context
    if ($id -ne $Context.Configuration.Profile.JtagAttach.ExpectedIdCode) {
        throw ('Unexpected JTAG IDCODE: ' + $initial.IdCode)
    }
    $dtm = Read-HxAttachWord $Context 'irscan riscv.cpu 0x10; format 0x%08x [expr "0x[drscan riscv.cpu 32 0]"]'
    $initial.Dtmcs = '0x{0:X8}' -f $dtm
    if (($dtm -band 0xf) -ne 1 -or (($dtm -shr 4) -band 0x3f) -ne $Context.Configuration.Profile.JtagAttach.DmiAddressBits -or
        ($dtm -band 0xc00) -ne 0) { throw 'Unexpected DTM address width or DMI error state.' }
    $control = Read-HxAttachWord $Context 'format 0x%08x [hx_attach_read_dmi 0x10]'
    $initial.DmControlBefore = '0x{0:X8}' -f $control
    $initial.DmStatusBefore = '0x{0:X8}' -f (Read-HxAttachWord $Context 'format 0x%08x [hx_attach_read_dmi 0x11]')
    Save-HxCapture $Context
    if ($control -notin @(0, 1, 0x80000001L)) { throw 'Unexpected initial DMCONTROL; direct attach stopped.' }

    Set-HxStage $Context 'Halt through standard DMI'
    $reply = Invoke-HxMonitor $Context 'hx_attach_scan 2 0x10 0x00000001'
    if (-not $reply.Success) { throw 'Debug module activation failed.' }
    $initial.DmStatusAfterActivation = '0x{0:X8}' -f (Read-HxAttachWord $Context 'format 0x%08x [hx_attach_read_dmi 0x11]')
    $reply = Invoke-HxMonitor $Context 'hx_attach_scan 2 0x10 0x80000001'
    if (-not $reply.Success) { throw 'Standard DMI halt request failed.' }
    $haltProgress = $Context.LastProgress
    do {
        $status = Read-HxAttachWord $Context 'format 0x%08x [hx_attach_read_dmi 0x11]'
        $Context.LastProgress = $haltProgress
        if (($status -band 0x380) -eq 0x380) { break }
        # Repeated running status is not effective progress and cannot extend the deadline.
        Update-HxProcesses $Context
        Start-Sleep -Milliseconds 20
    } while ($true)
    $Context.HaltConfirmed = $true
    Set-HxProgress $Context
    $initial.DmStatusHalted = '0x{0:X8}' -f $status
    Save-HxCapture $Context

    Set-HxStage $Context 'Read initial CPU context'
    foreach ($register in @(@{Name='pc'; Number=0x7b1}, @{Name='sp'; Number=0x1002},
        @{Name='ra'; Number=0x1001}, @{Name='dcsr'; Number=0x7b0}, @{Name='mstatus'; Number=0x300},
        @{Name='mtvec'; Number=0x305}, @{Name='mepc'; Number=0x341},
        @{Name='mcause'; Number=0x342}, @{Name='mtval'; Number=0x343})) {
        $value = Read-HxAttachWord $Context ('format 0x%08x [hx_attach_read_register 0x{0:X4}]' -f $register.Number)
        $initial[$register.Name] = '0x{0:X8}' -f $value
        Save-HxCapture $Context
    }
    $reply = Invoke-HxMonitor $Context 'riscv.cpu arp_examine'
    if (-not $reply.Success) { throw 'Target examine after standard DMI halt failed.' }
}
