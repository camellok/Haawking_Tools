# HX280025 LS4 保护补充排查

## 本轮范围

用户确认 LS4 也设置了保护。继续单 agent 排查；不复位、不烧录、不修改 PC、不恢复运行，不调用 IDE 完整 probe/reset/unlock。密码已逐字确认，不再要求用户重查，也不将密码或密码摘要写入报告。

## 证据与边界

- private_dcsm_025_003：双区 CR 最终均 0x60；Zone1 选中 ZSB 0x7A00C0。密码行与本地 cfg 一致；main/DEMO_run 的目标 Flash 字节与本地 ELF 一致。
- LS4 RAMSTAT 字段为 1（Zone1），其 EXEONLYRAM bit4=1（SDK 定义为未设 execute-only）。这不是调试读取已开放的独立证明。
- read_channels_004：只选 sysbus 时，M0 0x10/0x14 和 GS0 0x18000 起有非零数据；Flash 0x600244 起有代码。LS4 0x10320 的 48 字节及 0x12000 的16字节均为零。不能把它描述成所有地址读取全零。
- PC/SP=0；DCSR=0x400000C3。DMSTATUS=0x30382，ABSTRACTCS=0x08000002，SBCS=0x20150407。
- WDCR 0x38E50=0，WDCNTR 0x38E48=1。Device_init 中会关闭看门狗；该差异只能作为启动状态核查线索，尚不能证明独立启动失败或复位来源。
- reg mcause/mepc/mtval 返回“register not found”；这些不是有效 CSR 数值，不按零记录。
- 强制 abstract（禁用 sysbus/progbuf 后备）时所有测试区域都返回读取失败。不能将其视作 LS4 特有故障，也未执行 progbuf 通道。
- 所有本轮拥有的后端已退出，最新 OpenOCD exit=0、清理成功，退出前确认 Halt。读取通道选择只改本次 OpenOCD 主机状态。

## 最小软件修正

厂商 Jim/Tcl 的 capture/catch 可把负错误码 -4 原样返回。process_support.ps1 之前仅匹配非负整数，将其误判为 Malformed control response；现接受负整数，仍仅字符串 0 为 Success。不会把失败当成成功，也不会解决 LS4 零值本身。

test_native_listener.ps1 增加无目标、noinit 的 -4 回归：修改前复现失败，修改后 PS5.1/7 均通过，原消息保留。read_channels_004 完整保存了 27 项命令结果，其中 abstract 的 8 项内存读取失败属于预期诊断结果；脚本 Failed=false 仅表示诊断执行和保存完成，绝不代表采集验收成功。

补充：PS5.1/7 各三项假后端采集回归（vendor_csr_names、zero_readback、zero_pc_sp）均通过，全零及 PC/SP 为零仍返回 Partial/1。首次沙箱运行被 File.Replace 权限限制打断；相同测试在沙箱外重跑通过，没有修改客户权限要求。

## 下一步

需要建立 IDE 已知运行状态的接管对照：用户在 IDE 确认有效 PC/SP 与演示变量，继续运行并结束会话，保持供电和 USB，不重新上电，然后由工具接管。已通过问题卡请求该状态；在得到准备完成回复前，不再次访问硬件。

独立启动时非安全 Flash 与受保护 LS4 的访问关系仍是假设；Flash 保护扇区几何尚未核定，不据此宣称根因。正式 capture/analyze 有效现场回读仍未验收通过。
