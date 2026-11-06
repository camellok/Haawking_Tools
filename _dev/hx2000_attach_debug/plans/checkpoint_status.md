# 执行接续记录

更新日期：2026-11-06
分支：refactor/hx2000_attach_debug

## 当前检查点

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
