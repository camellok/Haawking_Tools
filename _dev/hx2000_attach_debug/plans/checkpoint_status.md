# 执行接续记录

更新日期：2026-12-11
分支：refactor/hx2000_attach_debug

## 当前检查点

2026-12-11 demo风格检查：用户要求仅删除未生效的5～12行属性，nop改原厂NOP，其他asm保留。两工程当前inspect无环境绑定，工程提示2.3.19，Debug参数-Odefault/-fno-inline-functions；未修改配置或绑定。使用已提取共享工具完成inspect，并按工程关键选项及sysroot分别用2.3.17/2.3.19 LLVM前端生成两型号IR，DEMO函数均保留noinline/optnone/disable-tail-calls=true，unknown-attributes设为error检查通过，因此保留原属性块（Clang分支生效，GCC分支为兼容）。两个循环nop改NOP;，两SDK均定义asm volatile("nop")。空asm与非法指令asm均未动，未触发全工程构建/硬件操作。诊断IR和attributes.json在artifacts/20261211_demo_style。

2026-12-11 行内高亮细化：按用户截图反馈，普通栈帧仅#N编号青色，变量仅名称青色，地址/函数/成功变量值恢复默认色；未验证帧仅编号与后缀黄色。console_support支持NoNewline分段输出，保留NO_COLOR/重定向兼容。PS5.1/7各3项回放通过，6份控制台文本和行边界与调整前一致，解析/数据/状态无变化。证据在artifacts/20261211_inline_highlight，未连接硬件。

2026-12-11 分析展示优化（工作区，未提交）：用户明确只增加提醒，不改善跨异常解析。分析0.3.2-dev新增展示Notices及七CSR控制台输出，支持无ELF，有ELF补mepc符号。对PC=非零mtvec基址提示可能异常边界，对ELF可执行范围外的帧及后续帧标UNVERIFIED，并说明GDB corrupt stack提示不等于已证实栈损坏。Frames/Issues/变量/退出码均保持原逻辑。新增console_support.ps1，Complete绿、Partial/警告黄、Failed/错误红，CSR标题/mepc青，普通行默认；NO_COLOR及重定向不主动着色，报告无ANSI。PS5.1/7各3项真实Trap离线回放/无ELF/缺CSR检查通过，原始帧与变量同原报告逐项一致，源采集未改。证据在artifacts/20261211_analysis_presentation；无硬件访问。

2026-12-11 HX280025 TRAP 实测完成：用户构建烧录共享TRAP模式后执行hx280025_led_trap_001，Capture Complete/0，44块45056字节长度/SHA均通过，无寄存器缺项/读回警告，清理成功，8项初始DMI/GDB读数一致。PC/mtvec=600244，mcause2、mepc602012=demoTrapLeaf+32，mtval=A0090000。用户带ElfMatchConfirmed分析得到mode2/phase3/counter10000/marker54524150/cookie5A5AA5A5，全部符合预期。Analysis Partial/1唯一问题是普通GDB展开停止，第三帧5A5AA5A5实际为cookie，应视为不可信，不能断言真实栈损坏。未修改分析器行为，后续如优化应先讨论如何呈现异常边界和不可用调用帧。正式hardware_validation已补充结果，原始报告保留，证据在artifacts/20261211_trap_demo/hardware_capture_verification.json。首次分析报目录已存在属于输出保护，随后用户成功分析。

2026-12-11 后续调整完成（工作区，未提交）：按用户认可保留 1 KiB 分块读取/文件格式，docs/capture.md 补齐区域/块边界、缺口与 SHA 说明。共享演示新增 TRAP=2，第 65536 次循环写 TRAP_PENDING/marker 后执行非法编码 0000，保留原厂启动和用户本地默认 STALL。两型号 IDE 2.3.17/Debug 离线构建与最终 ELF/HEX 检查通过，025 编译警告123、0137为87，各8条manifest诊断，HEX无OTP数据，证据在 artifacts/20261211_trap_demo。0137原厂入口先ebreak，可能覆盖首次非法指令CSR，不套用025的mcause=2预期，尚未上板。

用户决定删除退出保持认证字段。采集0.5.2-dev移除模板ExitHaltVerified及新包/返回值ExitHoldVerified，不再输出未认证警告或据此强制Partial；保留本次HaltBeforeExit/CleanupComplete和缺项/读回异常检查。分析0.3.1-dev忽略旧退役字段，兼容无字段新包，历史源Partial及ELF未确认规则不变。未改历史采集包。PS5.1/7采集各22项、分析各28项通过，PS7两型号两模式合成快照闭环4项Capture/Analyze均Complete。初次沙箱运行因原子替换权限失败，提升后的原生离线测试通过；PS5.1初次并发健康用例8秒超时，测试健康窗口调整30秒后通过，产品120秒不变。集成测试同步修正假后端DMI初始寄存器取同一夹具，避免旧模拟数据与GDB不一致。证据在 artifacts/20261211_remove_exit_hold。本轮无硬件访问，IDE配置改动保持用户原样，未推送。

2026-12-11 阶段整理：HX280025 正常运行、软件停滞、无 ELF/带 ELF 分析、退出保持 Halt 功能验证通过。hx280025_led_stalled_hold_001 在前次退出约 9 分 20 秒后采集，新 haltreq 前 DMCONTROL=1、DMSTATUS=0x382，40 项寄存器和 44 块/45056 字节全部相同，缺项/警告为空且清理成功。比较证据见 artifacts/20261211_direct_capture/exit_hold_comparison.json。模板级认证标志保留 false，原始采集和报告未修改。用户暂无未加密 HX2800137，硬件测试延期；cJTAG 和电源/复位仪器观测亦待测。正式结果已同步 docs/hardware_validation.md、compatibility.md、capture.md 和工具 README。下文保留此前推进记录，其中“下一步”及“待测”以本条和正式结果为准。

2026-12-11 停滞验证接续：用户澄清stalled_001是在LED自然停止前采集，因此counter8951/phase1与SysCtl_delay栈是预期运行中状态；不能归因延时不准。用户确认约66秒准确，时钟/延时配置保持既定值。等待LED自然停止后用户运行stalled_002：45056字节/44块SHA通过，无寄存器/内存缺项或读回警告，8项原始DMI/GDB读数一致，PC602012=demoStallLeaf+34、SPee0、RA601fea；离线按当前ELF符号定位原始数据，mode1/phase2/counter10000/marker5354414C/cookie5A5AA5A5，符合停滞预期。Halt/清理成功，Partial仅因ExitHold未认证。用户已运行analysis_hx280025_led_stalled_002，五层栈demoStallLeaf→demoStallEntry→demoProcessCycle→DEMO_run→main与预期完全一致，四个对象均Decoded，样本和cookie符合停滞预期。下一步保持供电/USB、不重新上电，重复capture到hx280025_led_stalled_hold_001，核对新haltreq之前的DmStatusAfterActivation及PC/SP/RA和RAM是否保持。
2026-12-11 正常模式分析验证：用户对003运行无ELF analyze，45056字节全校验、原始栈可读；两项提示均来自源Partial/ExitHold未认证。用户确认Capture退出后LED停止。有ELF分析恢复4帧，status(mode0/phase1/iteration4002/marker0)、counter4002及samples XOR一致，第三项提示为ELF身份未人工确认。顶层PC10034对应原厂SysCtl_delay(10020,size26)，ELF为有界全局STT_NOTYPE代码符号，旧解析器过滤导致空函数名。已支持此类可执行段符号并标注ExecutableSymbol/code symbol，未知地址显示<unknown>。真实003离线重放得到SysCtl_delay+20→demoProcessCycle+228→DEMO_run+204→main+14；PS5.1/7各25分析回归通过。未改原采集/用户原报告；修正后报告在artifacts/20261211_analyze_symbols/real_capture_replay。下一步验证软件停滞模式，等待用户切换DEMO_MODE=STALL、重新构建烧录并确认LED自行停止后再采集。
2026-12-11 未加密 HX280025 实板 Capture：001 因仿真器未接板，JTAG all ones，读取0字节；用户接好后002完成45056字节、清理成功，但PC/SP/全部GPR=0、mstatus1800其余CSR0，仅20字节SRAM非零。用户确认采集前LED闪、采集后停。不能判定有效现场读取通过。

已将HX280025/JTAG的Capture初始化改为0.5.1-dev DirectDmiJtag：延后examine、跳过厂商链扫描、直接标准TAP同步、验证IDCODE/DTM、dmactive与haltreq、停机确认后记录原始上下文，再examine并连接GDB。其他型号/传输保持各自既有路径。新增Connection.InitialContext和上下文变化警告；没有密码/OTP操作。PS5.1/7各22模拟回归通过，原生OpenOCD仅noinit的DMI模拟Tcl通过，当前源码DTM版本0拒绝单测通过。用户已运行hx280025_led_running_003：45056字节/44块长度SHA全部通过，834非零字节，PC10034/SPF2C/RA601FC6；原始DMI与GDB的8项共同寄存器全部一致，40项寄存器无缺失、ReadbackWarnings为空、最终Halt及清理成功。Partial仅因ExitHold未板上认证。下一步由用户先做无ELF analyze，再确认匹配ELF解析函数/栈/变量。
2026-12-11 LED 演示更新：两个工程继续共用 common/app/demo_app.c/.h。通过 device.h 的 LED1 宏配置 GPIO，当前 HX280025 GPIO31、HX2800137 GPIO24。默认改为 RUNNING，前台每循环约延时 1 ms、每 250 次翻转 LED；STALL 可选，第 65536 次循环进入原五层停滞调用链，LED停止翻转。已更新 demos/README。

使用已登记 haawking-2.3.17 / Debug 离线构建两个型号两种模式共四份产物，全通过。共用构建入口暂不支持 linkedResources，因此仅在 _dev/artifacts/20261211_led_demo/staging 的隔离副本展开 demo_app，并重映射 main 的相对头文件路径后调用原入口。每份 HX2800137 有87条、HX280025有123条未使用链接参数警告，各另有8条IDE manifest诊断。STALL符号链存在，四份HEX均无OTP数据。verification.json记录产物路径。尚未烧录或验证实际LED接线。
2026-12-11：按用户批准范围清理自定义认证实现和配置。研发已确认加密芯片无法通过当前方式进行现场调试采集，后续板上验证使用未加密的 HX280025 和 HX2800137。正式采集流程为连接、暂停、读取寄存器/SRAM、退出清理。配置仅接受模板、传输、速度和适配器序列号。

两个演示工程的 .haawking 来自 IDE 2.3.17 对应型号 profile/src，launch 由公共模板和对应型号 LaunchSettings 生成，并绑定本工程名称、ELF 路径和构建配置。原厂 SDK 保留用于正常编译。旧认证专项诊断脚本和计划已清理，开发归档的批量删除被自动审批拒绝后，用户决定先保留清单中的 671 项副本。

未加密目标的完整硬件采集验收待进行。本轮只做文件整理与离线回归。

## 四步状态

1. 可行性验证与基础整理：完成（离线，不含硬件验收）。
2. 采集端：完成，HX280025 指定 JTAG 组合已通过板上功能验证。
3. 离线分析端：完成（PS5.1/7 真实 GDB + 合成快照、异常后端回归）。
4. 共用应用演示、集成验证与发布整理：软件完成；两芯片两模式原厂 CDT 构建、PS5.1/7 合成数据闭环、完整/精简候选通过。HX280025 指定 JTAG 组合功能通过，其他组合及电气保持验收待测。

后续根据未加密板卡的实测结果继续验收采集流程。IDE 调试配置已按原厂模板恢复。

## 已保全和调整

- HX2800137 / HX280025 两工程现在通过 .project 链接同一份 common/app。各自 main 只保留 Device_init 与 DEMO_run；原厂启动、驱动、链接、.cproject 和 .haawking 未改，两模式均已在隔离副本构建。
- HX280025 旧 fault_test/trap_capture 已从正式 src 移除，历史实现和本步修改前备份留在 _dev；不再植入自定义 Trap 保存依赖。
- 用户 launch 自定义仍保留为新路径下的未提交修改，不纳入本步提交；原件有校验过的备份。
- 用户现场数据及日志在 tools/hx2000_attach_debug/captures/legacy_hx280025_20261027，默认忽略，不能删除。
- _dev/artifacts/step_1/before_refactor 保存迁移前完整校验备份，legacy_builds 保存旧构建产物；都是开发本机数据，不提交。
- 旧入口和旧文档归档 _dev/legacy/pre_refactor；正式 README 已避免旧入口误用。

## 第 2 步实现依据

configs/templates/<chip>/attach.cfg 是已知配置代码，capture.psd1 提供型号/CSR/SRAM；configs/user 为受限参数数据，不直接执行 Tcl。契约见工具 configs/README.md 和 configs/user/README.md。

优先兼容 PowerShell 5.1/.NET，使用异步双输出流；无有效进展 120 秒超时，日志/心跳不能重置计时。原始 GDB 12.1 不支持 Python，但离线 core+符号路径已证明可行。不要要求采集端加载演示 ELF 或读取 g_trap_frame。

没有后台调试服务或硬件实验由本步启动。只测试了本步专门启动、已清理的假后端进程以及纯离线工具；不应终止用户其他进程。
