# 2026-10-24 OpenOCD 启动崩溃排查

状态：原始硬件初始化崩溃尚未定位，未重新连接目标。

用户使用 HAAWKING LINK 110V1-ISO，命令选择 JTAG、1000 kHz；OpenOCD V2.5.32 在识别 Probe 并输出“不向目标供电”后退出，Windows 返回 -1073741819，即 0xC0000005（原生访问冲突）。不能仅凭此码判断是芯片复位、安全状态还是某个 cfg 选项导致。

已确认并修复的脚本问题：

1. .NET Path.GetFullPath 按进程工作目录而不是 PowerShell 当前 Location 解析相对路径，导致用户已切换到 D 盘时日志仍解析到 C:/Users/lutia。两个入口的用户输出路径改为通过 PowerShell SessionState 路径 API 解析。
2. 厂商 OpenOCD 的 Tcl/Cygwin 日志处理会把 Windows 反斜杠当转义；原目录内实际出现名称类似 C:Userslutiaserver_running_001.log 的文件，内容仅为 jtag 和 1000。OpenOCD 的配置与日志路径统一传正斜杠。
3. 新增 -DebugLevel 参数。该厂商二进制帮助虽列出 -d<n>，离线实测 -d3 报 unknown option -- 3 并发生相同 0xC0000005；-d 3 会把 3 作为多余参数。实现改用 -c "debug_level 3"，不使用此短选项。这是排查中发现的额外兼容性问题，并非原始用户命令的已证实根因。
4. 报错同时显示有符号退出码及十六进制异常码。

已验证：PowerShell 语法、切换 Location 后的相对日志路径、PrepareOnly 参数；配置中无顶层 init/halt，唯一 halt 为未触发的 gdb-attach 事件。用 debug_level 3、正斜杠路径解析实际 cfg 后立即 shutdown，返回 0，详细日志成功写入指定路径。该验证没有执行 init，也没有访问 Probe。

下一步：在用户实验环境用修正后的脚本和新的日志文件名执行一次启动，将新日志最后的调试输出用于定位 init 内部的访问冲突。在取得证据前，不添加 reset、解锁、Flash bank、SRAM 工作区或重新下载来绕过故障。
