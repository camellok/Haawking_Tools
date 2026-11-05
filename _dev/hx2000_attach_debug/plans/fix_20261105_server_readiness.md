# 2026-11-05 服务器就绪判断修复

用户 HX280025 实测停在 Start debug server，120 秒后失败，读出 0/45056 字节。日志能识别 Probe，仅记录 telnet server disabled，没有标准 Listening on port 消息；Tcl 清理端口响应，进程正常退出。此前假后端总是打印标准就绪消息，未覆盖厂商差异。

离线核对本机厂商 OpenOCD V2.5.32：add_service 的 listen/getsockname 成功路径直接加入服务链，没有标准监听成功日志。真实 noinit、无 adapter、无 target 的纯主机服务也复现了端口可用且无标准日志；通过 Tcl 计算 1+1=2 并正常退出。没有重连用户样机。

修复：采集端 0.2.1-dev 通过 .NET GetActiveTcpListeners 被动查询两个配置的 IPv4 回环监听端口，两个均出现且本次进程仍存活后才启动 GDB。不通过探测连接触发 gdb-attach/halt；不新增目标命令，不调整 cfg、SRAM、CSR 或认证字段。新 Connection 元数据保存诊断信息。端口状态轮询不延长无有效进展计时。

同时在 Tcl shutdown 后以 500 ms 上限等候首个响应/EOF，避免过早关闭连接与厂商最终写入竞争；收尾仍有界，强制终止不报成功。真实纯主机服务通过共享清理函数退出验证。

回归增加 no_ready_log（两端口真实监听，不输出就绪日志仍完成采集）和 log_only（输出就绪日志但未绑定 GDB，超时且不启动 GDB）。假后端现在绑定真实双端口。产品默认 120 秒不改，开发短超时从 1 秒改为 5 秒，避免冷 PowerShell 启动/版本查询抢占原一秒阈值。

PS5.1/PS7 结果及 native_listener_verified/result.json 记录在忽略的 artifacts/20261105_startup_fix。PS5.1 完整套件验证端口就绪修复；最终 Tcl 收尾改动另以 PS5.1 真实 noinit 服务验证，PS7 完整套件包含最终收尾代码。既有超时、崩溃、缺块、畸形响应、未 Halt、刷屏、清理失败及输出失败仍覆盖。

用户的 hx280025_stall_001、ELF 归档、launch 和 language.settings.xml 均未改；未执行真实采集、复位、烧写或解锁。板上仍需用户用新输出目录复测。10 月旧候选 ZIP 未重打包，当前仓库脚本包含修复。
