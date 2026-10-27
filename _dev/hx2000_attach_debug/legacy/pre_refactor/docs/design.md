# HX2000 Attach Debug 测试工具设计

日期：2026-10-23
状态：用户已认可方案并确认 IDE 2.3.17；代码与脚本已实施，离线验证见芯片工程 validation/offline_verification.md，板上验证尚未完成。

## 范围与分工

工具名称为 `hx2000_attach_debug`，目录为 `tools/hx2000_attach_debug/`。新增工程名、文件名使用下划线。

这里集中维护 HX2000 的 Attach 调试共用文档、PowerShell 入口和 GDB 采集脚本。具体芯片的 OpenOCD 配置、存储器边界和验证结果单独组织；首个验证对象为 HX280025，不能将该芯片的调试能力或地址布局直接推广到整个系列。

用户已创建 `hx28002x_attach_debug_base/` Haawking IDE 工程。Codex 直接在该工程中集成测试模式、现场标记与 Trap 保存入口；不另建替代工程，不修改 IDE 调试配置、工作区或原下载配置。若编译配置确实无法满足验证要求，优先采用源文件局部属性和原工程既有构建方式，必要差异在实施前明确提出。

固件由对应芯片的 IDE 工程构建；共用工具消费其 ELF、MAP、反汇编及明确的 SRAM 边界，不再另建一套固件构建系统。

目标仍是验证目标芯片在正常运行、主动死循环和同步异常后，保持供电、不复位、不重新下载、不擦除 Flash 地完成连接、Halt、读取 CSR/GPR、保存 SRAM 和栈，并结合匹配的构建产物定位问题。

首次烧写测试固件与后续 Attach 分为独立流程；Attach 入口只负责连接、停止和采集。

## 目录安排

可复用文档和脚本放在芯片工程外；芯片专用配置、源码、内存布局、实际环境和验证证据放在芯片工程内。先实现一个芯片，不为未来型号建立空目录或公共固件框架。

```text
hx2000_attach_debug/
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
  hx28002x_attach_debug_base/
    README.md
    src/
      main.c
      fault_test.c
      fault_test.h
      trap_capture.S
    device/                   # 现有原厂初始化
    haawking-drivers/          # 现有原厂启动与链接文件
    config/
      haawking.cfg            # 现有 IDE 配置，保持不动
      attach_only.cfg         # 芯片专用 Attach 配置
      attach_target.psd1      # 芯片内存边界及采集配置
    validation/
      environment.md
      test_results.md
    .cproject                 # 既有 IDE 工程
    .project
```

上图为交付安排，不表示待创建脚本或配置已经完成。工程已有的其他依赖与配置保留。

共享脚本接受工程目录和芯片配置路径，并从工程专用配置取得内存边界；不得把 HX280025 地址或设备 ID 写死在共享脚本。不同芯片工程各自保留适配差异，共用文档通过相对链接引用。

新增文件名与工程名使用下划线，原厂已有文件名保持原样。IDE `.metadata/` 属于本机状态，继续忽略，不移动、删除或提交。用户已将共用目录调整为 `hx2000_attach_debug/`，同步采用该实际路径，不再保留第二份同内容目录。

## HX280025 工程调查依据

已检查用户创建的 `hx28002x_attach_debug_base/`：`.project` 的工程名一致；`.haawking` 指定 HXS320F280025、EDD 配置，`.cproject` 定义 `DSC280025C_EDD` 和 `HAL_DRIVERLIB`，选择 Flash 构建。当前 `main.c` 仅调用 `Device_init()` 后循环，尚无测试逻辑。以下原厂文件及配置均在新工程内找到：

- 实际工程：`D:/ApplicationNotes_Release/Haawking_Tools/tools/hx2000_attach_debug/hx28002x_attach_debug_base`。
- 模板宏为 `DSC280025C_EDD`、`HAL_DRIVERLIB`。
- 原厂 `common/crt.S` 设置 `mtvec`、GP、SP，调用 `_init` 和 `main`，其 `trap_entry` 为死循环。
- Flash 链接脚本为 `HXS320F280025C_EDD_link_FLASH.ld`，依赖 `Peripheral.ld` 和 `BootROM.ld`。原厂启动代码、链接脚本和底层初始化优先复用，不凭空重写。
- 参考布局：栈 RAM 为 `[0x00000000, 0x00001000)`；RAMLS4TO7 为 `[0x00010000, 0x00018000)`；RAMGS0 为 `[0x00018000, 0x0001A000)`。实际 dump 必须按用户工程的 ELF/MAP 确认。
- 用户确认 IDE 为 `D:/Haawking-IDE-2.3.17`；实际编译器为其 `Haawking-RISCV-LLVM/bin/riscv32-haawking-elf-gcc.exe`（LLVM 13.0.1 / 10104 Beta1）。实际 GDB 使用其 GCC 目录版本 12.1。
- 厂商 OpenOCD 为 `D:/Haawking-IDE-2.3.17/haawking-tools/openocd/bin/openocd.exe`，已查询版本 V2.5.32，并通过不执行 init 的配置解析检查。
- 参考配置为 CMSIS-DAP、JTAG、ID `0x35c03`；实际 Probe、transport、板卡和芯片版本仍需确认。
- 工程 `.launch` 包含 `monitor reset init`，启用了下载，不用于 Attach，也不修改它。
- 工程 OpenOCD 配置使用 SRAM 工作区并启用 Flash programming，不能原样作为现场采集配置。
- SDK 存在 `SysCtl_getResetCause()` 与 RESC 定义；仍需核实调试复位覆盖范围及读取副作用。

已核实 2.3.17 内的 `riscv32-haawking-elf-` 前缀对应厂商 LLVM，配合其 GCC sysroot/链接器完成三个模式构建；调试器单独选择可运行的 GDB 12.1，不按编译器前缀猜测。

## 测试固件要求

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

基于已提供工程连续完成源码集成、共享脚本、芯片专用配置、文档和离线检查。固件编译以该工程实际工具链为准；已完成三个模式的独立离线编译，产物位于 offline_build；实际 IDE 界面构建尚未执行。实验环境确认后再进行板上首次烧写和 Attach；没有硬件证据的验收项保持 UNKNOWN。

## 本轮实施约定与待确认条件

1. 三种模式用 `fault_test.h` 中编译期配置选择，默认正常运行。故障模式不通过 Attach 会话写变量触发；每次实验明确记录构建模式及 ELF。
2. 不引入额外外设、串口、RTOS 或统一 HAL。以全局标记和采集文件观察结果，保存调用链与栈标记。
3. 保留原厂启动与链接机制。应用正常初始化后安装实验专用 Trap 入口，汇编检查确保不修改 SP；需要使用的 CSR 以实际芯片支持为准。
4. 原 `.launch`、`.haawking` 和 `config/haawking.cfg` 不作为 Attach 入口，也不修改。新增 `config/attach_only.cfg` 供 PowerShell 独立调用。
5. 共用脚本不包含芯片硬编码，不自动下载、复位、运行、单步、解锁或关闭目标电源；个别 CSR 失败继续保存其他证据。
6. 所有硬件动作只针对确认的独立实验板及测试固件。实际 Probe、JTAG/cJTAG、供电方式、芯片版本与 IDE 安装路径是环境信息；未确认前不接触目标硬件。
7. 本轮先完成能够离线验证的交付。确认方案后，常规代码组织、错误修复和检查由 Codex 连续完成；只有影响既有约束或需要缺失的硬件条件时再提出问题。


## 实施补充

GDB 12.1 本机版本无 Python，采用逐条 -ex 采集；stack_dump.gdb 独立检查内存边界。实际 GDB 使用确认 IDE 的 GCC 目录版本。共享脚本/文档在外层，芯片 cfg、内存布局与结果在 hx28002x_attach_debug_base 内。实施记录见 implementation_plan.md。
