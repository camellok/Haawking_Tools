# 故障现场采集（开发验证版）

适用于独立供电样机在长运、试产中停止工作后保存状态。Probe 事先物理连接，故障后再用 USB 连接电脑。采集无需 ELF，也不依赖演示程序。脚本不发出复位、烧录、擦除或继续运行命令。连接后会 Halt，会改变 CPU 的运行/调试状态，不能承诺时间行为完全无扰动。

本工具仅适用于未加密芯片。研发已确认加密芯片无法通过当前方式进行现场调试采集。使用前由操作者确认芯片未加密。

未加密 HX280025C EDD / JTAG / HAAWKING LINK 110V1-ISO / IDE 2.3.17 已通过采集、离线分析和退出保持 Halt 功能验证。电气层面的 USB/复位观测、HX2800137 与 cJTAG 待测，具体证据见 [板上验证](hardware_validation.md)。模板级认证标志仍为 false。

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

采集端 0.5.0-dev 使用连接、暂停、GDB 读取和退出清理流程。用户 cfg 仅接受型号模板、传输方式、速度和适配器序列号。

0.5.1-dev 的 HX280025/JTAG 初始化延后目标 examine，跳过厂商链扫描入口。使用标准 DAP_SWJ_Sequence 同步 TAP，验证 IDCODE、DTM 版本、地址宽度和状态后，激活 DM 并发送标准 haltreq。只有读到停机确认后才读取初始 PC/SP/RA、DCSR 和关键 CSR，随后执行目标 examine 并连接 GDB。Connection.InitializationMode 为 DirectDmiJtag，InitialContext 保存这些原始读数；原始 PC/SP/RA 与 GDB 读数不同会增加 ReadbackWarnings。同步 TAP 使用 TMS 时钟，CPU 控制仅写 dmactive 和 haltreq。

该顺序已在未加密 HX280025C EDD 的正常运行和软件停滞现场取得有效 PC/SP、CSR 和全部声明 SRAM，初始 DMI 与后续 GDB 的共同寄存器读数一致。HX2800137 和 cJTAG 当前沿用 VendorInit 路径，尚待各自硬件验收。

configuration/selected_input.cfg 由校验后的连接参数重建，省略原始注释。Configuration.InputFingerprintScope=SanitizedConfiguration 沿用已有格式，InputSha256 对该重建文件计算。旧采集包保持按各自格式解析。

PC 与 SP 同时为零时产生 ReadbackWarnings，结果为 Partial。未加密目标的有效现场回读需要板上验证。

| 文件 | 内容 |
| --- | --- |
| summary.txt | 状态、字节数、暂停确认、退出认证和清理摘要 |
| manifest.json | SchemaVersion=1，环境/配置指纹、区域、块清单、SHA256、缺口和错误 |
| registers.json | PC、x0–x31、7 个 CSR，每项为 Read、Missing 或 NotAttempted |
| memory/*.bin | 原始二进制，每块最多 1024 字节，只保存地址连续、响应完整的块 |
| configuration/ | 模板、采集描述、校验后重建的连接参数副本 |
| logs/ | 本次后端 stdout/stderr 和 GDB 命令 |

CSR 为 mstatus、mie、mtvec、mepc、mcause、mtval、mip；不可读或未暴露时记为 Missing，不猜测值。预设 SRAM：HX280025 为 45056 字节，HX2800137 为 32768 字节，来自原厂工程，实际可读性待板上验收。

0.2.2-dev 起同时识别厂商的 hx_mie/hx_mepc/hx_mcause/hx_mtval/hx_mip 等名称，报告仍使用统一 CSR 名称，并保存 GdbName/GdbNumber 供核对。若 PC 和全部 GPR 均读成零，会保留原始数据并在 ReadbackWarnings 中提示核对调试访问/安全/启动状态，结果不能为 Complete。此提示不将所有零值内存判为错误；ReadRamBytes 仅表示已完成的字节传输，不证明被保护区域的回读就是应用真实状态。

地址按字节计，End 不包含结束地址，RV32、小端。块字段为 Region、Start、End、Length、Status、File、Sha256、Error。MissingRanges 包含未读取范围，不补零。寄存器 Value 是无符号数值，Hex 为八位十六进制字符串，未读值为 null。

SnapshotAtomic=false：目标暂停后顺序读取，不能宣称 DMA/其他执行单元也被冻结。JSON 分别原子替换，整个目录不是事务；输出失败时最后清单可能落后于二进制，不能凭散落文件宣称完整。保留整个目录交给支持人员，注意 SRAM 可能包含客户数据。

离线分析见 [分析说明](analyze.md)；旧脚本输出不属于本格式。
