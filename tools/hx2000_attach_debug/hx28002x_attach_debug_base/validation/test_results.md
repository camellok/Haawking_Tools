# HX280025 验证记录

**当前调试链在 GDB Attach 时是否执行任何 Reset：UNKNOWN。**

当前仅进行离线开发检查，未连接板卡、未烧写固件、未执行 Attach。

| Test | 目标状态 | Attach | 无 Reset | CSR | RAM 保留 | Stack |
| --- | --- | --- | --- | --- | --- | --- |
| A | 正常运行 | UNKNOWN | UNKNOWN | UNKNOWN | UNKNOWN | UNKNOWN |
| B | 主动死循环 | UNKNOWN | UNKNOWN | UNKNOWN | UNKNOWN | UNKNOWN |
| C | Trap Handler | UNKNOWN | UNKNOWN | UNKNOWN | UNKNOWN | UNKNOWN |
| D | Illegal Instruction | UNKNOWN | UNKNOWN | mcause/mepc UNKNOWN | UNKNOWN | UNKNOWN |

每次执行补充日期、板卡/芯片版本、Probe/固件、transport、供电、模式、ELF SHA256、server 日志与采集目录。记录连接前后复位证据、所有 CSR 的可读性、g_trap_entered、故障指令地址、栈边界与 bt 结果。

非法指令预期 mcause 中断位为 0、异常码为 2，mepc 指向 fault_illegal_instruction；mtval 的实现行为需记录实际值，不强制推断。只有证据充分的单项才能填写 PASS。静态 cfg 未包含 reset 不等于板上无复位。

离线检查结果另见 `offline_verification.md`；它不能替代本矩阵。
