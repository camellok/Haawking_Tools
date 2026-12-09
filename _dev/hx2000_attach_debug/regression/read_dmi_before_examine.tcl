# Development probe: no reset, auth, program, resume, or architectural register write.
# DMI writes: optional dmactive=1 (no reset/halt/resume request), and
# COMMAND for Access Register reads (write=0, postexec=0).
# No OpenOCD target examine occurs until the explicitly marked comparison below.
proc hx_dmi_scan {op address data} {
    irscan riscv.cpu 0x11
    set request [expr {($address << 34) | (($data & 0xffffffff) << 2) | $op}]
    # drscan auto-detects radix; an explicit 0x prefix is required.
    drscan riscv.cpu 41 [format 0x%011x $request]
    runtest 20
    set reply [drscan riscv.cpu 41 0]
    set bits [expr "0x$reply"]
    if {($bits & 3) != 0} { error "DMI scan failed or busy; stop without automatic recovery" }
    return [expr {($bits >> 2) & 0xffffffff}]
}
proc hx_read_dmi {address} { return [hx_dmi_scan 1 $address 0] }
proc hx_read_register {number} {
    hx_dmi_scan 2 0x17 [expr {0x00220000 | $number}]
    set finished 0
    for {set n 0} {$n < 20} {incr n} {
        set status [hx_read_dmi 0x16]
        if {($status & 0x1000) == 0} {set finished 1; break}
        runtest 100
    }
    if {!$finished || ($status & 0x700) != 0} {error "Abstract register read failed or busy"}
    return [hx_read_dmi 0x04]
}
proc hx_raw_snapshot {phase} {
    irscan riscv.cpu 0x11
    set status [hx_read_dmi 0x11]
    echo [format "HX_RAW %s DMSTATUS=0x%08x DMCONTROL=0x%08x" $phase $status [hx_read_dmi 0x10]]
    if {($status & 0x200) == 0 || ($status & 0x80) == 0} {error "Hart not halted/authenticated; do not issue register read requests"}
    foreach {name number} {DPC 0x7b1 SP 0x1002 RA 0x1001 DCSR 0x7b0} {
        echo [format "HX_RAW %s %s=0x%08x" $phase $name [hx_read_register $number]]
    }
}
# The public template is cloned with -defer-examine by the PS wrapper.
# Prohibit the default scan-failure reset fallback during transport init.
proc jtag_init {} { jtag arp_init }
init
poll off
if {[riscv.cpu was_examined]} {error "Target unexpectedly examined before raw snapshot"}
irscan riscv.cpu 0x10
set dtmcs [drscan riscv.cpu 32 0]
set dtmvalue [expr "0x$dtmcs"]
echo [format "HX_RAW DTMCS=0x%08x" $dtmvalue]
if {(($dtmvalue >> 4) & 0x3f) != 7} {error "Unexpected DMI address width"}
irscan riscv.cpu 0x11
set initial_control [hx_read_dmi 0x10]
echo [format "HX_RAW INITIAL_DMCONTROL=0x%08x" $initial_control]
if {$initial_control == 0} {
    # Inactive DM returns zero for most registers; enable it without any hart request.
    hx_dmi_scan 2 0x10 1
    runtest 100
    echo "HX_RAW DM_ACTIVE_ENABLED_ONLY"
} elseif {($initial_control & 1) == 0} {error "Unexpected inactive DM control bits; stop"}
hx_raw_snapshot before_examine
echo "HX_RAW BEGIN_STANDARD_EXAMINE"
riscv.cpu arp_examine
hx_raw_snapshot after_examine
echo "HX_RAW END_COMPARISON"
shutdown
