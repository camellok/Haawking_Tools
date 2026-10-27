/* Synthetic RV32 call frames with DWARF CFI. Not production startup code. */
    .section .text,"ax",@progbits
    .cfi_sections .debug_frame
    .option norvc
    .global fixture_root
    .type fixture_root,@function
fixture_root:
    .cfi_startproc
    .cfi_undefined ra
    addi sp, sp, -16
    sw s0, 8(sp)
    sw ra, 12(sp)
    addi s0, sp, 16
    .cfi_def_cfa s0, 0
    .cfi_offset s0, -8
    jal ra, fixture_middle
    .global fixture_root_return
fixture_root_return:
    j fixture_root_return
    .cfi_endproc
    .size fixture_root, .-fixture_root

    .global fixture_middle
    .type fixture_middle,@function
fixture_middle:
    .cfi_startproc
    addi sp, sp, -16
    sw s0, 8(sp)
    sw ra, 12(sp)
    addi s0, sp, 16
    .cfi_def_cfa s0, 0
    .cfi_offset ra, -4
    .cfi_offset s0, -8
    jal ra, fixture_leaf
    .global fixture_middle_return
fixture_middle_return:
    j fixture_middle_return
    .cfi_endproc
    .size fixture_middle, .-fixture_middle

    .global fixture_leaf
    .type fixture_leaf,@function
fixture_leaf:
    .cfi_startproc
    addi sp, sp, -16
    sw s0, 8(sp)
    sw ra, 12(sp)
    addi s0, sp, 16
    .cfi_def_cfa s0, 0
    .cfi_offset ra, -4
    .cfi_offset s0, -8
    .global fixture_stopped_pc
fixture_stopped_pc:
    j fixture_stopped_pc
    .cfi_endproc
    .size fixture_leaf, .-fixture_leaf
