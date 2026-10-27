# GDB 现场命令

使用与固件架构兼容的实际 GDB，`-nx` 跳过用户初始化脚本；`file` 仅加载本地符号，不等于 `load`。

```gdb
target remote 127.0.0.1:3333
monitor halt
info registers
info all-registers
p/x $pc
p/x $ra
p/x $sp
p/x $gp
p/x $tp
p/x $mcause
p/x $mepc
p/x $mtval
p/x $mstatus
p/x $mtvec
p/x $mie
p/x $mip
```

`info registers` 检查 ra/sp/gp/tp、t0–t6、s0–s11、a0–a7。某 CSR 不可读不代表值为零；记录报错并检查 `info all-registers` 及 server 暴露方式，不猜测厂商自定义名称。

```gdb
p/x g_attach_magic
p/x g_runtime_counter
p/x g_fault_marker
p/x g_trap_entered
p/x g_trap_frame
p/x g_saved_mepc
x/8i $pc
x/8i g_saved_mepc
info symbol g_saved_mepc
bt
bt full
info frame
info locals
info args
```

仅在 g_trap_entered == 1 时将快照视为完成；gpr[2] 是故障 SP，gpr[1] 是原 RA。实时 t0/t1/t2 与快照可能不同，禁止把这些实时值当作故障原值。

栈读取先确认芯片边界。例如 HX280025 参考栈 `[0,0x1000)` 中，读取上界不能超过 0x1000。优先使用包装脚本的边界检查；手动 `x/128wx $sp` 或 `$sp+0x400` 不保证安全。

记录日志使用 `set logging file <新文件>`、`set logging enabled on/off`；原始二进制用 `dump binary memory <文件> <起始> <排他结束>`。这些是主机文件写入，不是目标内存写入。

不要执行 `load`、`run`、`start`、`continue`、`step`、`next`、`call`，也不要 `set $pc/$sp/$ra` 或给目标变量赋值。禁止通过强制恢复寄存器来制造成功的 bt。
