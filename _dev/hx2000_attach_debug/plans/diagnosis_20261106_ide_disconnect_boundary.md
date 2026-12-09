# IDE 退出与首次重连边界

## 用户后续更正（优先于下文历史描述）

用户明确确认：IDE 中确认 PC/SP 有效后，又重新上电，再交给工具读取。因此 pre_examine_fresh_007 不是保留 IDE 暂停现场的退出/重连对照，而是重新上电后的独立启动现场。下文“保持供电”“干净首次重连”属于当时按问题卡回复作出的错误实验条件记录，现撤回该条件及由此缩小到 IDE 退出/探针重连阶段的结论。

007 实际读数仍有效：该次上电后，在目标 examine 之前及之后 DPC/SP/RA 均为零、DCSR非零。但不能用它证明 IDE 结束会话或探针重连使原有效寄存器变零；同样不能单凭它证明独立启动失败。有效的 IDE 活跃会话 PC/SP 对照仍保留；是否独立启动、上电后首次连接的行为与保护条件均需继续核查。后续明确区分“重新上电独立启动”与“保持供电的IDE现场接管”，不得混用。

## 有效的 IDE 内对照

用户在 IDE 暂停并确认 PC/SP 有效，保持调试会话打开。未启动任何新后端，通过已核实 PID34680 的127.0.0.1:6666 Tcl端口读取（现有GDB PID15172，没有连接第二个GDB）。只关闭本次读取客户端，未关闭IDE服务。

ide_active_paused_002/003：PC=0x00601C84、SP=0x00000F50、RA=0x00601C1C、DCSR=0x400080C3；counter=0xA2DF、sample_ptr=0x10328；两区CR均0x60、RAMSTAT=0xFD00、WDCR=0x40。栈中有0x601C1C、0x600254、0x600242等代码地址，但未将它们直接当成确定帧。003探针原始256字节读取越过M0上界0x1000，越界尾部不用于解释；脚本现限制为44字、终止于0x1000。

001的0x39410/0x39460实际是BOOTPIN配置，非CR；002起已按SDK修正为0x39430/0x39480，001的这些字段不作CR证据。

窗口工具返回的进程标识已确认IDE路径为D:\Haawking-IDE-2.3.17\Haawking-IDE.exe，与独立测试版本一致；不是由进程命令行推断。尝试只读查看IDE控制台失败：可访问性仅有标题，截图分别报FrameArrived timed out与window capture timed out，按技能要求停止UI重试，没有操作调试按钮或修改IDE配置。

## 初始化之前的读法

开发探针只用公开HX280025 JTAG模板，克隆后增加-defer-examine，禁止GDB/Tcl/Telnet监听；覆盖jtag_init钩子为jtag arp_init，禁止默认扫描失败复位后备。init仅建立主机/探针服务，确认was_examined为false，再手工读DTMCS和DMI。poll off只关闭本次主机自动轮询，防止手工扫描与轮询混用。每次DMI扫描重新选择IR=0x11。

允许的DMI写仅为：必要时dmactive=1（无halt/resume/reset位）以及Access Register读请求（write=0、postexec=0）。未加载密码、未读取OTP、未写CPU架构寄存器、未恢复运行。每个自有进程有20秒超时，退出后不保留服务。

## 无效/不完整尝试必须排除

- pre_examine_001：厂商不支持adapter init，未进行目标读取。
- pre_examine_002：jtag init后命令模式不允许irscan，未进行寄存器读取。
- pre_examine_003/004：临时脚本drscan参数缺少0x前缀；本机二进制确认str_to_buf radix=0会自动判断进制。这些DMI地址编码无效，不能用其DMCONTROL/DMSTATUS零值证明调试模块关闭。此前关于模块关闭的猜测已撤回。004的所谓dmactive写实际亦为无效地址编码，未据此执行CPU寄存器读取。
- pre_examine_005：修正前缀后before_examine有效（DCSR非零、状态为halted），但after_examine手工扫描与主机轮询混用，后半段无效。
- pre_examine_006：禁用主机轮询、每次重新选IR后，完整前后对比执行成功。此前现场已多次连接，因此不能用006单独排除前次连接影响。

## 干净的首次重连结果

用户再次在IDE启动演示、暂停确认PC/SP有效，直接结束会话（未点击继续），保持供电和USB。pre_examine_fresh_007是该新现场第一次独立连接，仅运行一次已验证脚本。

| 状态 | examine前 | examine后 |
| --- | --- | --- |
| DMCONTROL | 0x80000001 | 0x00000001 |
| DMSTATUS | 0x000C0382 | 0x00000382 |
| DPC | 0 | 0 |
| SP | 0 | 0 |
| RA | 0 | 0 |
| DCSR | 0x400000C3 | 0x400000C3 |

DTMCS=0x1071，abits=7。初始dmactive已为1，本次没有执行dmactive开启写。Access Register请求无busy/cmderr错误；脚本exit=0。最后DMSTATUS显示全部hart halted，自有OpenOCD已退出；没有启动GDB。

## 判断边界

同样的寄存器读取在IDE活跃会话内有效；在用户结束会话并首次重连后，目标examine之前已经返回零。因此，这次现象不需要经过capture CLI、GDB连接、DCSM认证或完整目标examine才会出现。

仍不能区分IDE/GDB结束时的目标操作、探针断开/重新连接、USB固件连接动作或TAP扫描初始化的影响。不能宣称已证明IDE退出复位了CPU，也不能宣称capture完全无扰动已通过验收。下一步应取得退出/连接边界的原生操作证据，不再重复密码核对或把零读解释成MI缓存问题。正式工具本轮无新增行为改动，实验脚本仅放_dev。
