# 现场认证验证及 OTP shadow 修正

## 用户授权与实际动作

用户“已填写”后使用 configs/user/hx280025_board.cfg、本地密码文件采集。未输出/归档密码，未读取 IDE 凭据，未 reset/erase/program/resume。

1. captures/hx280025_agent_20261105_auth_001：Zone1 Before8、After0、认证未确认。停止，Zone2未尝试，ReadRamBytes0，CleanupComplete和HaltBeforeExit均true。
2. 只读诊断 auth_readonly_001：PC/SP和应用RAM仍零；两个 LINKPOINTER=e0000000。读取范围不含密码字或KEY。
3. 对照本机 OpenOCD 2.5.32 静态代码：target_unlock 对 ID35c03调用 hxs320f280025c_edb_unlock（0x10048ca90）。其前置读取OTP三个物理指针、控制字段，再读影子指针、整个ZSB。只复用必要读/KEY写语义，不调用原生通用unlock/probe（外层另有副作用）。
4. 只读 otp_link_check_001：读取 7a0000/8/10、7a0400/408/410 后，影子指针变为 Zone1=fffffff0、Zone2=ffffffff。物理OTP返回零不代表影子加载无效。证明原脚本使用未加载影子指针会选错ZSB。
5. 修正指针加载后单次新采集 auth_002：Zone1 LinkPointer=fffffff0、ZsbAddress=7a00c0、Before8、After40，ARMED置位、UNSECURE未置位，未确认密码匹配。停止、未尝试Zone2、0字节应用SRAM、Halt/清理true。不能据此断言用户密码错误。
6. 基础分析 auth_002_analysis_basic 为Partial/0字节/0帧；带演示ELF auth_002_analysis_symbols Failed，原因没有已验证内存或完整寄存器用于core。没有伪造栈/变量。

用户已被问询本地Zone1密码是否当前有效且KEY0..3顺序正确，不让其发送密码本身；等待确认/本地修正。不盲目再次尝试。

## 代码修正

- 0.3.1-dev：认证阶段先按型号读取两个区各三个物理OTP LinkPointer，再读原生流程中的OTP控制字段，后取影子LinkPointer与ZSB。该修正的其他前置字段是在auth_002后补齐，尚未板测。
- HX280025：OTP指针偏移0/8/10，ZSB读取0..1c；密码实际位于10..1c。
- HX2800137：OTP指针偏移0/4/8，ZSB读取0..2c；dcsm.h明确密码位于0..c。初版沿用了025的10..1c是错误，已修正。
- 所有敏感读取仍位于后端日志抑制窗口。清单新增LinkPointer/ZsbAddress，仅存地址选择信息，不存密码字。
- 新fixture要求先读取所有物理指针才能返回有效影子指针。测试核对前置读/选区/KEY读写顺序；加入直接对照原厂头文件的独立常量检查，避免仅用镜像假实现掩盖偏移错误。

验证输出：_dev/hx2000_attach_debug/artifacts/20261105_auth/vendor_setup_ps51 与 vendor_setup_ps7，各8认证用例通过；sdk_offsets_ps51/ps7，各13输入与SDK常量用例通过。OTP仅加载修正的前一轮otp_fix_ps51/ps7也各8通过。实际认证仍未通过，不将模拟通过等同现场通过。

保留用户未提交的两个型号launch，以及025 language.settings.xml。configs/user密码和cfg、captures全忽略。下一步先取得密码有效性/字序确认，再按用户指令用新目录测试最新完整前置流程，成功后才继续寄存器/SRAM和ELF分析。
