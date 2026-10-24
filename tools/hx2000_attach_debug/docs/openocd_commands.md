# OpenOCD 现场命令与禁止操作

必须使用已核实的厂商版本和芯片专用 cfg。当前环境检查结果见芯片工程 `validation/environment.md`。

```gdb
monitor halt
monitor targets
monitor reg pc
monitor reg sp
```

`halt` 是停止请求，不是 `reset halt`。命令可用性以厂商版本为准；任务包示例 `debug_reason` 不假定一定有独立命令，用实际 targets/日志的停止原因判定。内存读取可在已确认地址范围内用 GDB `x`；`read_memory` 或 `mem2array` 先核实版本，不照抄其他芯片的地址。

新增 cfg 在初始化前暴露标准机器 CSR（十进制地址：768、772、773、832–836）。`riscv expose_csrs` 只改变调试器暴露列表，不能使芯片未实现的 CSR 变得可读。某些版本仅接受部分语法时须离线校验后修改，不能忽略 cfg 错误继续连接。

## DANGER：现场禁止

| 操作 | 典型命令 |
| --- | --- |
| 硬/软复位 | reset、reset halt、reset init、soft_reset_halt、monitor reset |
| 下载、擦写 | load、program、flash erase、flash write_image、厂商 write 命令 |
| 改变执行 | resume、step、reg pc 写入、GDB run/start/continue/call |
| 修改现场 | mww/mwh/mwb、寄存器赋值、RAM 工作区执行、解锁流程 |
| 改变供电 | adapter 电源开启/关闭、断电、拔除供电 Probe |

正常首次烧写准备阶段独立进行，不把这些操作放进 Attach 启动、gdb-attach、采集或退出脚本。TAP 链路初始化不应直接等同于 CPU reset，也不能仅凭其名字断言不会影响目标；实际接线和芯片行为需实测。

HX280025 的厂商 V2.5.32 在 RISC-V examine 阶段依赖 Flash bank 元数据，缺失时存在空指针访问。独立 cfg 因此保留原厂两个 bank 描述；声明 bank 不等于擦除、写入或下载。配置继续禁用 GDB Flash programming，并禁用 GDB memory map，避免连接时由该请求触发 Flash auto-probe；不设置 SRAM work area，不执行解锁。gdb-attach 显式为 halt，gdb-detach 为空。关闭 server、驱动初始化及退出行为仍需在独立实验板验证。
