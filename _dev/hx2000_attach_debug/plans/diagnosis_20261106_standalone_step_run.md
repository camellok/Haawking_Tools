# 独立 PowerShell 单步与运行实验

## 本轮授权和边界

用户要求暂不修改/依赖 capture，以实际 PowerShell 尝试单步、全速运行、读取，检查连接与解锁。本轮新增 standalone_step_run.ps1，仅在_dev；不导入capture或任何工具模块，不启动GDB。PowerShell直接启动IDE2.3.17 OpenOCD、通过Tcl socket发命令，独立实现025认证顺序。仅从现有忽略cfg解析已配置KEY数据，既不执行用户cfg，也不保存凭据/密码读取内容/后端原始日志。

用户新授权单步、resume与随后halt。原有不复位、不烧录、不设置PC限制继续遵守。单步与运行已经改变原现场，后续不能再将这块板当前状态视作未执行过的原始故障快照。

## 实测

standalone_step_run_001：四组读取（认证前、后、单步后、约200ms运行后），双区CR从8到60，step/resume命令返回成功。PC/SP/RA及演示变量一直为0。DCSR从0x400000C3变为0x40008107（单步后），运行后halt为0x400080C3；最后halt确认、进程清理成功，OpenOCD exit0。

standalone_step_run_002补查运行中状态和异常CSR：

| 项目 | 解锁后 | 单步后 | 运行约200ms后停机 |
| --- | --- | --- | --- |
| PC/SP/RA | 0 | 0 | 0 |
| mstatus | 0x1800 | 0x1800 | 0x1800 |
| mtvec | 0 | 0 | 0 |
| mepc | 0 | 0 | 0 |
| mcause | 0 | 2 | 2 |
| mtval | 0 | 0 | 0 |

运行期间targets明确显示running，DMSTATUS=0x30C82（running位），随后halt确认成功。CR双区仍8到60。演示counter/samples为0，WDCR=0x40。

CSR经DMI COMMAND提交Access Register读请求（write=0/postexec=0），runtest20后读取ABSTRACTCS和DATA0。复合Tcl命令的返回内容只保留最后DATA0，报告未保存中间ABSTRACTCS值，不能凭本报告声称逐项检查cmderr；但mcause在单步前后从0变2，与DCSR变化和running/halted查询构成相互支持的实际状态证据。

## 结论

- 连接并非完全失效；目标对单步、运行、停机有可观察响应，不能仅以命令Success=true判定，002已有running状态证据。
- 双区密码认证结果符合SDK UNSECURE/ARMED位条件，未出现密码拒绝。但这不等于所有安全访问条件或独立启动均已验收。
- 本次从PC=0请求单步后，mcause=2，mepc/mtvec/PC均0，与零地址非法指令及零地址异常入口反复执行相符；不是正常演示代码的单步运行。
- 非法指令是本轮人为单步之后才观测到的状态，绝不能归因成原故障原因。
- 后续重点是接管起点/独立启动/连接过程；如需设置PC到Flash入口验证执行，必须另获范围授权，因为会改变程序流，且该实验不能作为无侵入attach成功证据。

两轮自有后端均退出，最终halt确认，未修改正式capture、IDE配置、固件或PC。根因仍未完全确定。
