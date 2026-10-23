# HX280025 Attach Debug 测试工程设计

日期：2026-10-23
状态：待用户审阅；本文件不代表板上验证已完成。

## 目标与约束

工程目录为 `tools/hx280025_attach_debug_test/`，新增工程名、文件名使用下划线。

验证 HX280025 在正常运行、主动死循环和同步异常之后，能否保持供电，在不复位、不重新下载、不擦除 Flash 的条件下连接调试器、Halt、读取 CSR/GPR、保存 SRAM 和栈，并结合同一次构建的 ELF、MAP 与反汇编定位故障。

用户明确要求：不修改 IDE 配置。调试流程使用 PowerShell、独立 OpenOCD `.cfg` 和 GDB 脚本。首次烧写测试固件与后续 Attach 分为独立流程，Attach 入口不包含烧写或复位操作。

本工程为独立实验，复用已存在的原厂启动代码、链接脚本和设备初始化；不重写 BSP，不修改源模板。新增 C 代码遵循 DriverLib 例程风格，不引入无实际需要的 HAL 层。

## 已发现的本机依据

- 模板：`D:/WorkSpace/HaawkFOC_Learning/HX0025EDD_Driverlib_Temp`。
- 模板芯片宏：`DSC280025C_EDD`，DriverLib 宏：`HAL_DRIVERLIB`。
- 原厂启动：`haawking-drivers/haawking-dsc280025_edd-board/common/crt.S`，启动时设置 `mtvec`、GP、SP，调用 `_init` 和 `main`；其 `trap_entry` 直接循环。
- 原厂 Flash 链接脚本：`haawking-drivers/ldscripts/HXS320F280025C_EDD_link_FLASH.ld`，包含 `Peripheral.ld` 和 `BootROM.ld`。
- 原厂链接布局：栈 RAM 为 `0x00000000..0x00001000`；RAMLS4TO7 为 `0x00010000..0x00018000`；RAMGS0 为 `0x00018000..0x0001A000`。最终采集边界须同时根据生成的 ELF/MAP 确认。
- 本机编译器：`D:/Haawking-IDE-2.3.18/haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gcc.exe`，版本 12.2.0。
- 本机 GDB：同一 `bin/haawking-elf-gdb.exe`，版本 12.1。
- 厂商 OpenOCD：`D:/Haawking-IDE-2.3.18/haawking-tools/openocd/bin/openocd.exe`。沙箱内运行 `--version` 出现 Win32 error 5，版本尚未确认；后续只在允许的环境中查询版本，不因此推断硬件不可用。
- 模板的 OpenOCD 配置指定 CMSIS-DAP、JTAG、ID `0x35c03`，末尾为 `init`、`halt`。这只是模板配置，实际连接的 Probe、transport、板卡版本仍需确认。
- 模板 `.launch` 包含 `monitor reset init`，启用下载。因此不使用此 IDE 启动配置，也不对它做修改。
- 模板 OpenOCD 配置分配工作区、启用 Flash programming；不能直接作为现场采集配置使用。
- SDK 提供 `SysCtl_getResetCause()` 及 RESC 位定义；其映射、读取语义及调试复位覆盖范围仍需核实，不能单凭 API 名称证明 Attach 无复位。

旧模板的编译器前缀为 `riscv32-haawking-elf-`，与本机 2.3.18 的文件名不同。实施时需验证 ISA、ABI、启动代码及头文件兼容性，不能只替换工具名就认定兼容。

## 方案选择

采用独立命令行工程，并随工程保存需要的原厂基础文件及来源记录，保留原版权声明。这样客户拿到工具后可独立构建与审阅。

其他方式的取舍：仅引用本机 SDK 的路径会增加客户复现成本；直接复制 IDE 工程并复用其启动调试流程会带入下载和复位动作。前者可作为构建参数覆盖，后者不作为 Attach 入口。

预期目录：

```text
hx280025_attach_debug_test/
  README.md
  src/
    main.c
    fault_test.c
    fault_test.h
    trap_capture.S
  device/
  vendor/
  config/
    attach_only.cfg
  scripts/
    build.ps1
    start_attach_server.ps1
    collect_context.ps1
    attach.gdb
  debug/
    attach_debug.md
    gdb_commands.md
    openocd_commands.md
    test_results.md
  docs/
    design.md
    implementation_plan.md
    provenance.md
```

`vendor/` 仅保存实际需要的 SDK 文件，不收录原项目输出、客户数据或无关库。既有原厂文件名保持原样以便核对来源；用户要求的下划线命名应用于新建文件和工程，不机械重命名原厂依赖。

## 测试固件

- TEST 0：正常循环递增运行计数。
- TEST 1：通过至少三级非内联函数调用进入主动死循环，保留栈局部标记。
- TEST 2：通过相同调用链触发同步异常，优先验证非法指令。以编译产物的实际指令及板上 mcause/mepc 判定结果，不把架构预期当作实测结论。

模式在构建时选择，产物按模式分目录保存；采集时匹配相应 ELF，不通过 Attach 修改模式变量或执行函数来触发故障。

使用 `-O0`、调试信息、禁止 LTO、禁止尾调用优化；保留调用边界并检查反汇编。输出 ELF、MAP、LST，记录源码提交和工具版本。

定义任务包所需的 magic、runtime counter、fault marker、trap entered 和四个 CSR 快照变量；增加明确的构建/模式标识，防止误用符号文件。

## Trap 保存策略

在正常初始化完成、触发测试之前接入独立最小异常入口；不重写原厂复位入口或栈初始化。实验期间不启用不必要的中断。

采用汇编入口避免 C 函数序言修改 SP。不在 Handler 中调用函数、打印、初始化设备、执行复位或返回原故障指令。保存 CSR 后停在明确的无限循环标签。

优先保存异常前 GPR 与 SP 到专用 SRAM 缓冲区。若采用 `mscratch` 与临时寄存器交换，必须先核实该 CSR 可用，明确在测试初始化时的占用及对原值的约定；不对未知客户固件直接套用此占用约定。

反汇编检查必须确认入口到循环全过程不修改 SP。文档区分：硬件 Trap 已改变的状态、保存入口使用的临时寄存器、保存到 RAM 的原始值，以及 debugger Halt 时的实时值。不能把 Handler 中的实时 PC/GPR 称为故障指令处的完整原始现场。

## Attach 与采集

PowerShell 入口显式选择已核实的厂商 OpenOCD、配置、GDB 和 ELF。路径使用参数数组传递并支持空格；检查进程退出状态。GDB 使用 `-nx` 避免用户初始化文件带入附加命令。

独立 `.cfg` 必须审阅 adapter、transport、reset_config、初始化、连接事件及关闭行为。禁止主动切换目标电源；不沿用会覆盖 SRAM 的工作区配置，不启用 Flash 编程。只有核实的配置才写入可直接运行的快速命令。

连接 GDB 后 Halt 并读取：PC、全部通用寄存器，以及 mcause、mepc、mtval、mstatus、mtvec、mie、mip。按实际 OpenOCD/GDB 暴露情况读取 CSR，必要时在初始化前暴露经核实的 CSR 编号。

个别 CSR 不可用应记录错误并继续保存其余现场，不因一个读取失败而丢失全部结果。读取操作也可能由调试后端执行程序缓冲区指令，需说明可能影响和已验证的恢复能力。

输出独立采集目录，包含 server 日志、寄存器文本、内存 dump、backtrace、工具版本与 ELF 标识。不自动覆盖上一次采集。不执行目标函数调用、单步、continue 或 resume。

栈 dump 必须限制在已确认的 SRAM/栈区域内，不能盲目读取 `$sp + 0x400` 或跨越 MMIO。栈损坏时先保存寄存器与边界信息，再报告无法安全读取的部分。

断开连接或终止 server 是否导致 resume/reset/掉电必须单独核实。默认采集完保持调试会话，避免未经验证的退出行为改变现场。

## 无复位证据

不能仅用固定 magic 值或普通 BSS 计数证明没有复位：启动代码可能重建同样的初值，复位标志也可能是粘滞值。

核实复位原因寄存器的覆盖范围与读取副作用；结合启动证据、运行状态、SRAM 和 server 日志比较。有可靠原厂 NoInit/Retention 支持时再加入启动次数证据，不假定普通 BSS 能跨复位保留。

必要时通过外部观测或独立对照实验补足证据。无法排除的调试内部复位必须记录为 UNKNOWN。

## 验证与交付

离线验证：三个模式均能构建；检查 MAP、故障指令、调用链和 Trap 汇编；静态检查 Attach 脚本不存在复位、下载、Flash 操作；验证 PowerShell 参数与 GDB 脚本的兼容性。

板上验证：依任务包 A/B/C/D 矩阵逐项保存证据。C 与 D 可使用同一次非法指令实验，但分别核对 Handler 行为和异常原因/指令地址。确认 Probe、板卡、芯片版本和供电条件之后才执行硬件实验。

所有结果只能标记 PASS、FAIL、UNKNOWN，附日志依据。无板上证据时不能给出“HX280025 Attach 不复位”的结论。

README 顶部提供 `Attach Only — DO NOT RESET / DO NOT LOAD` 快速入口。详细文档列出实际环境、CSR 支持、受影响的现场、栈与 backtrace 局限、禁止操作及采集结果。

完成后更新仓库工具索引。未经验证的能力在索引和说明中明确标注，保持当前私有仓库可见性。
