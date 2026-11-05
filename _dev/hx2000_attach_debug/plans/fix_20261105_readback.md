# 2026-11-05 实际读回核对与 CSR 修复

用户授权在重新上电的 HX280025 板上执行 capture/analyze。实际采集 agent_20261105_001 保存 45056 字节、仅 20 字节非零，PC/SP/GP/GPR 为零，mstatus=0x1800。GDB 原始响应已是零；原生 reg force、mdw/mdb 交叉读取相同，不是分析器补零。ELF 与用户 Debug 构建 SHA256 一致，但符号分析正确停止在 PC=0 不属于 ELF 可执行段，不制造调用栈或变量初始值。

用户确认程序能独立启动。按用户工程 SDK 的 DCSMBANK0_Z1/Z2_BASE + CSM_CR，只读 0x39430/0x39480，均得 0x00000008；SDK ALLZERO=8，安全状态函数判 LOCKED。用户随后确认芯片确有密码，要求增加可配置解锁密码。当前没有执行任何解锁、probe、复位、烧录或 resume；只读调试确认保护状态后结束服务。

已独立修复：CSR 名称支持 hx_ 别名，并记录实际 GDB 名称/编号；PC 与全部 GPR 为零时产生 ReadbackWarnings，保留原始数值但禁止 Complete；离线分析传播该提示。0.2.2-dev 实际第二次采集的 7 个 CSR 全为 Read、MissingRegisterCount=0，质量告警明确。原生诊断及第二次采集均正常清理。第一次 verbose 诊断因同步 TCP 读未排空日志超时，开发诊断脚本已改为异步排空，后两次成功；不隐瞒这次诊断失败。

PS5.1/7 针对性假后端回归各 2 项通过：vendor_csr_names、zero_readback；原始字节不丢失，零值可疑时不误报完整。结果在忽略的 artifacts/20261105_readback_fix。实际客户/板上数据与日志只留 tools/hx2000_attach_debug/captures/hx280025_agent_20261105_*，不提交 Git。

受保护状态下，当前实际现场仍未成功恢复应用状态。下一工作为用户新增的可配置密码解锁；需先确认局部设计并核查厂商接口是否含复位、SRAM 覆盖/目标执行等副作用。不能直接复用 IDE 的 probe/reset/unlock 全序列，不能读取或猜测真实密码。此文件仅记录已完成的诊断与修复，不代表解锁功能已实现。
