# 故障现场采集（开发验证版）

适用于独立供电样机在长运、试产中停止工作后保存状态。Probe 事先物理连接，故障后再用 USB 连接电脑。采集无需 ELF，也不依赖演示程序。脚本不发出复位、烧录、擦除或继续运行命令。配置本地密码后允许必要的 DCSM 认证寄存器写入。连接后会 Halt，会改变 CPU 的运行/调试状态，不能承诺时间行为完全无扰动。

当前仅完成离线验证。两个模板均未板上认证：USB 接入、连接初始化、退出保持 Halt 尚需演示板验收，再用于客户现场。

## 环境与预检查

支持 Windows PowerShell 5.1 和 Windows 上的 PowerShell 7。需要允许 FullLanguage、脚本运行、厂商子进程和本机回环通信。输出目录需要创建、写入和同目录原子替换权限。默认不要求管理员；受企业策略限制时按公司流程允许脚本/厂商工具，脚本不修改策略。

在工具根目录执行，IDE 路径以实际安装为准：

```powershell
$env:HAAWKING_IDE_ROOT = 'D:\Haawking-IDE-2.3.17'
.\scripts\capture.ps1 -Config .\configs\templates\hx280025\attach.cfg -PrepareOnly
```

也可在 Windows 用户环境中持久设置变量。PrepareOnly 只检查文件、模板和路径，不启动后端、不查询版本、不连接硬件。当前允许 OpenOCD V2.5.32 和 GDB 12.x（本机离线实测 12.1）。其他版本在连接目标前拒绝，需维护者补充验证；不同 IDE 不能视为已全面兼容。

HX2800137 选择 `configs/templates/hx2800137/attach.cfg`。默认 JTAG、1000 kHz。调整传输、速度或 Probe 序列号时，从对应 user_config.cfg 复制到 configs/user，遵循该目录 README。不要修改模板或使用 IDE 下载 cfg 代替。

## 采集步骤

保持样机独立供电，故障发生后接入 Probe USB，关闭占用同一 Probe 的其他调试会话：

```powershell
.\scripts\capture.ps1 -Config .\configs\templates\hx280025\attach.cfg `
    -Output .\captures\现场_001
$LASTEXITCODE
```

输出目录必须是新目录。省略 Output 时，在当前工作目录的 captures 下生成唯一目录。不要拔 USB、断电或手动复位。完成后自动返回 PowerShell，无需单独运行旧 start_attach_server/collect_context。

界面约每秒更新阶段、字节数、耗时和无进展倒计时，约每五秒输出一行状态。默认连续 120 秒没有有效进展才超时，正常总读取时间不受两分钟限制。日志/心跳不重置计时。单块读取报错会记缺口并继续；超时或后端退出时保留已有数据，进入有界清理，额外可能耗时数秒。仅关闭本次创建的后端，清理失败或强制终止不报成功。

采集端 0.2.1-dev 起，以主机操作系统中的 GDB/Tcl 回环监听端口判断服务器就绪，不依赖 OpenOCD 的 `Listening on port` 日志。这版厂商 V2.5.32 没有该标准成功提示，旧脚本可能在服务器已工作时仍等待至超时。检查端口不会建立 GDB 探测连接或触发额外 Halt。manifest 的 Connection 保存端口、判断方法和最后观察状态，ReadyObserved 只表示服务曾就绪，不替代后续目标 Halt 确认。

| 退出码 | 状态 | 含义 |
| --- | --- | --- |
| 0 | Complete | 全部预定数据且退出保持 Halt 已认证 |
| 1 | Partial | 数据有缺项，或退出保持 Halt 未认证 |
| 2 | Failed | 连接、暂停、超时、后端、输出或清理失败 |

**当前两个模板读全仍应为 Partial，因为 ExitHoldVerified 尚为 false。** 不要手改认证标志消除提示。Failed 也可能有可用数据，请保留整个目录。

## 采集格式

0.3.0-dev 起在读取应用寄存器/SRAM 前检查两个 Zone 的 DCSM CR。仅当模板声明的 ARMED 和 UNSECURE 均置位时确认开放；其他状态视为未开放，不依据全零内存猜测。0.3.2-dev 起先通过 Tcl 完成影子指针/锁存区初始化，复查有效状态，再判断是否需要密码；所有需要的 Zone 密码先检查齐全，再开始 KEY 写入。受保护且未配置对应密码时停止，退出码为 2，GDB 不会启动。密码配置方法见 [用户配置](../configs/user/README.md)。

按对应型号 SDK 的 Link Pointer 选取 ZSB，并按厂商调试器顺序读取两个 Zone 的配置区，再读取两个 Zone 的密码锁存区，完成这些前置读取后才允许写任一 Zone 的 CSMKEY。每区四个 KEY 在同一 Tcl 请求中连续写入，立即复查 CR。每个受保护 Zone 仅尝试一次；错误、超时或未确认开放即停止，不试默认密码，不复位、不擦除，不调用 Flash probe、ROM 程序或通用 unlock。只有认证通过后才连接 GDB，再清除其缓存，各寄存器通过 OpenOCD `reg <name> force` 强制回读。HX280025 双区 CR=0x60 已板上验证；寄存器与应用 SRAM 的有效现场回读仍未通过，不能把认证成功等同于采集验证完成。HX2800137 仅完成模拟验证；ALLZERO/ALLONE 原始标志只记录，不据此断言芯片损坏。

manifest.Security 记录各 Zone 的 Before（初始化前）、AfterLatch（锁存读取后）、After（最终）、Attempted（是否尝试 KEY 写入）、Status，以及 BackendLogsSuppressed。初始化后已开放的区不会写 KEY。敏感初始化开始后所有后端日志停止落盘（含退出阶段的延迟回显），不会归档密码值或 dummy read 的值；认证失败错误也会脱敏。结构化结果及 SRAM 正常保存，因此日志截断属于预期行为。Tcl 使用同一条持久控制连接发送命令与 shutdown；CleanupDiagnostics 记录退出码、强制终止等情况，不含命令、密码或后端原始错误文本。

0.3.1-dev 修正主机 Attach 的前置条件：先读取两个 Zone 的三个物理 OTP Link Pointer，加载影子指针，再选择 ZSB；不能假定 Boot ROM 已完成加载。按厂商调试器读取 ZSB 配置与密码字，所有读取值都不写入日志。HX280025 的密码字位于 ZSB+0x10..0x1c，HX2800137 位于 ZSB+0x00..0x0c。清单仅记录加载后的 LinkPointer 与 ZsbAddress，便于核实所选区域，不保存密码区内容。

0.3.2-dev 修正跨 Zone 顺序、认证早于 GDB 的时序和持久 Tcl 通道清理。PC 与 SP 同时为零时，即使其他寄存器非零也会产生 ReadbackWarnings，结果不能为 Complete。实际测试中曾出现认证成功、45056 字节传输完成但 PC/SP 和应用 RAM 仍为零，ELF 分析会拒绝 PC 位于可执行范围之外的输入。该问题仍在排查；不要用 reset init、设置 PC 或烧录的办法制造 Attach 成功结果。

0.4.0-dev 将密码合入用户 cfg：ATTACH_ZONE1_KEY0..3、ATTACH_ZONE2_KEY0..3 各接受八位十六进制数，可带 0x。原 ATTACH_PASSWORD_FILE 不再支持。采集包中的 selected_input.cfg 是仅含连接参数的脱敏重建结果，原始注释也不复制。Configuration.InputFingerprintScope=SanitizedConfiguration 表示 InputSha256 只覆盖脱敏副本，不覆盖密码，不是原用户文件的摘要。旧采集包缺少此 Scope 时沿用其原格式解释。本次仅调整配置、脱敏与归档，既有 PC/SP 回读问题仍未解决。

0.4.1-dev 按本机厂商 OpenOCD 2.5.32 的原生读取序列修正 HX2800137：Zone1 的 ZSB 配置偏移为 0x10、0x14、0x18、0x1c、0x28、0x2c、0x30、0x38、0x3c，Zone2 为 0x10、0x14、0x18、0x1c、0x28、0x2c、0x30；每个 Zone 读取自身密码锁存区前，再读该区三个物理 OTP Link Pointer。HX280025 序列不变，没有加入 RAMOPEN、复位或其他目标写入，也没有放宽保护检查。该修正目前仅完成原生代码核对与离线回归；现有 HX2800137 验证板也带密码，不能作为未加密对照。本轮板卡已断开，尚未进行修正后的实板复验，不能宣称解锁或有效现场回读成功。

| 文件 | 内容 |
| --- | --- |
| summary.txt | 状态、字节数、暂停确认、退出认证和清理摘要 |
| manifest.json | SchemaVersion=1，环境/配置指纹、区域、块清单、SHA256、缺口和错误 |
| registers.json | PC、x0–x31、7 个 CSR，每项为 Read、Missing 或 NotAttempted |
| memory/*.bin | 原始二进制，每块最多 1024 字节，只保存地址连续、响应完整的块 |
| configuration/ | 模板、采集描述、所选输入的脱敏副本（不含密码或原注释） |
| logs/ | 本次后端 stdout/stderr 和 GDB 命令 |

CSR 为 mstatus、mie、mtvec、mepc、mcause、mtval、mip；不可读或未暴露时记为 Missing，不猜测值。预设 SRAM：HX280025 为 45056 字节，HX2800137 为 32768 字节，来自原厂工程，实际可读性待板上验收。

0.2.2-dev 起同时识别厂商的 hx_mie/hx_mepc/hx_mcause/hx_mtval/hx_mip 等名称，报告仍使用统一 CSR 名称，并保存 GdbName/GdbNumber 供核对。若 PC 和全部 GPR 均读成零，会保留原始数据并在 ReadbackWarnings 中提示核对调试访问/安全/启动状态，结果不能为 Complete。此提示不将所有零值内存判为错误；ReadRamBytes 仅表示已完成的字节传输，不证明被保护区域的回读就是应用真实状态。

地址按字节计，End 不包含结束地址，RV32、小端。块字段为 Region、Start、End、Length、Status、File、Sha256、Error。MissingRanges 包含未读取范围，不补零。寄存器 Value 是无符号数值，Hex 为八位十六进制字符串，未读值为 null。

SnapshotAtomic=false：目标暂停后顺序读取，不能宣称 DMA/其他执行单元也被冻结。JSON 分别原子替换，整个目录不是事务；输出失败时最后清单可能落后于二进制，不能凭散落文件宣称完整。保留整个目录交给支持人员，注意 SRAM 可能包含客户数据。

离线分析见 [分析说明](analyze.md)；旧脚本输出不属于本格式。
