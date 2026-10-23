# Flat command list: collect_context.ps1 passes each line as a separate -ex.
# This keeps going after an unsupported CSR without requiring GDB Python.
# For manual use: load the exact ELF, connect target remote, then source this file.
# A manual source stops at its first error; enter later reads individually.
set pagination off
set print pretty on
set trace-commands on
set remotetimeout 20
monitor halt
monitor targets
echo \n===== LIVE REGISTERS (AFTER HALT) =====\n
info registers
info all-registers
echo \n===== MACHINE CSR (LIVE) =====\n
p/x $mcause
p/x $mepc
p/x $mtval
p/x $mstatus
p/x $mtvec
p/x $mie
p/x $mip
echo \n===== FIRMWARE MARKERS / SNAPSHOT =====\n
p/x g_attach_magic
p/x g_runtime_counter
p/x g_fault_marker
p/x g_test_mode
p/x g_fault_progress
p/x g_unexpected_return
p/x g_reset_cause_at_start
p/x g_trap_entered
p/x g_saved_mcause
p/x g_saved_mepc
p/x g_saved_mtval
p/x g_saved_mstatus
p/x g_trap_frame
p g_attach_build_id
echo \n===== INSTRUCTIONS / UNWIND (MAY FAIL) =====\n
x/8i $pc
x/8i $mepc
x/8i g_saved_mepc
bt
bt full
info frame
echo \n===== CAPTURE COMPLETE: TARGET REMAINS HALTED =====\n
