# LED 分阶段观察与复读

## 用户确认的现场

用户已重新上电（非保持上轮halt现场），且明确确认USB已连接、LED正常闪烁，未启动IDE。本轮从该状态开始，分阶段暂停独立脚本并请求用户观察；只有收到观察回复后才继续。

独立脚本增加ObserveLed开关，仅修改_dev诊断。两个检查点分别在OpenOCD init返回/建立Tcl连接后、显式halt及认证前CSR读取后。等待阶段不发送目标命令，每10秒主机提示，300秒上限。正式capture未修改。

## 观察顺序

| 阶段 | 已执行动作 | 用户观察 |
| --- | --- | --- |
| 连接前基线 | 板子新上电、USB已连接，未启动本轮OpenOCD | LED正常闪烁 |
| 初始化后检查点 | OpenOCD init/examine已完成；独立脚本尚未显式halt、认证或读取 | LED已经停止闪烁 |
| 显式halt后检查点 | halt、认证前PC/SP/CSR读取；尚未认证 | LED仍停止闪烁 |
| 独立读取及退出后 | 双区认证、全部SRAM/CSR读取、最终halt与shutdown | LED仍停止闪烁 |

观察原始记录在led_observed_read_only_001/led_observations.json。init/examine本身会访问调试模块；“尚未读取”仅指独立脚本未发出后续显式读取，不表示OpenOCD init内部没有硬件访问。

## 独立读取和capture复读

- led_observed_read_only_001：两区CR8到60；45056字节SRAM读取完成，868字节非零。PC/SP/RA均0；mstatus1800，mtvec/mepc/mcause/mtval均0，DCSR400000C3。认证前、认证后、RAM读取后数值一致，CSR各项ABSTRACTCS检查无busy/cmderr错误。
- 用户完成独立退出后LED观察后，再按重测流程运行led_observed_capture_001；仍无step/resume/reset/program/setPC。
- led_observed_comparison_001.json校验双方块hash后逐字节比较：45056字节差异0，44/44块一致；共同8项寄存器（PC/SP/RA+5项CSR）全部一致。
- capture为Partial/1，原因仍是PC/SP零值警告和未认证模板ExitHoldVerified=false；没有内存缺口。两次最终halt、清理成功，所有自有后端退出。
- capture复读后的LED未另请求用户观察，不把前一项LED观察误标为capture退出后的观察。

## 本轮新增证据与限制

新上电、USB连接后的LED闪烁由用户直接确认；不能再将本轮零PC/SP简单解释成“程序原本未独立运行”。可观察到的LED停止已经发生在OpenOCD连接初始化阶段，早于独立脚本显式halt、认证和SRAM读取；因此后续认证/读取不是该停止现象首次出现的阶段。

但正常halt本来就会停止CPU驱动的LED，init/examine也可能自动halt。LED停止本身既不证明CPU复位，也不证明PC/SP被写零。有效运行PC/SP在init之前尚未取得，所以仍不能宣称init清空了寄存器或现场已被破坏。后续应进一步拆分探针连接、TAP初始化、目标examine/自动halt，查明停止步骤及零值读数的关系。

本轮未使用ELF、未修改正式capture、IDE或固件；无单步/恢复运行/复位/烧录/setPC。最终目标保持halt，不自动恢复LED。
