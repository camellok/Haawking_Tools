# HX2800137 原生初始化序列最小修正

2026-11-06。版本标识 `0.4.1-dev`。本子任务只做离线核对、正式元数据/受限读取序列修正和模拟测试，不操作硬件，不读取真实密码，不自行提交或推送。

## 实板观察的范围与用户更正

用户最终明确 HX2800137 这块板也有密码，且已经断开板卡。因此，它不是未加密对照，先前目录名中的 `unprotected` 仅是最初测试意图，不是事实判定。

验证 agent 在旧 profile 下观察到两区初始 CR=0x00080000、锁存后 CR=0x00400000，LP=0xffffffff、ZSB=0x640040/0x640440。未输入密码、KEY 写入计数为0。开发只读路径标记 AccessNotConfirmed 后，原生/GDB PC/SP 均0，misa=0x40001124，部分低地址 SRAM 一致且非全零。该观察不能归因为“未加密也全零”，也不能作为应用或栈有效性的证明。

用户断开后全部硬件测试停止，修正尚未实板复验。现有保护 gate 保持不变，没有加入默认密码尝试或放宽采集条件。

## 明确的原生代码依据

本机 OpenOCD V2.5.32 的 ID 0x77c03 分支（`target_unlock+0x2d4`，0x1004e9654）调用 `hxs320f2800137_edb_unlock`（0x100461df0）。该原生函数的主机只读前置行为表明：

- Zone1 ZSB 配置读取偏移：0x10、0x14、0x18、0x1c、0x28、0x2c、0x30、0x38、0x3c。
- Zone2 ZSB 配置读取偏移：0x10、0x14、0x18、0x1c、0x28、0x2c、0x30。
- 原 profile 共用的 0x10..0x2c 表遗漏了上述字段，并把不在该原生 ZSB 配置序列内的 0x20/0x24 放入了列表。
- 0x1004620ea..0x100462103 在 Zone1 的密码 dummy read 前重读物理 OTP 0x640000/4/8；0x100462198..0x1004621b4 对 Zone2 重读 0x640400/404/408。
- CSMPSWD0..3 位于各自 ZSB+0/4/8/c，和 SDK `dcsm.h` 一致。CR UNSECURE 为 bit21，ARMED 为 bit22，OpenMask=0x600000 正确。

这些是已有厂商实现中明确可见的读取顺序。此次只移植这些读取项，不调用 native unlock 外围流程、不添加它可能包含的写操作。正式工具仍先完成两个 Zone 的锁存读取、检查全部必要密码，再执行既有 KEY 写入策略；不把有密码原生流程中区间写入时序完全等同为本工具 gate 的实现。

## 修改范围

- `hx2800137/capture.psd1`：配置读取偏移改为每区独立声明；启用 `ReloadOtpLinkPointersBeforePassword`；保留密码偏移与状态掩码。
- `security_support.ps1`：读取偏移支持 Zone 元数据覆盖；仅当已维护 profile 显式启用时，在该 Zone 的密码锁存读取前加入三个物理 OTP 指针读取。
- 025 沿用原全局偏移 fallback，profile/attach.cfg 未改，读取序列逐项回归保持一致。
- 更新137 profile的catalog SHA256；两个profile哈希均复核匹配。
- 版本标识改为0.4.1-dev，采集说明明确“离线修正、实板待验”，不称137已解锁成功。
- 没有改变任一密码字段、KEY写地址/数量、全Zone保护gate、RAMOPENFRC/CLR、reset、Flash probe/erase/program、PC写入或resume行为。

## 离线验证

结果根目录：`_dev/hx2000_attach_debug/artifacts/20261106_hx137_native_sequence`，均为忽略的模拟/测试输出，不含客户密码。

- `capture_ps51/result.json`：Windows PowerShell 5.1，9项通过。
- `capture_ps7/result.json`：PowerShell 7.6.5，9项通过。
- 用例包含025/137成功、非全1 Link Pointer、已开放区、密码拒绝、缺密码、超时；新增137无凭据用例检查 KEY 写入为0、GDB不启动、应用采集字节为0。
- 原生序列独立表在测试中逐项核对 Zone1/Zone2 配置、各区指针重读、密码锁存和 KEY 前缀；025旧序列同时核对，不从待测profile生成期望值。
- `config_ps51/result.json`、`config_ps7/result.json`：各20项输入/SDK/指纹测试通过；新增独立原生元数据断言，包含137两区配置差异及指针重读开关。
- `git diff --check`通过。版本字符串是在行为回归复制后标为0.4.1-dev，不影响已测读取逻辑。

## 保护状态解释的文档边界

SDK `DCSM_getZone1/2CSMSecurityStatus` 只解释单个Zone状态；`DCSM_getRAMZone` 则读取 COMMON+RAMSTAT1 的两位字段，并明确3代表“不属于任何zone或该section已unsecure”的 FULL_ACCESS。因此不能仅凭两区 CR 未开放，就推断全部 SRAM 或全部 CPU 寄存器均不可读。SDK没有提供这种全局推论的依据。

但本轮并未据此放宽产品 gate；开发 AllowUnconfirmedReads 路径不进入正式CLI。后续任何行为调整仍需新的明确证据与独立判断，不能把当前137有密码板误当未加密基线。
