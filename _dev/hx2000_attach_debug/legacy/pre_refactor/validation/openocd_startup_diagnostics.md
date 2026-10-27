# 2026-10-24 OpenOCD 启动崩溃排查

状态：已定位与原始崩溃吻合的厂商 Flash bank 空指针依赖，配置已修正并通过离线解析；尚未重新连接目标验证。

用户使用 HAAWKING LINK 110V1-ISO，命令选择 JTAG、1000 kHz；OpenOCD V2.5.32 在识别 Probe 并输出“不向目标供电”后退出，Windows 返回 -1073741819，即 0xC0000005（原生访问冲突）。不能仅凭此码判断是芯片复位、安全状态还是某个 cfg 选项导致。

已确认并修复的脚本问题：

1. .NET Path.GetFullPath 按进程工作目录而不是 PowerShell 当前 Location 解析相对路径，导致用户已切换到 D 盘时日志仍解析到 C:/Users/lutia。两个入口的用户输出路径改为通过 PowerShell SessionState 路径 API 解析。
2. 厂商 OpenOCD 的 Tcl/Cygwin 日志处理会把 Windows 反斜杠当转义；原目录内实际出现名称类似 C:Userslutiaserver_running_001.log 的文件，内容仅为 jtag 和 1000。OpenOCD 的配置与日志路径统一传正斜杠。
3. 新增 -DebugLevel 参数。该厂商二进制帮助虽列出 -d<n>，离线实测 -d3 报 unknown option -- 3 并发生相同 0xC0000005；-d 3 会把 3 作为多余参数。实现改用 -c "debug_level 3"，不使用此短选项。这是排查中发现的额外兼容性问题，并非原始用户命令的已证实根因。
4. 报错同时显示有符号退出码及十六进制异常码。

已验证：PowerShell 语法、切换 Location 后的相对日志路径、PrepareOnly 参数；配置中无顶层 init/halt，唯一 halt 为未触发的 gdb-attach 事件。用 debug_level 3、正斜杠路径解析实际 cfg 后立即 shutdown，返回 0，详细日志成功写入指定路径。该验证没有执行 init，也没有访问 Probe。

下一步：在用户实验环境用修正后的脚本和新的日志文件名执行一次启动，将新日志最后的调试输出用于定位 init 内部的访问冲突。不添加 reset、解锁、SRAM 工作区或重新下载来绕过故障；bank 元数据根据以下已定位的厂商依赖补入。

## 第二份日志与二进制定位

用户第二份日志显示适配器初始化完成、JTAG IR capture 为 0x05，DTMCONTROL 成功读到 0x1071，随后记录 `riscv-013.c:2790 init_target(): init` 并终止。USB 枚举中其他设备失败不应解释为整体适配器初始化失败；日志的 TAP reset 也不能直接等同于 CPU reset。

检查实际厂商二进制：`D:/Haawking-IDE-2.3.17/haawking-tools/openocd/bin/openocd.exe`，SHA256 `6AD15CE6383A8193A48E0A9C1FB55DDC8C6C0F4833449F82FEF97E11113AAC02`。使用安装内 llvm-nm 和本机 objdump，仅离线读取符号及 x86-64 反汇编，不修改二进制、不启动 Probe。

关键静态调用路径：

```text
riscv_examine: 0x100525b77 调用 init_target
riscv_examine: 0x100525b85..0x100525b9a 随后跳转到 examine
examine:      0x10052058d 调用 get_flash_bank_by_name_noprobe(hx_driver_temp)
examine:      0x100520599 直接读取返回指针的 +0x10，没有 NULL 检查
bank lookup:  bank 列表为空时，0x10044635a 返回 NULL
```

因此初版配置完全没有 Flash bank 时，下一阶段必然触发无效指针访问，解释了为什么最后一条日志停在 init_target 而不是后续 DMI 交互。实际 Windows 异常指令地址未采集；结论依据是用户日志和该版本确定的空列表调用路径，不伪称已取得运行时调用栈。

修复：在芯片 `config/attach_only.cfg` 中保留原厂 `hxs320f280025c_edd` 的两个 bank 描述（bank0 0x600000/0x40000，bank1 0x640000/0x800）。只注册主机端描述，不执行 probe、erase、write、program、unlock 或 reset；继续 `gdb_flash_program disable`，增加 `gdb_memory_map disable`，避免 GDB 内存映射请求触发 Flash 驱动 auto-probe。其余 Attach 约束和目标 SRAM 工作区策略不变。

离线验证：解析修正后的实际 cfg、打印 `HX_ATTACH_CONFIG_PARSED` 后立即 shutdown，返回码 0；日志显示两个 bank 命令已注册，未执行 init，未初始化适配器。驱动 usage field missing 是该版本描述字段提示，解析并未失败。尚不代表板上启动或无复位验证已经通过。

下一次用户启动建议使用新的 `server_running_003.log` 并保留 DebugLevel 3。若仍失败，根据新的末尾日志判断是否已越过 examine 初始点，不再继续盲目修改接口、驱动或目标电源。
