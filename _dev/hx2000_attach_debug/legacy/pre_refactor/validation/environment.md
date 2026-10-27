# HX280025 实验环境

| 项目 | 当前依据 |
| --- | --- |
| IDE | 用户确认 D:/Haawking-IDE-2.3.17 |
| 芯片配置 | 工程 .haawking/.cproject：HXS320F280025C EDD / DSC280025C_EDD |
| 实际板卡/芯片硅版本 | UNKNOWN，未连接硬件 |
| 编译器 | haawking-tools/compiler/Haawking-RISCV-LLVM/bin/riscv32-haawking-elf-gcc.exe；clang 13.0.1 / Haawking LLVM 10104 Beta1 |
| ISA / ABI | 工程 RV32、M/F/C、厂商 1p2；参考生成命令 rv32imfc_xhaawkaa1p0_xhaawkab1p0_xhaawkac1p0 / ilp32f，需结合构建日志 |
| GDB | haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe；12.1，无 Python |
| Debug Server | haawking-tools/openocd/bin/openocd.exe；V2.5.32 |
| Probe | 配置 cmsis-dap；实际型号/固件/序列号 UNKNOWN |
| Transport | 原 cfg 为 JTAG；独立入口可显式选择 jtag/cjtag，实际接线 UNKNOWN |
| GDB endpoint | 127.0.0.1:3333，可参数覆盖 |
| 独立 cfg | config/attach_only.cfg，与 IDE haawking.cfg 分开 |
| 供电与复位线 | UNKNOWN，要求外部稳定供电并实测连接行为 |
| 安全状态 | UNKNOWN，不在 Attach 中执行解锁 |

LLVM 目录中的同名前缀 GDB 在本机版本查询未产生正常输出，因此入口使用 GCC 目录中已确认可运行的 GDB 12.1，不按编译器前缀猜测调试器。

版本与命令帮助查询未执行 init 或接触 Probe。原 .launch/.haawking 含重启/下载动作，不作为 Attach 能力证据。
