# Standard DMI transactions, with explicit hexadecimal scan input.
proc hx_attach_scan {op address data} {
    irscan riscv.cpu 0x11
    set request [expr {($address << 34) | (($data & 0xffffffff) << 2) | $op}]
    drscan riscv.cpu 41 [format 0x%011x $request]
    runtest 20
    set reply [drscan riscv.cpu 41 0]
    set bits [expr "0x$reply"]
    if {($bits & 3) != 0} {error "DMI response failed or busy"}
    return [expr {($bits >> 2) & 0xffffffff}]
}

proc hx_attach_read_dmi {address} {
    return [hx_attach_scan 1 $address 0]
}

proc hx_attach_read_register {number} {
    # Access Register, 32-bit, transfer=1, write=0 and postexec=0.
    hx_attach_scan 2 0x17 [expr {0x00220000 | $number}]
    for {set attempt 0} {$attempt < 20} {incr attempt} {
        set status [hx_attach_read_dmi 0x16]
        if {($status & 0x1000) == 0} {
            if {($status & 0x700) != 0} {error "Abstract register read rejected"}
            return [hx_attach_read_dmi 0x04]
        }
        runtest 100
    }
    error "Abstract register read remained busy"
}
