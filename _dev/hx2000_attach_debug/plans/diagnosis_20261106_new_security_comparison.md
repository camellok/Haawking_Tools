# 新加密方案：独立 PowerShell 与 capture 对照

## 用户现场与操作

用户确认已更改加密方案、程序能够脱机运行，密码不变，授权先独立PowerShell读取RAM/关键CSR，再用capture比较。本轮未使用ELF，未修改正式代码/IDE配置/工程；保留工作区其他会话及用户新增的LED工程、OTP构建资料。

起始未发现OpenOCD/GDB进程。运行独立standalone_read_only.ps1（不导入capture模块、不启动GDB）→ 检查结果 → 运行正式capture.ps1 → 离线逐字节/寄存器比较 → 无ELF基础analyze。两次硬件会话顺序执行，中间无resume，不复位、不烧录、不设置PC、不单步，最终保持halt。

## 解锁和有效块

两次均使用本地既有密码；Zone1/Zone2 CR由0x08到0x60。正式capture记录Zone1 LinkPointer=0xFFFFFFC0、ZSB=0x007A0100，与新ZSB7选址相符；Zone2 LinkPointer=0xFFFFFFFF、ZSB=0x007A0440。未在本轮读取全部OTP配置字，不能把选址相符扩大为全部新安全配置逐字核验。

## 对照结果

独立读取：new_security_read_only_001/read_only_result.json，SRAM45056字节，44个1024字节块，868个非零字节。非零字节分布：0x00000000块20字节、0x00000C00块90字节、0x00010000块758字节，其余块全零。非零数据本身不证明应用逻辑/整个地址空间均读取正确。

正式capture：new_security_capture_001，SRAM45056/45056字节、无内存缺口，HaltBeforeExit=true、CleanupComplete=true，OpenOCD/GDB正常退出。

compare_standalone_capture.ps1离线检查双方每个块长度与SHA256后，逐地址逐字节比较，不以ELF或零填充替代缺口：

- 45056字节全部相同，差异0字节，44/44块一致。
- PC/SP/RA与共同5项CSR全部一致（共8项）：PC=0、SP=0、RA=0、mstatus=0x1800、mtvec=0、mepc=0、mcause=0、mtval=0。
- 独立脚本CSR请求逐项ABSTRACTCS=0x08000002，busy/cmderr均0；认证后与SRAM读取后的值保持相同。
- DCSR独立读到0x400000C3；正式capture当前不保存DCSR，不纳入8项比较。正式capture额外mie/mip亦不冒充已作独立对照。

比较报告：artifacts/20261106_direct_gdb/new_security_comparison_001.json。

## 流程状态与结论边界

capture=Partial/1：PC/SP零值警告以及ExitHoldVerified=false保留，没有将成功传输标成板上全面验收。无ELF基础analyze在new_security_basic_analysis_001完成全部45056字节校验，Partial/1、0帧，保留源状态和寄存器异常提示；没有尝试符号/变量/栈帧恢复。

本轮没有发现capture与独立PowerShell之间的RAM/共同寄存器数据差异。用户确认脱机运行，故不能再简单将零PC/SP直接归因于应用未独立启动；本轮也没有证明PC/SP等零值确为完整原现场CPU状态。连接/初始化或读取条件仍需调查。两次相等不等于证明连接之前的CPU状态得以保留；不从mcause=0推断未发生过任何异常。

本轮所有自有后端已退出，最终目标halt；没有恢复LED运行。正式capture/IDE/固件未作本轮修改。
