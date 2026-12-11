# 专用演示板验收

以下包含验收步骤和 2026-12-11 的实测结果。仅在已准备的独立演示板上开展；客户故障现场不执行固件准备、复位或恢复运行操作。

## 记录组合

记录日期/操作者、芯片完整型号与修订、板卡、Probe 型号/序列号/固件、供电与 Vref 接线、JTAG/cJTAG 和速度、IDE/OpenOCD/GDB 版本、所选 cfg 指纹、演示模式和所烧 ELF SHA256。两芯片分别验收，其他组合单独记录。

## 实验步骤

1. 按 [演示说明](../demos/README.md) 构建所选型号、模式，保留 ELF；只在准备阶段用原厂流程烧写。确认芯片未加密且能独立冷启动，关闭 IDE 会话。保留正常运行模式和停滞模式两份固件，分别重复本流程。
2. 连接 Probe 与演示板，USB 不接电脑，样机独立供电并启动。等待停滞模式达到 65536 次；不把经验等待秒数作为已停滞证据，最终用采集数据核对。正常模式用于检查普通运行状态可暂停采集。
3. 在板卡具备条件时，以示波器/逻辑分析仪记录电源、RESETn 及可用的独立执行观测证据，覆盖 USB 接入、后端初始化和退出。必要的探测接线在启动前完成。RESETn 无脉冲本身不能排除内部复位；没有足够观测条件时结论保留 UNKNOWN。
4. 故障后接 Probe USB。执行 PrepareOnly 检查主机配置，然后只运行 capture.ps1。记录每个阶段时间、是否有复位/供电变化、字节数、CSR 缺项、退出码与 cleanup 状态。禁止用 IDE launch 取代此步骤。
5. 确认脚本返回、只有本次后端退出。读取报告，核对所选型号、声明 SRAM、块长度/摘要和缺口。停滞模式的 counter、phase、marker、样本和静态 cookie 应符合演示表；这些对象属于检查证据，不是工具读取现场的必要依赖。
6. 对退出后保持 Halt 使用独立的板上观测证据核实。需要第二次只读连接复查时，分别记录两次暂停操作，不能把第二次 attach 的 Halt 当作第一次退出后始终 Halt 的证明。不要通过自动 resume 制造通过结果。
7. 将完整采集复制到未连接 Probe 的分析电脑，分别运行无 ELF 和匹配 ELF 分析。核对停滞五层栈、对象值及故障缺口的说明。也测试不提供 ELF；数据采集不能因此依赖演示工程。
8. 完成全部证据保全后，由操作者按演示板流程决定恢复运行或重新上电；采集脚本不执行此动作。

## 结果表

| 验收项 | HX2800137 | HX280025 | 证据路径/说明 |
| --- | --- | --- | --- |
| 两模式独立冷启动 | UNKNOWN | PASS | 用户确认重新上电后 LED 闪烁，停滞模式约 66 秒后自行停止 |
| USB 接入不复位/不改变固件 | UNKNOWN | UNKNOWN | 电源/复位/执行证据 |
| 后端初始化与暂停无复位/烧录 | UNKNOWN | UNKNOWN | 仪器记录和日志 |
| PC/GPR、7 CSR、全部声明 SRAM | UNKNOWN | PASS | running_003、stalled_002，40 项寄存器、45056 字节完整 |
| 退出保持 Halt 且清理完成 | UNKNOWN | PASS | 保持供电约 9 分 20 秒后复查，新 haltreq 前 DMSTATUS=0x382，40 项寄存器和全部 SRAM 相同 |
| 无 ELF 采集、本机离线分析 | UNKNOWN | PASS | 无 ELF 和带 ELF 分析均完成，原始块长度与 SHA256 校验通过 |
| 异机离线分析 | UNKNOWN | UNKNOWN | 尚未在另一台电脑测试 |
| 故障变量/栈与预期一致 | UNKNOWN | PASS | stalled_002 的五层栈、计数、标记和静态变量符合预期 |

## HX280025 实测记录（2026-12-11）

本轮仅覆盖未加密 HX280025C EDD、HAAWKING LINK 110V1-ISO、JTAG 1000 kHz、IDE 2.3.17 / OpenOCD V2.5.32 / GDB 12.1、Windows PowerShell 5.1.19041.6456。芯片修订、Probe 固件及电气波形未单独确认，结论不推广至其他组合。

证据位于工具的本地 `captures/` 目录，原始数据和报告保持不变。

| 采集目录 | 关键结果 |
| --- | --- |
| hx280025_led_running_003 | DirectDmiJtag，PC=0x00010034、SP=0x00000F2C，40 项寄存器无缺项，44 块/45056 字节校验通过；DMI 与 GDB 的 8 项共同读数一致 |
| analysis_hx280025_led_running_003_basic | 无 ELF 校验全部 RAM，提供原始栈数据 |
| analysis_hx280025_led_running_003_elf | 四层调用栈，mode=0、phase=1、counter=0x4002，样本符合预期；修正后顶层显示 SysCtl_delay + 20 [code symbol] |
| hx280025_led_stalled_002 | LED 自然停止后采集，PC=0x00602012、SP=0x00000EE0，全部寄存器/SRAM 完整，DMI/GDB 共同读数一致 |
| analysis_hx280025_led_stalled_002 | demoStallLeaf → demoStallEntry → demoProcessCycle → DEMO_run → main；mode=1、phase=2、counter=0x10000、marker=0x5354414C、s_demo_cookie=0x5A5AA5A5 |
| hx280025_led_stalled_hold_001 | 前次退出约 9 分 20 秒后重连，新停机请求前 DMCONTROL=1、DMSTATUS=0x382；40 项寄存器、44 块/45056 字节与前次完全相同，清理成功 |

退出保持 Halt 的结论来自重连时新 haltreq 之前的状态和快照一致性，未以第二次停机成功替代该证据。未连续测量整个间隔的执行行为，也未用仪器记录电源/RESETn，因此电气现场保持项目仍为 UNKNOWN。

`hx280025_led_running_001` 因未连接仿真器到板卡启动失败。`running_002` 使用旧初始化，PC/SP 全零，不作为有效采集证据。`stalled_001` 在 LED 自然停止之前采集，phase=1、counter=0x8951，属于预期运行状态。

本轮原始采集使用 0.5.1-dev，状态为 Partial，原因是当时模板级 ExitHaltVerified=false。后续 0.5.2-dev 已移除该字段和对应状态限制，历史 manifest 保持原样。带 ELF 分析另保留 ELF 身份未人工确认提示，未使用 -ElfMatchConfirmed 消除提示。此处组合功能通过不等于其他组合已经验证。

离线回归在 PowerShell 5.1 / 7.6.9 各通过 22 项采集测试、25 项分析测试，并通过原生 OpenOCD noinit 下的 DMI Tcl 模拟测试及 DTM 版本拒绝检查。开发证据保存在 `_dev/hx2000_attach_debug/artifacts/20261211_direct_capture/` 和 `20261211_analyze_symbols/`，属于可清理的本机开发材料。HX2800137 暂无未加密板卡，硬件测试延期。

### Trap 模式补充实测（2026-12-11）

`hx280025_led_trap_001` 使用采集端 0.5.2-dev，返回 Complete/0，40 项寄存器无缺项、44 块/45056 字节 SRAM 长度与 SHA256 全部通过，无读回警告且清理成功。初始 DMI 与后续 GDB 的 8 项共同读数一致。PC=mtvec=0x00600244，位于原厂异常循环；mcause=2，mepc=0x00602012，对应 demoTrapLeaf + 32 的非法指令。mtval 实读为 0xA0090000，仅记录实际值。

`analysis_hx280025_led_trap_001` 使用用户确认匹配的 ELF。mode=2、phase=3、counter=0x10000、marker=0x54524150、cookie=0x5A5AA5A5，样本符合预期，非法指令 Trap 采集与故障地址定位通过。

分析返回 Partial/1，唯一问题为 GDB 普通栈展开停止（previous frame inner to this frame）。报告的第 2 层地址 0x5A5AA5A5 是演示 cookie，不能作为真实调用帧，亦不能据此断言目标栈已损坏。异常入口未建立普通调用帧，PC 的函数名显示 unknown，但 mepc 已准确定位故障指令。跨异常入口栈展开未通过，不将输出的三帧视为已验证调用链。原始采集和分析报告保持不变，复核摘要在开发 artifacts/20261211_trap_demo/hardware_capture_verification.json。

结果使用 PASS/FAIL/UNKNOWN 和具体依据。脚本没有 reset 命令、构建成功、合成数据回归通过均不能替代本表的板上结论。出现失败时保留完整文件，先定位阶段，不通过复位、擦写绕过。本轮硬件验收使用未加密芯片。
