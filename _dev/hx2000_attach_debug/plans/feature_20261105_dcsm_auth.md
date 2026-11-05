# DCSM 可选认证：2026-11-05

用户认可 cfg 引用独立密码文件后实施，不重新索要设计批准。实际密码不在聊天收集，不读取 IDE 中可能保存的凭据。

## 实现边界

- configs/user cfg 增加 ATTACH_PASSWORD_FILE，只接受同目录简单 .psd1 文件名。
- 受限数据文件 SchemaVersion=1，Zone1/Zone2 各四个八位 hex 字符串，KEY0..3 顺序。错误脱敏，禁止未知字段、占位符、可执行表达式、链接、过大文件。
- 按已哈希的对应 capture.psd1 读取两个 CR。ARMED|UNSECURE 均置位才开放。所有需要的 Zone 密码先检查齐全，再开始写入。
- HX280025：Base 0x39400/0x39450，OTP 0x7A0000/0x7A0400，LinkTopBit28，ZSB=(bit+3)*0x20；全 1 用 OTP+0x40，OpenMask0x60。
- HX2800137：Base 0x219400/0x219480，OTP 0x640000/0x640400，LinkTopBit13，ZSB=(bit+2)*0x40；全 1 用 OTP+0x40，OpenMask0x600000。
- 算法来自两工程原厂 dcsm.c 的 DCSM_unlockZone1CSM/Zone2CSM，地址与掩码来自 hw_dcsm/hw_memmap。只读 LinkPointer、四个 ZSB 密码字，写四个 CSMKEY，重新读取 CR。
- 不调用 native flash probe/unlock/ROM、reset、erase、program、resume。现有模板 prefer_sba；真实认证的总线权限和现场保持仍待实测，不能以模拟结果替代。
- 认证后清 GDB 寄存器缓存，并在每项采集前 monitor reg <name> force，避免 OpenOCD 缓存零值。
- 认证开始到退出关闭全部后端输出/命令日志，以覆盖迟到回显。密码不在 OS argv；密码文件不复制、不哈希到证据。SRAM 原始数据仍可能含客户敏感数据。
- 失败一次即停止；不重试、不猜默认密码。只记录状态，不把 CR ALLZERO/ALLONE 判为永久损坏。

## 验证与现场

输出均在 ../artifacts/20261105_auth（忽略）。PS5.1 原有完整采集18项通过；双型号两模式模拟 capture→真实厂商 GDB analyze 四项通过，正常解析栈和五个变量。厂商 GDB12.1 的 maintenance flush register-cache 离线实测成功。

认证测试覆盖双型号、全1和非全1 Link Pointer、单区已开放、拒绝、缺失密码、超时；检查读写地址/顺序、40项强制寄存器回读、无重试和凭据回显不落盘。PS5.1/PS7 输入格式各11项通过，PrepareOnly 不启动后端、不连接硬件。最终认证结果见 ps51_final/result.json、ps7_final/result.json。

真实板无密码检查目录：tools/hx2000_attach_debug/captures/hx280025_agent_20261105_protection_check_001。两个区 Before=0x00000008、Protected、Attempted=false；Failed/2；ReadRamBytes=0；HaltBeforeExit=true；CleanupComplete=true。未进行实际认证、复位、擦写或恢复运行。

本地忽略文件 configs/user/hx280025_board.cfg 已引用 hx280025_password.psd1（模板占位符，尚无真实密码）。用户本地填写后继续真实认证→寄存器/SRAM→基础和 ELF 分析，核对 PC/SP/demo globals，确认是否解决全零问题。ExitHoldVerified 仍 false，不修改认证标志。

保留用户 launch 和 language.settings.xml 未提交修改。旧候选包未包含本轮修复，使用仓库当前脚本测试。
