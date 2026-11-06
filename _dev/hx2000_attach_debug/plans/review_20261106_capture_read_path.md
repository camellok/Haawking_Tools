# capture 读取路径审查与独立验证对照

2026-11-06。由 capture_optimization 子 agent 完成。初步审查阶段仅离线读源码、已有日志和独立验证结果，没有修改正式读取路径。随后根据原生二进制的明确证据实施了最小 HX2800137 初始化修正，见 `fix_20261106_hx137_native_sequence.md`。整个子任务没有读取真实密码、连接板卡、修改 IDE 文件或采集数据。

## 独立证据

验证 agent 的 `_dev/hx2000_attach_debug/artifacts/20261106_direct_gdb/owned_backend_001/direct_gdb_result.json` 显示：

- 未调用 Invoke-HxCapture，直接编排 PowerShell/OpenOCD/GDB。
- 两区 CR=0x60；初始化后首次显式 Halt 之前，targets 已报告 halted。
- GDB 连接前原生 PC/SP=0，演示数据地址 0x10320 附近 SRAM 为零。
- GDB 无 ELF/有 ELF、info registers、表达式、MI 寄存器读取、原生 force 后刷新 GDB 缓存均返回相同零值。
- 演示变量符号地址正确，按符号读取也为零。后端正常清理。

因此当前不能把异常归因于 capture 的 MI 解析、ELF 未加载、符号地址错误或已证实的 GDB 缓存失配。没有依据时不添加强制寄存器刷新重试，也不以更改读取值制造成功。

## capture 源码核查

Read-HxMemory 只有在 MI 响应地址连续、长度完整、hex 字节数一致时才写入二进制，逐字节转换原始 hex，没有为失败块补零的路径；失败块记录 Missing。Read-HxRegister 保留 MI 返回值，未把不可解析值转为零。

存在理论缓存风险：GDB 仅在循环前 flush 一次，之后 monitor reg force 不必然同步 GDB 已缓存的其他寄存器。但独立验证已比较 force 后 flush，当前仍零，所以不据此更改正式逻辑。

普通 arp_examine 也不能当作刷新方案：本机二进制 riscv_examine（0x100525a80）在 target+0x25 examined 标志已置位时直接返回成功，不重新探测。未实际执行它或清除此标志。

## 旧 verbose 日志的 examine 阶段

逐一统计 `captures/hx280025_agent_20261105_read_diagnostic_001/002/003/logs/OpenOcd.log` 中第56行 examine-start 至第239行 examine-end；三份结果一致：

- 抽象访问命令只有 `0x00321008` 和 `0x00220301`。
- `0x00321008` 为 size=64、transfer=1、write=0、regno=0x1008，即读 x8；失败 cmderr=2 后转为32位。不是写 x8。
- `0x00220301` 为32位读 CSR misa，结果0x40001124，XLEN确定为32。
- Access Register write 位（bit16）置位命令为0条。
- DMI data0 地址0x04写入为0条；progbuf地址0x20..0x27写入为0条。
- DMCONTROL 的 ndmreset(bit1) 或 hartreset(bit29) 置位写入为0条。
- examine 内没有 DPC 访问；首次 DPC 读取在 examine 结束后的第390行，命令0x002207b1，结果0。

据此，“examine 使用 progbuf 读到受保护 DPC=0，再恢复写0破坏现场”的假说在这些日志中未得到支持。DPC是CSR0x7b1，相应32位抽象写命令应为0x002307b1；0x002317b1的寄存器号是0x17b1，不能用它作为唯一检索条件。

日志确有初始化期间提前 haltreq、hart 枚举和 ackhavereset，root 正在核查。没有 DMCONTROL reset 位写入不能证明适配器/底层硬件在整个连接过程中完全无复位副作用；此记录仅限已见命令与阶段范围。

## 本子任务结论

初步审查没有更改 MI/GDB 读取路径或新增与根因无关的功能。后续原生代码核对发现 HX2800137 的逐区 ZSB 配置偏移和密码读取前的 OTP 指针重读与 profile 不一致；已在授权范围内修正并完成 PS5.1/7 离线回归，细节见独立修正记录。该修改不表示实板解锁或全零回读问题已解决。
