# 执行接续记录

更新日期：2026-12-11
分支：refactor/hx2000_attach_debug

## 当前检查点

2026-12-11 LED 演示更新：两个工程继续共用 common/app/demo_app.c/.h。通过 device.h 的 LED1 宏配置 GPIO，当前 HX280025 GPIO31、HX2800137 GPIO24。默认改为 RUNNING，前台每循环约延时 1 ms、每 250 次翻转 LED；STALL 可选，第 65536 次循环进入原五层停滞调用链，LED停止翻转。已更新 demos/README。

使用已登记 haawking-2.3.17 / Debug 离线构建两个型号两种模式共四份产物，全通过。共用构建入口暂不支持 linkedResources，因此仅在 _dev/artifacts/20261211_led_demo/staging 的隔离副本展开 demo_app，并重映射 main 的相对头文件路径后调用原入口。每份 HX2800137 有87条、HX280025有123条未使用链接参数警告，各另有8条IDE manifest诊断。STALL符号链存在，四份HEX均无OTP数据。verification.json记录产物路径。尚未烧录或验证实际LED接线。
2026-12-11：按用户批准范围清理自定义认证实现和配置。研发已确认加密芯片无法通过当前方式进行现场调试采集，后续板上验证使用未加密的 HX280025 和 HX2800137。正式采集流程为连接、暂停、读取寄存器/SRAM、退出清理。配置仅接受模板、传输、速度和适配器序列号。

两个演示工程的 .haawking 来自 IDE 2.3.17 对应型号 profile/src，launch 由公共模板和对应型号 LaunchSettings 生成，并绑定本工程名称、ELF 路径和构建配置。原厂 SDK 保留用于正常编译。旧认证专项诊断脚本和计划已清理，开发归档的批量删除被自动审批拒绝后，用户决定先保留清单中的 671 项副本。

未加密目标的完整硬件采集验收待进行。本轮只做文件整理与离线回归。

## 四步状态

1. 可行性验证与基础整理：完成（离线，不含硬件验收）。
2. 采集端：完成（隔离后端/真实 GDB 离线验证，未板上验收）。
3. 离线分析端：完成（PS5.1/7 真实 GDB + 合成快照、异常后端回归）。
4. 共用应用演示、集成验证与发布整理：软件完成；两芯片两模式原厂 CDT 构建、PS5.1/7 合成数据闭环、完整/精简候选通过。真实板上验收 UNKNOWN。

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
