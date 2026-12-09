# 执行接续记录

更新日期：2026-11-06
分支：refactor/hx2000_attach_debug

## 当前检查点

2026-11-06 独立PS取得非零上下文最新：用户确认仅PS/OpenOCD/GDB、不调用capture。direct_no_chain_fresh_003用户确认无链扫描init及直接TAP同步后LED仍闪；未认证标准DMI halt2秒仍running，安全退出、未读CPU、用户确认仍闪。随后raw SBA先认证004、干净新上电005均认证后LED停止但DMSTATUS仍running；再标准halt成功取得DPC6001D4/SPF90/RA6002F4、mstatus80007800、mtvec=mepc6001D4、mcause2/mtval0。又新上电006仅已ARMED Zone1写原KEY（40→60，Zone2原60），完全不读OTP/不重新锁存，仍LED在halt前停且CPU running；随后DMI/OpenOCD/GDB读数一致。007当前halt现场无ELF反汇编证实PC处0xA001自跳转，与异常入口循环相符；45056 RAM成功，OpenOCD/GDB退出0、最终halt/清理成功。已证明独立方法可取得非零上下文，尚未证明无扰动：正常LED在认证窗口内停止，不能把异常上下文当原始故障。KEY-only仍含dmactive/SBA/CR读，不能单归因KEY；下一阶段拆这些步骤或核对厂商顺序。详见diagnosis_20261106_direct_bus_context.md。全部自有后端退出；无step/resume/CPU系统reset/program/setPC；未修改capture/厂商二进制/IDE配置。当前halt，继续新硬件对照需新上电LED闪烁现场。

2026-11-06 链扫描与直接DMI最新：用户新要求后续仅独立PS调用OpenOCD/GDB，不调用capture。此前phased_attach_001用户确认仅adapter初始化LED仍闪、链扫描+deferred init后停；再新上电的phased_attach_split_chain_002在jtag arp_init后、任何init/examine/halt/auth前用户确认LED已停。两轮后续RAM/CSR读取、halt/清理成功。离线发现厂商CMSIS-DAP TLR处理在USB的haawking_halt_mode下首次发送01 03零参数target-halt型报文；是关键嫌疑，尚不能断言其清零PC。HID后端仅初始化试验CMD_INFO失败，不可用。独立direct_dmi_attach_read_only.ps1跳过jtag arp_init，用已核对标准12 08 FF同步TAP，再标准DMI80000001停机、确认halt后读寄存器、原密码认证、RAM与GDB交叉读。当前旧halt现场的direct_no_chain_current_002完整成功，IDCODE35C03/DTMCS1071、45056RAM、GDB与OpenOCD退出0、最终halt；旧PC/SP0不代表绕过方案失败。已向用户请求新上电LED闪烁现场以验证保留运行状态，等待回复前不再连硬件。详见diagnosis_20261106_chain_vendor_halt.md。所有自有后端退出，不resume/reset/program/setPC；正式代码/原厂二进制未改。

2026-11-06 LED观察重测最新：用户重新上电，明确确认USB已连接且LED正常闪烁。led_observed_read_only_001用独立PS分阶段等待：init后、显式halt/认证/读取前用户即确认LED已停；显式halt并读认证前CSR后仍停；解锁及45056字节RAM读取、退出后仍停。两区CR8到60；PC/SP/RA0，mstatus1800，其余5项中mtvec/mepc/mcause/mtval0；RAM868非零字节，CSR请求无busy/cmderr。随后led_observed_capture_001复读，led_observed_comparison_001.json确认45056字节差异0、共同8项寄存器一致。capture Partial（零PC/SP及ExitHold未认证），无缺口，halt/清理成功，所有后端退出。新的事实是LED停止早于显式halt/解锁/RAM读取，发生在OpenOCD连接初始化阶段；正常自动halt也会停LED，不能据此断言复位或寄存器清零。下一步应拆分adapter/TAP/examine阶段，尚未执行；无新上电现场不能自动重做首次连接。详见diagnosis_20261106_led_observation.md。正式capture未改，无step/resume/reset/program/setPC，当前halt。

2026-11-06 新安全方案对照最新：用户确认更改加密后可脱机运行、密码不变，授权独立PS后再capture。本轮new_security_read_only_001独立脚本读45056字节（868非零字节），两区CR8到60，但PC/SP/RA仍0；5项关键CSR为mstatus1800其余0、逐项ABSTRACTCS检查无错。随后正式new_security_capture_001完整读取45056字节，Partial/1（PC/SP0、模板ExitHold未认证），halt/清理成功。离线new_security_comparison_001.json逐块验SHA后逐字节比较：45056字节差异0、44块一致；PC/SP/RA+5项CSR共8项全部相同。capture确认新Zone1有效ZSB=7A0100（LinkPointerFFFFFFC0）、Zone2=7A0440。无ELF基础analyze new_security_basic_analysis_001亦完成全部内存校验、Partial，无栈帧。本轮未修改正式capture/IDE/固件、未step/resume/reset/setPC，所有自有后端已退出、板子halt。用户可独立运行的事实不能被PC0反向否定；根因未定，数据一致也不代表已证明无扰动接管。详见diagnosis_20261106_new_security_comparison.md。

2026-11-06 ZSB7候选最新：用户新增025 OTP .S/ld并要求ZSB6全Flash归Zone1、RAM不保护、密码不变。核对截图工厂位发现ZSB6掩码8DFFFFFF不兼容当前密码，用户明确改选ZSB7。已仅将Zone1迁移目标设置为ZSB7（LP三份1FFFFFC0，ZSB地址7A0100），config=FFFFFFFF/FFFFFFFF/FFFFAAFF/55555555，密码未改；Zone2保持ZSB1且.S整体#if 0，本次无Zone2 OTP输出。原Flash linker已include28002x_DCSM.ld，无需更改IDE配置。IDE2.3.17原生CDT Debug cleanBuild通过，ELF/HEX逐地址验证56字节OTP、密码保持一致/工厂位兼容、无旧槽/Zone2/启动锁定字段、HEX校验和有效；项目及.launch元数据逐字未变。候选在HX280025_GPIO_toggle/Debug/同名.elf/.hex。详见review_20261106_zsb7_programming.md，机器报告artifacts/20261106_zsb7/build_001/verification.json。未连接硬件、未烧录、未提交推送；下一步由用户审阅后自行烧录，再验证脱机LED。捕获代码继续冻结。

2026-11-06 OTP截图最新：用户提供4张内存视图，按字节还原小端值后确认Zone1 LP1FFFFFF0→ZSB7A00C0，Zone2 LP1FFFFFFF→ZSB7A0440。有效Zone1配置顺序EXEONLYRAM/EXEONLYSECT/GRABRAM/GRABSECT=FFFFFFFF/FFFFFFEF/FFFFA9FA/AAAAA5AA；Zone2=FFFFFFFF/FFFFFFFF/FFFFAAFF/AAAAAAAA。LS4属于Zone1但不是EXEONLY；Sector4属于Zone1且EXEONLY，Sector5属于Zone1但非EXEONLY，其余Flash sector及LS5..7无zone归属。此结论取代此前“LS4可能EXEONLY”口述假设。详见diagnosis_20261106_otp_screenshots.md。截图包含额外密码行，未复述/复制/存档密码。新增LED工程HX280025_GPIO_toggle为Flash构建，data/ramfunc确实在LS4，故仍需检查跨域数据访问；不可归因LS4 EXEONLY。无硬件操作、无工程配置或capture改动；尚未取得可独立闪烁LED现场，不能启动之前待测只读采集。

2026-11-06 LED独立程序新方向：用户准备改烧LED闪烁程序，不使用现有演示或ELF，仅测试无复位/无烧录的CSR与RAM读取。已请求用户在HX280025烧录后重新上电、独立运行、接USB仍闪烁、不要启动IDE，并等待准备状态回复。当前尚未连接硬件。新增_dev/regression/standalone_read_only.ps1：完全独立PS，无capture模块/ELF/单步/resume/setPC/reset；复用本地已配置KEY数据进行认证（不执行用户cfg），认证前后读PC/SP及关键CSR、逐项检查ABSTRACTCS；认证后按芯片范围读45056字节SRAM、保存1024字节块与hash/非零字节数，最终保持halt并清理。仅完成语法及禁止操作静态检查，尚未实板执行。新场景已收紧为只读，不能沿用上轮运行控制授权自动step/resume；捕获时halt会停止LED属于预期，但需记录用户接USB前后LED情况。未修改正式capture或IDE配置，密码若认证失败不自动重试。

2026-11-06 无单步直接运行最新：用户新上电且未用IDE，fresh_power_run_only_001首次连接一次；独立standalone_run_only.ps1无单步、不导入capture、不启动GDB。认证前/后PC/SP/RA=0，mstatus1800、mtvec/mepc/mcause/mtval均0；双区CR8到60。直接resume约200ms、运行中targets=running且DMSTATUS30C82，再halt后mcause=2，其他关键零值不变。每项CSR独立核对ABSTRACTCS08000002（无busy/cmderr）。因此非法指令现象不依赖单步，但首次读数不能证明连接前已非法指令trap。读数发生于init/examine/halt后，不冒充连接前状态。最后halt/清理成功、OpenOCD exit0；未复位/烧录/setPC，未改正式capture。详见diagnosis_20261106_fresh_power_run_only.md。当前现场已resume，不能当原始现场，根因仍未确定。

2026-11-06 独立运行控制最新：用户要求freeze capture，授权PowerShell实际单步/全速/读取。本轮standalone_step_run.ps1完全独立，不导入capture或工具模块，不启动GDB。001/002均双区CR8到60、单步/运行/停机可响应；002运行中targets=running、DMSTATUS30C82。PC/SP/RA始终0；mcause在本轮单步前0、后2，mepc/mtvec仍0，与从零地址执行非法指令一致。异常是人为实验后产生，不能当原故障原因。最终halt和清理均成功、OpenOCD exit0。详见diagnosis_20261106_standalone_step_run.md。正式capture无本轮修改；未复位/烧录/设置PC；用户仅新增允许step/resume/halt，不得推断允许Flash入口setPC。当前现场已执行过，不能当原始未运行现场。后续需查接管PC0起点，根因未定。

2026-11-06 用户更正（最高优先）：用户明确是在IDE确认PC/SP有效之后又重新上电，再交给工具读取。pre_examine_fresh_007因此是上电后独立启动现场，不能作为保留IDE状态的退出/重连对照。撤回上一条“问题范围缩小到IDE退出/探针断开重连/TAP初始化阶段”的结论及保持供电的实验条件记录。实测DPC/SP/RA零值仍有效；IDE活跃会话有效PC/SP也仍有效，但两者之间经过重新上电，不能建立退出行为因果关系。详见diagnosis_20261106_ide_disconnect_boundary.md顶部更正。尚无新的硬件操作，根因未确定。

2026-11-06 IDE退出边界最新：详见diagnosis_20261106_ide_disconnect_boundary.md。IDE活跃暂停会话通过现有PID34680/Tcl6666读到PC=601C84、SP=F50、RA=601C1C、两区CR60，未另开后端。随后用户两次直接结束暂停会话；临时探针修正命令兼容、drscan进制前缀与主机轮询问题后，用户再准备干净现场，pre_examine_fresh_007首次重连一次即在目标examine之前读到DPC/SP/RA零、DCSR非零，examine之后仍零。003/004编码无效，不能当DM关闭证据；005仅前半有效。006/007完整有效。范围缩小到IDE退出/探针断开重连/TAP初始化阶段，尚未定根因，不再重复密码核对。IDE路径经窗口工具确认为2.3.17；控制台截图两次超时，已停止UI重试。所有自有后端已退出，最后DMSTATUS全部halted。无复位、烧录、CPU架构寄存器写入或恢复运行；未修改IDE配置；本轮只新增_dev诊断，无正式工具新改动。下一步是退出/连接边界证据，不能宣布capture板上验收通过。

2026-11-06 IDE运行现场接管最新：用户已准备IDE验证运行后结束会话的现场，完成正式capture和analyze对照，详见diagnosis_20261106_ide_known_running.md。重要新证据：受保护LS4已能读到演示counter=65536、样本和有效指针，正式采集45056字节均校验通过；PC/SP仍0，x10=0x30000，不能说全部GPR为零。直接DMI读DPC/x2也0、DCSR非零，无cmderr，排除仅GDB缓存/显示问题。带ELF分析被PC段检查阻止；无ELF分析Partial成功。没有伪造寄存器或放宽认证。已向用户请求下一现场：IDE暂停且PC/SP有效、保留调试会话打开，先只读查询现有服务，不能另开后端；回复前不再访问硬件。自有后端全部退出、目标Halt；本轮没有复位、烧录、CPU寄存器写入或恢复运行，未推送。

2026-11-06 12:12 最新：用户已重新接回 HX280025 并关闭 IDE，后确认 LS4 也做过保护。单 agent 只读排查结果见 diagnosis_20261106_ls4_protection.md。密码及有效块已通过私密比较确认，main/DEMO_run Flash 与本地 ELF 一致，不再要求复核密码。read_channels_004 中 sysbus 能读到 M0/GS0/Flash 非零，但 LS4 演示变量和 PC/SP 仍零；abstract 强制通道各区域均明确失败。发现并最小修正 Tcl 负错误码 -4 解析，noinit 原生回归 PS5.1/7 均通过。所有自有硬件后端退出，目标保持 Halt。已请求用户准备 IDE 已验证正在运行的接管现场；未收到准备完成回复前暂停进一步硬件操作。未复位、烧录、修改 PC 或恢复运行；没有解决零值根因，未推送，用户三个 IDE 文件仍保留。

本轮收尾：137初始化最小修正已完成，版本0.4.1-dev。PS5.1/7各9项模拟认证、各20项输入/SDK/指纹检查通过，结果在artifacts/20261106_hx137_native_sequence；025原序列保持，137各区原生配置偏移/OTP重读已对照二进制修正，详见fix_20261106_hx137_native_sequence.md。实板修正未测，零读根因未确定。用户已断板，两个agent均停止真实操作且已清理自建后端；恢复任何硬件操作必须等用户重新接好并通知。直接诊断的RequireUnprotected参数仅是历史命名的无凭据模式，不保证板真未加密；AllowUnconfirmedReads仅开发诊断，不能用作正式采集成功。不得用137现有有密码数据冒充未加密基线。

2026-11-06 本轮双agent对照：用户授权一名agent以PowerShell直接调用GDB/OpenOCD验证、另一名基于结果优化capture。025独立42项对照未调用capture CLI：原生、无ELF GDB、仅加载主机ELF、force/flush均PC/SP和应用RAM零；双区认证60，但无证据指向MI解析或缓存失配，未按猜测修改该路径。独立入口为_dev/hx2000_attach_debug/regression/direct_gdb_validation.ps1，结论见direct_gdb_validation_20261106.md和review_20261106_capture_read_path.md。随后137零凭据读取30项只读结果（访问未确认、未写KEY）也已保存；用户明确更正137也有密码，并说板卡已断开。该137不是未加密对照，不能排除或归因加密，所有真实后端已退出，后续不得自动重连/复验。未将025密码用于137。离线审查发现137 profile与厂商2.5.32原生ZSB配置读取偏移及重读OTP指针顺序确有差异，正按原生证据作最小修正和离线回归；修正实板仍未验证，025序列和访问gate不放宽。用户三个IDE文件改动保留，不烧录、不复位、不恢复运行。

2026-11-06 最新：用户批准密码合并进同一个用户cfg，已完成0.4.0-dev实现与本地迁移。hx280025_board.cfg内两区8项逐字验证一致后，旧hx280025_password.psd1已移除，当前PrepareOnly成功且HardwareAccess=false。只读解析ATTACH_ZONE1_KEY0..3、ATTACH_ZONE2_KEY0..3，8位hex可带0x；旧ATTACH_PASSWORD_FILE明确报迁移错误、不打开独立文件。selected_input.cfg只由非密码连接字段重建，丢弃KEY字段及原注释；InputSha256只覆盖其UTF8字节，Scope=SanitizedConfiguration，密码变化不改指纹。PS5.1/7各20输入/SDK/指纹用例和各8模拟采集用例通过（归档泄露检查含注释、错误认证、超时）。测试不再复制真实configs/user内容；另清理了13份agent旧夹具中与当前密码逐字一致的独立文件副本，不触碰captures。未连接板子，上一轮硬件暂停仍有效，下一步仍等待用户准备已知运行状态再接管。详见change_20261106_inline_credentials.md。用户三个IDE文件改动继续保留未提交。

2026-11-05 15:15 最新停止点：用户明确“先保存进度，稍后再做”，不再操作硬件，不自动重试、复位、恢复运行。0.3.2-dev 正式脚本已完成双区跨区锁存读取、Tcl 先认证后 GDB、同一持久 Tcl 连接 shutdown、PC/SP 同时零值警告、清理阶段诊断。板上最新 auth_before_gdb_002 两区CR=60、45056/45056字节、Halt=true、Cleanup=true、OpenOCD/GDB退出码均0、Partial/1；但PC/SP=0且应用RAM为零，有效现场回读仍未通过。IDE密码8字段与本地文件均一致；用户确认正常IDE调试可停main读变量，但launch自定义otherInitCommands含probe/reset init/unlock，所以不能视为无复位Attach已成功。演示没有外部运行指示。下一步等待用户正常IDE启动、确认变量有效、继续运行并结束调试、保持供电和USB不重新上电后，由capture接管这一已知运行状态。用户尚未准备，不能擅自恢复测试。完整证据见 fix_20261105_cross_zone_attach.md。

2026-11-05 14:24 接续：用户填写密码后实际执行 auth_001，Zone1 CR 从8到0，未开放。静态对照 native hxs320f280025c_edb_unlock 并通过只读实测发现 OTP shadow LinkPointer 未加载：读三个物理 OTP 指针后从 e0000000 变为 Zone1 fffffff0、Zone2 ffffffff。修正后 auth_002 的 Zone1 ZSB=7a00c0、CR=40（ARMED但UNSECURE未置位），停止，未尝试Zone2，0字节应用数据，Halt和清理true。用户已被异步询问确认当前有效Zone1密码/KEY字序；截至写入尚未回复，不再板上尝试。最新代码补齐其他native前置OTP读取及双型号ZSB读取、修正137密码字偏移0..c，PS5/7各8认证用例及13输入/SDK常量检查通过；完整前置修正尚待下一次板上验证。初版548865a并非可用板上认证结果，不能宣称全零问题已解决。详见 fix_20261105_otp_shadow.md。用户新增的137 launch也应保留未提交。

2026-11-05 最新：用户已授权板上 capture/analyze 并确认芯片有密码，批准 cfg 引用独立本地密码文件。采集端 0.3.0-dev 已接入双型号 DCSM 状态检查、SDK dummy read/KEY 写入、认证结果复查、认证日志关闭及 GDB/OpenOCD 缓存刷新。无密码的真实 HX280025 检查已完成：两个 CR 均 0x8，未尝试认证，0 字节应用 SRAM，退出 Halt=true、清理=true。密码占位文件与板卡 cfg 已在 configs/user 建好，等待用户在本地填写后继续真实解锁和 capture/analyze，不能宣称全零回读已解决。详见 feature_20261105_dcsm_auth.md。以下四步记录为历史检查点，后续授权以本段为准。

第 4 步的软件、构建、离线集成与本地候选整理已完成。
详细结果：step_4_report.md 与 step_4_result.json；前三步记录保留。
当前等待外部演示板验收；未访问真实硬件，不能标为全面验收通过。操作见工具 docs/hardware_validation.md。

2026-11-05：用户第一次实际采集在启动阶段因等待厂商不存在的日志而超时。已以采集端 0.2.1-dev 修复为被动回环监听判断，PS5.1/7 各 16 组回归及真实 noinit 主机服务验证通过；待用户以新输出目录复测。参见 fix_20261105_server_readiness.md。用户 launch 和 IDE language.settings.xml 修改保留未提交，旧采集和 ELF 未改。

## 四步状态

1. 可行性验证与基础整理：完成（离线，不含硬件验收）。
2. 采集端：完成（隔离后端/真实 GDB 离线验证，未板上验收）。
3. 离线分析端：完成（PS5.1/7 真实 GDB + 合成快照、异常后端回归）。
4. 共用应用演示、集成验证与发布整理：软件完成；两芯片两模式原厂 CDT 构建、PS5.1/7 合成数据闭环、完整/精简候选通过。真实板上验收 UNKNOWN。

本轮停止，不自动烧写、连接硬件、恢复目标运行、发布或合并分支。后续根据用户板上实测结果继续定位和认证；不重复迁移、不覆盖用户 launch 修改。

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

## 2026-11-13 认证细分首轮

新上电且USB连接后用户确认LED闪烁。fresh_001跳过厂商链扫描，deferred init、TAP同步、ID/DTMCS及DMCONTROL/STATUS读取后，DMCONTROL初值0，DMSTATUS 000C0C82；两次仅写dmactive=1后暂停。用户确认LED已停。尚未任何SBA、DCSM CR、KEY、halt、CPU CSR读取。因此LED停止可发生在密码写入前，尚不能确认本轮mcause或归因DM激活，因为同轮缺少紧邻DM激活前的LED观察。

决定在此提前结束，不释放后续认证。额外连接尝试只读DM状态失败，无有效新状态。已shutdown自有OpenOCD，脚本Failed=true为观察点提前结束，CleanupComplete=true，无后端残留。正式capture未改。下一轮新上电后需在TAP/DMI读取后、dmactive写入前观察LED，再单独观察DM激活后；本轮不继续解锁读取，以保留操作边界。

## 2026-11-13 同轮DM激活前后对照 fresh_002

用户新上电确认LED闪烁。跳过厂商链扫描、deferred init、TAP同步、IDCODE/DTMCS和初始DMI读取后，脚本在dmactive写入前暂停，用户确认LED仍闪烁。随后仅一次hx_dmi_scan 2 0x10 0x00000001，第二观察点用户确认LED已停。无SBA、DCSM CR、KEY、halt请求或CPU寄存器读取。本轮将LED停止边界缩小到dmactive写入，尚未测量本轮CPU状态或mcause，不能将其等同于已证实非法指令异常。

写stop_observation.txt在观察点提前退出，finally未examine/halt，仅shutdown；CleanupComplete=true。报告Failed=true表示主动提前结束完整采集流程。led_observations.json保存同轮两次用户反馈。正式capture未改。

下一步优先离线核对厂商DM激活/认证顺序，以及dmactive写入在当前适配器链路上的真实行为；若需读取本现场CSR，须明确记录后续认证可能再次影响上下文。当前证据不支持将LED停止单归因密码写入。
