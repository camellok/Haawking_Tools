# Attach 调试流程

## 能力与证据

Attach 连接正在运行或故障中的目标，再请求 Halt。Halt 与 Reset 不同，但调试后端、适配器初始化、板级接线和连接事件都可能改变目标。源码或 cfg 没写 reset，只能作为静态证据；不能直接证明目标没有复位。

实际环境、Probe、芯片版本和验证结果放在对应芯片工程 `validation/`，不在共用文档中假设系列一致。

## 实验步骤

1. 在独立实验板准备匹配测试模式的固件，保存 ELF/MAP/LST、模式、源码版本与工具版本。这是唯一允许首次下载/必要复位的准备阶段。
2. 保持目标供电和故障状态，按设备要求处理功率级安全，连接 Probe。记录连接瞬间是否引起复位或掉电；不依赖 Probe 供电来保持现场。
3. 核对芯片工程 `config/attach_only.cfg`：adapter、transport、TAP ID、初始化、连接/断开事件、电源选项和 SRAM 工作区。原 IDE `.launch` 不用于 Attach。
4. 两个入口先用 `-PrepareOnly` 核对实际路径和参数。启动 server，保存独立 server 日志；日志出现复位、编程或电源变化时停止判定，保留证据。
5. 用准确 ELF 启动 GDB 并连接。采集脚本请求 Halt 后逐项读取 CSR/GPR、测试快照和调用栈。所有不支持、不可读和越界项目记录为失败或 UNKNOWN。
6. 保存寄存器日志、栈 dump、可选 RAM dump 和 ELF SHA256。记录时须区分 Handler 实时状态与 RAM 中原始快照。
7. 采集后 GDB 保持交互，server 不自动关闭。不要未经验证就断开或终止 server；新 cfg 的空 gdb-detach 事件用于避免默认 resume，但真实 Probe 的退出行为仍需实测。

## 输出与限制

采集目录默认为芯片工程 `captures/<时间_随机后缀>/`，可用 `-OutputRoot` 改位置。`capture_manifest.json` 记录参数、GDB 版本和 ELF hash；同时归档 `firmware.elf` 与同名存在的 MAP/LST；`crash_context.txt` 记录命令结果；`stack_dump.bin` 是 `[SP, min(SP+上限, 栈上界))` 的原始字节。`-DumpRam` 保存配置列出的各 SRAM 区域。

栈边界来自芯片数据文件，并不由工具自动证明正确。改变链接布局必须同步边界。若 SP 越界或未对齐则跳过栈，不跨入外设区域盲读。数据访问错误可能反映安全限制、总线异常或 debugger 能力，不能用解锁/写内存来掩盖。

GDB 12.1 的本机版本不支持 Python；入口将每条可选读取独立作为 `-ex` 传入，因此单个 CSR 错误不会阻断后续采集。直接 `source attach.gdb` 会在首个错误处停止，手动继续后续命令即可。GDB 返回码不能独立代表所有读取成功，需检查日志。

`bt`、`bt full` 可能受优化、缺失帧指针、栈损坏或汇编 Trap 缺少展开信息影响。不能为获得 backtrace 而改写目标 PC/SP/RA；先保存快照和二进制，再结合匹配 ELF 离线分析。现场脚本不将保存的寄存器写回目标。

## 无复位判定

芯片记录必须回答：Attach 是否执行任何 Reset：YES / NO / UNKNOWN，并附证据。结合 reset cause、启动痕迹、运行计数、RAM 与 server 日志；需要时使用示波器观测复位线或独立对照实验。复位原因相同、magic 相同或程序“看似没重启”均不充分。内部调试复位无法排除时保持 UNKNOWN。

读取 CSR 的 debug module 可能执行 program buffer；必须验证临时寄存器恢复。Trap 自身已经改变 PC/mstatus，入口使用了临时寄存器并写入专用快照区；“不改 SP”不等于“所有现场完全未改变”。

禁止操作见 [OpenOCD 命令说明](openocd_commands.md)。原厂 OpenOCD 的电源开关与 target shutdown 行为只靠帮助输出不能完成认证，真实实验前需核实。
