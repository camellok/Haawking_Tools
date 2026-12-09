# Standard RISC-V System Bus Access, 32-bit only; no CPU execution.
proc hx_wait_sba {} {
    for {set n 0} {$n < 100} {incr n} {
        set status [hx_read_dmi 0x38]
        if {($status & 0x00200000) == 0} {
            if {($status & 0x00407000) != 0} {error "System bus access error"}
            return
        }
        runtest 100
    }
    error "System bus access busy timeout"
}
proc hx_read_bus_word {address} {
    # Clear debug bus error flags, access32, readonaddr, no auto increment/readondata.
    hx_dmi_scan 2 0x38 0x00547000
    hx_dmi_scan 2 0x39 $address
    hx_wait_sba
    return [hx_read_dmi 0x3c]
}
proc hx_write_bus_word {address value} {
    # access32, no implicit reads. Only maintained DCSM KEY addresses may be written.
    if {($address < 0x39420 || $address > 0x3942c) && ($address < 0x39470 || $address > 0x3947c)} {error "Memory write outside DCSM KEY allowlist"}
    if {($address & 3) != 0} {error "Unaligned DCSM KEY write"}
    hx_dmi_scan 2 0x38 0x00447000
    hx_dmi_scan 2 0x39 $address
    hx_dmi_scan 2 0x3c $value
    hx_wait_sba
}
