# PowerShell 直接调用 GDB 的板上对照（2026-11-06）

## 最新更正：HX2800137 也有密码，板卡已断开

用户随后明确更正“这个板子也有密码”，并告知已经断开板子连接。这条信息覆盖下文实验开始时的“未加密板”假设。HX2800137 不是未加密对照；其所有RequireUnprotected/NoCredentials结果只表示没有加载凭据、没有写KEY，并不表示芯片无保护。

30项读取证据是带密码目标在AccessNotConfirmed、SecurityGateNotSatisfied状态下的只读数据，不能用于排除密码影响，也不能据此将零值归因于密码。不同型号、无同固件、未确认安全开放等限制同时存在。

收到停止指令时上一轮后端已正常退出；不再连接、复验或启动任何真实后端。没有给137使用025凭据，没有修改原始JSON证据或重命名结果目录。后续profile/catalog修正即使就绪也不进行板测，除非用户重新接板并明确恢复测试。

本次由 direct_gdb_validation agent 独占硬件。没有运行 capture.ps1 或 Invoke-HxCapture，没有修改产品脚本、IDE配置或固件。

## 入口和结果

独立入口：`_dev/hx2000_attach_debug/regression/direct_gdb_validation.ps1`。

```powershell
powershell.exe -NoProfile -File .\_dev\hx2000_attach_debug\regression\direct_gdb_validation.ps1 `
    -OutputRoot .\_dev\hx2000_attach_debug\artifacts\20261106_direct_gdb\new_unique_directory
```

现有结果：`_dev/hx2000_attach_debug/artifacts/20261106_direct_gdb/owned_backend_001/direct_gdb_result.json`，42项脱敏命令/响应。重复时必须使用新目录，且须先协调硬件独占权；不能与IDE或其他采集同时连接仿真器。

脚本复用了已审核的进程/传输辅助与DCSM认证函数；自行建立上下文、启动OpenOCD/GDB、执行命令和记录结果，并未调用采集业务流程。密码由本地内联用户cfg只读解析；认证阶段至进程退出停止后端日志。没有复制原始cfg、保存密码值或计算含密码的指纹。

## 当前观察

- 起始时没有发现运行中的OpenOCD/GDB进程，故不存在可直接复用的IDE调试服务。仅列出了进程名、PID和端口，没有读取其完整命令行。
- 独立OpenOCD init完成后、脚本显式halt之前，targets已经显示halted。不能由此判定板子在连接之前是否在运行。
- 两区认证均从CR8，经AfterLatch40到After60，UNSECURE和ARMED置位。
- GDB连接之前，Tcl原生`reg pc force`、`reg sp force`均0；`mdw 0x10320 12`的48字节全零。
- GDB不加载ELF时，`info registers pc sp ra`、`-data-evaluate-expression $pc/$sp`、`-data-list-register-values x 32 2`均为0。
- 原生monitor force后直接读MI，以及随后`maintenance flush register-cache`再读MI，仍均为0。没有观察到“原生寄存器非零、GDB缓存为零”的失配。
- 仅使用`-file-symbol-file`加载主机ELF（没有load/download）后，同样的三路寄存器读取仍为0，按地址读取SRAM仍全零。
- ELF符号地址正确：counter10320、sample_ptr10018、samples10328、status10338；按符号读取值均0，status各字段全零。
- 最后Tcl原生回读与GDB观察一致，目标仍halted。正常disconnect、GDB退出、同一Tcl连接shutdown后，所有本次owned后端均正常清理。报告CleanupComplete=true、HaltBeforeExit=true。

因此本次直接GDB验证没有获得有效现场，也没有证据支持通过改变capture的MI解码或单纯追加GDB缓存刷新即可解决问题。有效数据缺失在GDB建立连接之前已经可见。

## 离线补充

旧无密码诊断日志中的“Detected 4 harts”不代表4个可用CPU。其hart1/2/3的DMSTATUS均3082（allunavail/anyunavail），只有hart0可用；不应据此盲目选择其他hart。

当前发现Haawking-IDE进程PID37652，但普通权限Get-Process未返回其Path。launch中的serverExecutable使用`${openocd_path}/${openocd_executable}`宏。未读取IDE密码字段或进程命令行去推断真实后端路径。

补充核查：工具根目录与demos目录两个工作区的openocd.prefs均只有server/client执行文件宏；在这两个工作区.settings中没有找到对应工具根目录宏的显式路径覆盖。独立脚本的IdeRoot默认严格为D:\Haawking-IDE-2.3.17，并以Get-HxTools生成的绝对路径启动后端，不查询PATH。实际版本记录为OpenOCD2.5.32、GDB12.1；运行中的IDE安装根目录仍待根agent通过只读ExecutablePath核对。

## 边界和接续

没有发reset、probe、erase、program、设置PC、resume/continue命令。没有复位或恢复执行来制造非零数据。GDB只加载了主机符号文件，未把ELF内容作为现场RAM数据。

硬件独占权已释放，当前所有本次创建的后端均已退出。根agent和优化agent已收到结果。下一步应基于连接前/初始化阶段证据或已知有效运行状态对照继续，不能将本次传输成功误认为功能通过。

## HX2800137 未加密/无固件对照

用户确认换接HX2800137且没有测试程序后，root授权一次公开模板只读实验。入口已参数化：

```powershell
powershell.exe -NoProfile -File .\_dev\hx2000_attach_debug\regression\direct_gdb_validation.ps1 `
    -Config .\tools\hx2000_attach_debug\configs\templates\hx2800137\attach.cfg `
    -RequireUnprotected -NoFirmware -PrepareOnly
```

RequireUnprotected（别名NoCredentials）只允许两个受维护公开attach.cfg，在读取配置前拒绝所有用户cfg，避免误读取真实密码；同时拦截任何目标写命令。NoFirmware（别名SkipElf）不打开或加载demo ELF，不查询g_demo_*，仅计划读取该profile首个SRAM区的48字节，不将未初始化RAM为零判失败。普通有固件模式则从对应型号ELF的真实counter符号获取地址，不再硬编码025地址到137。

PrepareOnly结果：ExpectedId=0x77c03、TemplateId=hx2800137_ede、CredentialCount0、HardwareAccess=false、BackendStarted=false、ElfLoaded=false，SRAM范围0x0..0x2f位于公开profile。

真实结果：`artifacts/20261106_direct_gdb/unprotected_137_no_firmware_001/direct_gdb_result.json`。连接成功，但两Zone CR从00080000读锁存后为00400000，ARMED置位、UNSECURE未置位；指针均ffffffff，ZSB640040/640440。依据既定保护边界停止，没有启动GDB，没有读取demo变量、没有写KEY，KeyWritesIssued=0、KeyWriteAttempted=false、CredentialsLoaded=false、两个Zone Attempted=false。正常清理、保持Halt，无进程残留，硬件权已释放。

这不是“用户板实际加密”的结论：未加密声明与当前主机观察存在差异，需离线核对137状态/初始化步骤。没有用FFFFFFFF等默认密码去解锁，也没有烧入测试程序。型号不同且没有同固件，不能据此次结果得出加密导致零回读的因果结论。

## 经 root 授权的未确认访问只读旁路

仅开发入口新增AllowUnconfirmedReads，默认关闭，且必须同时RequireUnprotected和NoFirmware才允许。它只在两个Zone的锁存读取已有完整状态、没有KEY尝试、写命令计数仍为0时，允许越过产品保护门禁继续只读；不会修改正式工具的门禁。结果显式标记AccessNotConfirmed/SecurityGateNotSatisfied，不作为有效应用快照。

`unprotected_137_unconfirmed_reads_002`完成30项原生/GDB对照。两个Zone仍AfterLatch00400000，Attempted=false；CredentialsLoaded=false、KeyWritesIssued0、KeyWriteAttempted=false；没有ELF/固件解释。

- PC/SP/RA原生和GDB均0，force加GDB flush后不变；无固件时不据此判应用失败。
- mstatus1800、misa40001124，GDB正常解释RV32CFIM。
- profile内首48字节SRAM两路完全一致，0x10为0000bb02、0x14为3，其余0；证明当前并非所有读取只能返回零，不证明所有SRAM访问均有效。
- 两个Zone GRABRAM1R（219440/2194c0）均0，只记录原值，不改归属。
- DMCONTROL1、DMSTATUS382、ABSTRACTCS8000002、SBCS20150407。
- 正常清理、保持Halt。第一份unconfirmed_reads_001曾因开发脚本集合转换异常停止，未启动GDB、零KEY写；已用ToArray修正后取得上述002完整证据。

root曾要求等优化agent对照137 native初始化顺序修正后复验；准备增加COMMON RAMSTAT1=219520读取，SDK two-bit=3仅解释LS0定义范围，不将其外推到其他RAM区域。该项已经写入脚本，但用户随后更正板卡也有密码并断开连接，故未执行下一轮硬件；这项后续计划已暂停。
