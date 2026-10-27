# 第 2 步：采集端完成记录

日期：2026-10-27。分支 refactor/hx2000_attach_debug。未连接硬件；当前停止，等待用户继续第 3 步。

实现 scripts/capture.ps1、配置加载器及受管双输出流进程/MI 会话。HAAWKING_IDE_ROOT 解析厂商后端，支持预置模板和 configs/user 受限参数、无硬件 PrepareOnly、版本预检、新目录输出、暂停确认、40 个寄存器记录与全部声明 SRAM 分块读取。默认无进展 120 秒超时，持续状态提示，异常后保留部分数据，关闭本次后端。模板指纹配合局部 Git 行尾规则保证检出一致。

输出包含 summary、版本化 manifest/registers JSON、块二进制/SHA256、缺失区间、配置副本及日志。退出码 0/1/2 为 Complete/Partial/Failed。未尝试寄存器预先列全，不将缺失数据填零。停止时的输出失败可能使 manifest 落后于二进制，文档明确这一限制。

## 已执行验证

- PS5.1.19041.6456 和 PS7.6.5 各通过 14 组隔离后端回归：两型号完整读取、用户配置、缺块、畸形响应、无进展、崩溃、未 Halt、日志刷屏、清理失败、未知版本、未认证及输出失败，加配置/预检边界。
- 核对每个保存块的长度和 SHA256；完整/缺块/未尝试区间的字节账一致。完整 HX280025 为 45056 字节，HX2800137 为 32768 字节。
- 默认真实 120 秒无进展回归通过：总计 131039 ms（含启动/清理），132 次状态更新，保留 1024 字节并退出失败。此测试在区间统计修复前执行，超时/界面/清理实现未改；最终完整套件再次覆盖短超时及缺失区间。
- 真实厂商 GDB 12.1 MI 纯离线 core+ELF 验证：PC=0x00600058、SP=0x00012FD0、1024 字节和合成夹具一致，正常退出。不使用 GDB Python。
- 实际本机 IDE 路径 PrepareOnly 通过，不查询版本、不启动服务、不访问设备。

原始结果在忽略的 artifacts/step_2/ps51_verified、ps7_verified、default_timeout_final、native_mi_ps51_run_2。结构化汇总见 step_2_result.json。

发现并修复：字典记录 Sort-Object Start 不能可靠按地址排序，改用显式数值表达式；PS5 File.Replace 空字符串参数问题；真实 MI register-names 可能带前置字段；OpenOCD -l 会重定向就绪消息，改由主机记录双流。厂商 OpenOCD -d3 崩溃仍避开，使用 debug_level 2。

## 边界和接续

两个模板 ExitHaltVerified=false，读全也返回 Partial，不能用模拟测试替代退出保持 Halt、USB 接入无复位、CSR/SRAM 实际可访问性认证。不同客户 IDE/Probe/transport 仍需实测。未实现分析、未改演示应用、未发布、未合并/推送。用户 launch 自定义保留未提交，SHA256 与本步起始一致。

第 3 步以当前采集格式实现纯离线分析，不连接目标；ELF 可选，函数/偏移、尽力栈恢复及全局/静态对象查询，拒绝目标表达式执行。第 4 步再处理共用演示与板上验收。
