# 开发验证

所有文件仅用于开发，不是正式工具运行依赖。输出放入忽略的 `../artifacts/step_1/`；不连接 Probe 或目标。

- `verify_processes.ps1`：可重复执行的 PowerShell 5.1/7 异步双输出流、含空格路径、有效进展及超时/退出检查；只启动并清理 `fake_backend.ps1`。
- `verify_environment.ps1`：无进程启动的工具路径及无效根目录检查。
- `verify_offline.py`、`offline_fixture.c`、`offline_frames.S`、`offline_fixture.ld`：开发用 Python 生成合成 RV32 ELF/core 与已知内存；调用厂商编译器/GDB验证符号、栈、变量及缺失内存行为。链接文件不是芯片启动/生产链接脚本。正式解析适配可使用 PowerShell/.NET，无需发布 Python。
- `verify_foundation.ps1`：检查芯片描述结构、区间、配置无主动目标操作及 IDE XML 名称一致性。
- `migrate_layout_step_1.py`、`create_foundation_step_1.py`：本次一次性整理辅助文件，不属于回归套件；完成迁移后不要再次运行，更不能对这些文件执行通配批处理。
- `finalize_step_1.py`：本次检查与完成记录辅助文件，仅用于第 1 步收尾；后续步骤不能运行它覆盖接续状态。

结果摘要在 `../plans/step_1_report.md` 与 `step_1_result.json`。真实采集数据保留在工具 `captures/`，不放到可随发布删除的开发输出中。

第 2 步：test_capture.ps1 使用 fake_capture_backend.ps1 运行隔离进程回归；test_capture_real_mi.ps1 使用真实厂商 GDB 和第 1 步合成快照，不连接设备。结果见 step_2_report.md。

第 3 步：verify_offline.py 现也编译 offline_duplicate.c，夹具包含数组、指针、同名静态对象及局部变量拒绝场景。先将夹具输出到新的 artifacts/step_3 子目录，再运行 test_analyze.ps1（参数 OutputRoot、Fixture、IdeRoot）。PS5.1/7 均使用真实厂商 GDB，覆盖无 ELF、CFI 栈、变量/歧义/限定、无类型/展开、缺失/损坏内存、架构/布局/格式及输入边界，并检查源采集未改。Python 只供开发生成夹具，发布工具不依赖它。不要覆盖旧步骤的原始夹具。

test_analyze_failures.ps1 + fake_analyze_backend.ps1 只用于分析端异常路径，覆盖实际 30 秒日志心跳但无响应、崩溃、拒绝退出及最终报告写入失败；参数为 OutputRoot、Capture、Elf、IdeRoot。只启动/清理本次假 GDB，版本查询仍用真实厂商 GDB，不连接硬件。

第 4 步：build_demos.py 在独立复制的 Eclipse 配置/工作区/源码中调用原厂 CDT，实际生成链接共享源码的 Makefile 并构建两芯片、两模式；不改 IDE 安装和用户项目配置。create_demo_snapshots.py 从生成 ELF 的实际反汇编调用点/栈布局构造明确标记为 SYNTHETIC 的数据，不是模拟器或执行证据。test_demo_integration.ps1 用扩展假采集后端读出这些数据，再由真实 GDB 分析，测试采集格式闭环；可指定 ToolRoot 指向无 demos/_dev 的独立副本。package_candidate.py 生成本地完整/精简候选与 SHA256，不发布、不捆绑 IDE、不带用户 launch 未提交自定义。

2026-11-05：test_capture.ps1 增加无就绪日志/虚假就绪日志用例；假服务器真实绑定两个回环监听端口。短超时调整为 5 秒以避开冷启动 PowerShell 版本查询的时序噪声，产品默认仍为 120 秒。test_native_listener.ps1 以真实 OpenOCD 的 noinit、无 adapter/target 配置启动纯主机 Tcl 服务，验证无标准成功日志时端口仍可工作，并走正常清理路径；它不会初始化 Probe 或访问芯片。结果放 artifacts/20261105_startup_fix。

2026-12-11：正式采集限定未加密目标。认证专项诊断脚本和输入测试已移除；test_capture.ps1 与 fake_capture_backend.ps1 保留连接、寄存器/SRAM、超时和清理回归。

2026-12-11：HX280025/JTAG 增加 DirectDmiJtag 初始化回归，检查初始上下文记录、GDB 前后读数差异，以及错误 IDCODE/DTM 时停止写入和 GDB 连接。开发输出中的 native_dmi_test.tcl 使用显式 noinit 并替换扫描命令，验证实际 Tcl helper 的位编码与异常处理，全程无适配器和目标配置。

2026-12-11：移除退出保持认证布尔字段。采集回归不再篡改模板模拟认证，完整数据和成功 Halt/清理直接期望 Complete，缺块/读回警告仍为 Partial。分析夹具默认不含退役字段，另外覆盖旧字段 true/false 和旧源 Partial 的兼容读取。健康采集用例允许 30 秒无进展以容纳并行离线回归负载，专用 stall/log_only 探针仍为 5 秒，产品默认仍为 120 秒。输出放 artifacts/20261211_remove_exit_hold。

2026-12-11：test_analysis_presentation.ps1 离线重放本机 hx280025_led_trap_001 及原报告保存的 symbols.elf。检查无 ELF/IDE 的七 CSR 控制台显示、缺失 CSR 不冒充零、异常边界与未验证帧提醒、NO_COLOR/纯文本无 ANSI，逐项对比原解析帧、变量及 Issues 保持不变，并校验原采集未改。PS5.1/7 各3项通过，输出在 artifacts/20261211_analysis_presentation。此检查依赖本机实测包，不是产品依赖，也不连接硬件。
