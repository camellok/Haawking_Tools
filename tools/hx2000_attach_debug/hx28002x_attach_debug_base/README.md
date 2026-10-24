# HX28002x Attach Debug Base

当前目标：HX280025C EDD，原厂 Flash/DriverLib Haawking IDE 工程。其他 HX28002x 型号尚未验证。

使用用户创建的工程，保留 `.cproject`、`.project`、`.haawking`、`.launch`、原 `config/haawking.cfg`、原厂启动与链接脚本。**原 IDE 下载配置仍然会复位/下载，只用于首次准备固件，不用于现场 Attach。**

## 测试模式

在 `src/fault_test.h` 修改默认 `FAULT_TEST_MODE`，或通过已有构建系统的同名宏选择，然后完整重建：

| 模式 | 值 | 行为 |
| --- | --- | --- |
| FAULT_TEST_RUNNING | 0 | 默认；持续递增 g_runtime_counter |
| FAULT_TEST_DEAD_LOOP | 1 | 三级调用后进入 triggerFault 的局部 marker 死循环 |
| FAULT_TEST_ILLEGAL | 2 | 三级调用后执行 fault_illegal_instruction 处的全零编码 |

故障模式先计数到 10000，再写 `g_fault_marker = 0xDEADBEEF`。所有模式保留 magic 和模式标识。非法指令预期同步异常码为 2，但实际 mcause/mepc/mtval 必须板上核实；若未 Trap，`g_unexpected_return` 置 1 后进入死循环。

使用 IDE 2.3.17 构建，保留与烧写镜像完全匹配的 ELF、MAP 和反汇编。新测试函数以 `optnone/noinline/disable_tail_calls` 固定调试语义，不改 IDE 调试配置。离线构建另用 `-O0 -g3 -fno-omit-frame-pointer -fno-optimize-sibling-calls` 验证源码；不能把该结果当作 IDE 界面构建已验证。

## Trap 快照

`Device_init()` 完成后安装 `faultTrapEntry`。专用 `mscratch` 保存 `g_trap_frame` 地址；实验关闭机器中断，不与 RTOS/其他 Trap 处理程序共存。

汇编入口不使用栈、不改 SP，保存 x0–x31 和 mcause/mepc/mtval/mstatus，再更新四个 `g_saved_*` 和完成标记 `g_trap_entered = 1`。Handler 停在 `faultTrapLoop`，不执行 mret。

原 t0 经 mscratch 交换保存；实时 t0/t1/t2 会被采集入口使用，原值在 `g_trap_frame.gpr[]`。实时 PC 为 Handler 循环，故障 PC 为 `g_saved_mepc`。mstatus 是硬件进入 Trap 后的值；FPU/厂商扩展寄存器没有快照。NMI、二次异常可能破坏快照，不能声称完全无扰动。

`g_reset_cause_at_start` 只保存 Device_init 之前读取的 SDK 复位原因值，不清标志，也不是跨复位计数器。固定 magic、BSS 值和粘滞复位标志不足以单独证明没有复位。

## 调试

共用[现场流程](../docs/attach_debug.md)、[GDB](../docs/gdb_commands.md)及[OpenOCD](../docs/openocd_commands.md)说明在工程外。

- `config/attach_only.cfg`：新增的独立 Attach 配置，未作板上认证。
- `config/attach_target.psd1`：芯片内存边界；采集前核对实际 ELF/MAP。
- [实际环境](validation/environment.md)、[验证结果](validation/test_results.md)。

先在 IDE 首次烧写选定模式并让程序运行，保持供电，再从命令行 Attach。禁止在采集期间重新烧写、复位、解锁、单步或运行。

厂商 OpenOCD V2.5.32 的 examine 阶段依赖 Flash bank 元数据，独立 cfg 已保留原厂描述并禁用 GDB 编程与内存映射；详见 [启动崩溃定位](validation/openocd_startup_diagnostics.md)。声明 bank 不执行擦写。
