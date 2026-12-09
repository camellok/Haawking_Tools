# 重新上电、无单步、直接全速运行对照

## 现场与范围

用户明确准备了新上电HX280025独立供电现场、USB已接、未启动IDE调试或其他脚本。确认无OpenOCD/GDB进程后，fresh_power_run_only_001仅连接一次。使用独立standalone_run_only.ps1，不导入capture或工具模块、不启动GDB、不修改正式代码/IDE配置。

脚本没有单步命令（源检查及StepIssued=false），不复位、不烧录、不设置PC。顺序：OpenOCD初始化与halt → 认证前读取 → 双区认证 → 认证后读取 → resume原PC → 验证running → 等待约200ms → halt与读取 → 退出自有后端。

“首次读取”指本轮首次连接、OpenOCD init/examine及halt之后的读取，不是接入探针之前或目标初始化之前的原始状态证明。

## 实测

| 项目 | 首次停机/认证前 | 认证后、运行前 | 直接运行后再halt |
| --- | --- | --- | --- |
| PC | 0 | 0 | 0 |
| SP | 0 | 0 | 0 |
| RA | 0 | 0 | 0 |
| mstatus (0x300) | 0x1800 | 0x1800 | 0x1800 |
| mtvec (0x305) | 0 | 0 | 0 |
| mepc (0x341) | 0 | 0 | 0 |
| mcause (0x342) | 0 | 0 | 2 |
| mtval (0x343) | 0 | 0 | 0 |
| DCSR | 0x400000C3 | 0x400000C3 | 0x400080C3 |
| 两区CR | 各0x08 | 各0x60 | 各0x60 |
| WDCR | 0x40 | 0x40 | 0x40 |
| LS4演示counter/samples | 全零 | 全零 | 全零 |

每项CSR读请求均独立检查ABSTRACTCS：0x08000002，busy/cmderr均0，随后读取DATA0；结果与编号一起保存。密码及密码区返回内容不写入日志或报告，不保存后端原始输出。

运行中targets=running，DMSTATUS=0x30C82；退出前确认halt，CleanupComplete=true、OpenOCD exit0。StepIssued=false，ResumeIssued=true，ResetProgramEraseSetPcIssued=false。

## 结论边界

本次没有单步，直接运行后同样观测到mcause=2（标准非法指令码）；该现象并非单步所独有。mepc=0、mtvec=0、最终PC=0，与当前从零地址执行、异常入口亦为零的情况一致。

首次停机读到的mcause为0，不能证明连接前已经发生非法指令trap；后续人为resume已经改变现场，不能将运行后的mcause=2反标为原始现场异常。0号异常码自身也不能证明从未发生过其他异常。

本轮证实连接/运行/停机有状态响应，双区认证符合0x60；仍未解释首次接管PC/SP为什么为零，也未排除独立启动、初始化/连接改变现场或其他访问条件。不能据此宣称无侵入capture或完整解锁已板上验收。所有新增代码与记录仅放_dev，当前目标保持halt。
