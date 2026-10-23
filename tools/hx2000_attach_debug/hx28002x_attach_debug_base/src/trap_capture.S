/* HX280025 RV32 trap snapshot. mscratch must point at g_trap_frame beforehand. */
    .section .text.faultTrapEntry,"ax",@progbits
    .balign 4
    .global faultTrapEntry
    .type faultTrapEntry,@function
    .option push
    .option norelax
faultTrapEntry:
    csrrw t0, mscratch, t0
    sw zero, 0(t0)
    sw x1, 4(t0)
    sw x2, 8(t0)
    sw x3, 12(t0)
    sw x4, 16(t0)
    sw x6, 24(t0)
    sw x7, 28(t0)
    sw x8, 32(t0)
    sw x9, 36(t0)
    sw x10, 40(t0)
    sw x11, 44(t0)
    sw x12, 48(t0)
    sw x13, 52(t0)
    sw x14, 56(t0)
    sw x15, 60(t0)
    sw x16, 64(t0)
    sw x17, 68(t0)
    sw x18, 72(t0)
    sw x19, 76(t0)
    sw x20, 80(t0)
    sw x21, 84(t0)
    sw x22, 88(t0)
    sw x23, 92(t0)
    sw x24, 96(t0)
    sw x25, 100(t0)
    sw x26, 104(t0)
    sw x27, 108(t0)
    sw x28, 112(t0)
    sw x29, 116(t0)
    sw x30, 120(t0)
    sw x31, 124(t0)
    csrr t1, mscratch
    sw t1, 20(t0)
    csrr t1, mcause
    sw t1, 128(t0)
    csrr t1, mepc
    sw t1, 132(t0)
    csrr t1, mtval
    sw t1, 136(t0)
    csrr t1, mstatus
    sw t1, 140(t0)
    la t1, g_saved_mcause
    lw t2, 128(t0)
    sw t2, 0(t1)
    la t1, g_saved_mepc
    lw t2, 132(t0)
    sw t2, 0(t1)
    la t1, g_saved_mtval
    lw t2, 136(t0)
    sw t2, 0(t1)
    la t1, g_saved_mstatus
    lw t2, 140(t0)
    sw t2, 0(t1)

    csrw mscratch, t0
    fence rw, rw
    la t1, g_trap_entered
    li t2, 1
    sw t2, 0(t1)
    .global faultTrapLoop
faultTrapLoop:
    j faultTrapLoop
    .size faultTrapEntry, .-faultTrapEntry
    .option pop
