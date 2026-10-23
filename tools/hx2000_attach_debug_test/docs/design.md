# HX2000 Attach Debug 测试工具设计

日期：2026-10-23
状态：设计草案；尚未实现采集脚本，尚未完成板上验证。

## 范围与分工

工具名称为 `hx2000_attach_debug_test`，目录为 `tools/hx2000_attach_debug_test/`。新增工程名、文件名使用下划线。

这里集中维护 HX2000 的 Attach 调试共用文档、PowerShell 入口和 GDB 采集脚本。具体芯片的 OpenOCD 配置、存储器边界和验证结果单独组织；首个验证对象为 HX280025，不能将该芯片的调试能力或地址布局直接推广到整个系列。

用户负责单独创建 HX280025 Haawking IDE 测试工程。Codex 不复制原模板创建替代 IDE 工程，不修改 IDE 配置。待用户提供实际工程后，在该工程中核实并集成测试模式、现场标记与 Trap 保存入口。

固件由对应芯片的 IDE 工程构建；共用工具消费其 ELF、MAP、反汇编及明确的 SRAM 边界，不再另建一套固件构建系统。

目标仍是验证目标芯片在正常运行、主动死循环和同步异常后，保持供电、不复位、不重新下载、不擦除 Flash 地完成连接、Halt、读取 CSR/GPR、保存 SRAM 和栈，并结合匹配的构建产物定位问题。

首次烧写测试固件与后续 Attach 分为独立流程；Attach 入口只负责连接、停止和采集。

## 目录安排

下列为计划结构，脚本和芯片配置经核实后才创建，不用空文件表示已完成。

```text
hx2000_attach_debug_test/
  README.md
  docs/
    design.md
    attach_debug.md
    gdb_commands.md
    openocd_commands.md
  scripts/
    start_attach_server.ps1
    collect_context.ps1
    attach.gdb
  config/
    hx280025/
      attach_only.cfg
  validation/
    hx280025/
      environment.md
      test_results.md
```

HX280025 IDE 工程可以在该工具下的独立子目录，也可以位于外部工作区；以用户实际创建的路径为准。脚本通过参数接受 ELF、配置文件和采集输出目录，不依赖 IDE 工作区绝对路径。

共用文档解释原理、采集方法和限制；芯片配置与验证记录描述型号相关事实。芯片工程的 README 只需链接共用说明，并补充构建与首次烧写方法，避免维护重复文档。

IDE 的 `.metadata/` 属于本机工作区数据，不提交到仓库、不删除或移动。原 `hx280025_attach_debug_test/` 下已存在此类数据，改名只迁移本工具的受版本控制文档，不迁移用户工作区。

## HX280025 初步调查依据

以下信息来自现有参考模板，不能代替用户即将创建的工程配置：

- 参考模板：`D:/WorkSpace/HaawkFOC_Learning/HX0025EDD_Driverlib_Temp`。
- 模板宏为 `DSC280025C_EDD`、`HAL_DRIVERLIB`。
- 原厂 `common/crt.S` 设置 `mtvec`、GP、SP，调用 `_init` 和 `main`，其 `trap_entry` 为死循环。
- Flash 链接脚本为 `HXS320F280025C_EDD_link_FLASH.ld`，依赖 `Peripheral.ld` 和 `BootROM.ld`。原厂启动代码、链接脚本和底层初始化优先复用，不凭空重写。
- 参考布局：栈 RAM 为 `[0x00000000, 0x00001000)`；RAMLS4TO7 为 `[0x00010000, 0x00018000)`；RAMGS0 为 `[0x00018000, 0x0001A000)`。实际 dump 必须按用户工程的 ELF/MAP 确认。
- 本机已查到 `D:/Haawking-IDE-2.3.18/haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gcc.exe`，版本 12.2.0；同目录 `haawking-elf-gdb.exe` 为 12.1。
- 厂商 OpenOCD 位于 `D:/Haawking-IDE-2.3.18/haawking-tools/openocd/bin/openocd.exe`。沙箱运行 `--version` 出现 Win32 error 5，版本尚未确认。
- 参考配置为 CMSIS-DAP、JTAG、ID `0x35c03`；实际 Probe、transport、板卡和芯片版本仍需确认。
- 参考 `.launch` 包含 `monitor reset init`，启用了下载，不用于 Attach，也不修改它。
- 参考 OpenOCD 配置使用 SRAM 工作区并启用 Flash programming，不能原样作为现场采集配置。
- SDK 存在 `SysCtl_getResetCause()` 与 RESC 定义；仍需核实调试复位覆盖范围及读取副作用。

旧模板工具前缀为 `riscv32-haawking-elf-`，与本机 2.3.18 的文件名不同。以用户实际工程使用的工具链、ISA、ABI 为准，不因文件名类似就认定兼容。

## 待集成的测试固件要求

在用户创建的 HX280025 工程中实现三种模式：正常循环计数；三级非内联调用后进入主动死循环；同样的调用链触发同步异常并停留在 Trap Handler。同步异常优先验证非法指令，以实际反汇编和板上 mcause/mepc 为依据。

保留任务包要求的 magic、runtime counter、fault marker、trap entered 和四个关键 CSR 快照变量，并标识固件构建与测试模式。模式在构建时选择，不通过 Attach 修改变量或调用目标函数触发测试。

第一阶段使用 `-O0` 或经确认的 `-Og`，保留调试信息，禁用 LTO、尾调用优化并检查调用边界。每个模式保留对应 ELF、MAP、LST 和构建配置，避免采集时使用错误的符号文件。

Trap 保存入口优先使用汇编，避免 C 序言改写 SP；不调用函数、不打印、不初始化设备、不复位、不返回原故障指令。保存 CSR 后进入明确的无限循环。

若使用 `mscratch` 与临时寄存器交换来保存原始 GPR，先核实芯片支持及占用约定。反汇编检查入口到循环不修改 SP。明确区分 Trap 硬件已改变的状态、保存到 RAM 的故障值和 Halt 时的实时寄存器；不把 Handler 中实时 PC/GPR 作为完整原始事故现场。

## Attach 与采集要求

PowerShell 通过参数选择厂商 OpenOCD、独立 `.cfg`、GDB、ELF 和输出位置；路径以参数数组传递并支持空格，检查退出状态。GDB 使用 `-nx` 避免用户初始化文件带入附加命令。

芯片专用 `.cfg` 核实 adapter、transport、reset_config、初始化、gdb_attach 及关闭事件。禁止主动切换目标电源，不配置会覆盖目标 SRAM 的工作区，不启用 Flash 编程。连接、采集和断开行为都必须有依据。

连接后 Halt，读取 PC 和所有 GPR，以及 mcause、mepc、mtval、mstatus、mtvec、mie、mip。按实际 debugger 暴露方式读取 CSR，必要时在初始化前显式暴露经核实的编号。单个读取失败要记录并继续采集其余部分。

输出独立采集目录，包含 server 日志、寄存器、内存 dump、backtrace、工具版本和 ELF 标识，不覆盖已有采集。不执行目标函数、单步、continue、resume、reset、load 或 Flash 操作。

栈读取限制在确认的 SRAM/栈边界内，不盲目使用 `$sp + 0x400` 或跨越 MMIO。栈损坏时保留其余现场并报告限制。后端通过程序缓冲区读取寄存器可能产生的影响及恢复能力也需记录。

默认采集完保留调试会话；断开或关闭 server 可能导致的 resume/reset/掉电行为，在核实前不自动执行。

共用 README 提供 `Attach Only — DO NOT RESET / DO NOT LOAD` 入口。未经验证的芯片配置不能包装成可直接复制执行的现场命令。

## 无复位证据与验收

固定 magic 或普通 BSS 计数不能独立证明无复位。核实复位原因寄存器的覆盖范围和读取语义，结合启动证据、运行状态、SRAM 和 server 日志比较；有可靠原厂 NoInit/Retention 支持时再加入启动次数。必要时补充外部观测或对照实验。

离线检查固件三个模式的 ELF/MAP、故障指令、调用链和 Trap 汇编；检查 Attach 脚本不包含复位、下载、Flash 操作，验证命令行参数兼容性。

板上依任务包 A/B/C/D 矩阵记录 Probe、芯片、板卡、工具链和供电条件。C/D 可来自同一次非法指令实验，但分别验证 Handler 行为和异常原因/指令地址。

结果仅使用 PASS、FAIL、UNKNOWN，附证据。每个芯片单独回答“当前 Attach 调试链是否执行任何 Reset：YES / NO / UNKNOWN”。没有 HX280025 板上证据时保持 UNKNOWN，更不能推断整个 HX2000 系列都支持无复位 Attach。

## 下一步

用户创建 HX280025 Haawking IDE 工程后提供其实际路径。基于该工程确认芯片、启动、链接和工具链配置，再集成测试固件并实现经核实的芯片专用配置及共享采集入口。
