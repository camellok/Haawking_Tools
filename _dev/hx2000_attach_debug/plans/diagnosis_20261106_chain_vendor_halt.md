# 链扫描阶段及厂商自动停机路径

## 分阶段实测

phased_attach_001：新上电、USB连接且LED正常闪烁。用户依次确认：

1. 仅适配器初始化（空jtag_init钩子）后，LED仍正常闪烁。
2. jtag arp_init及延后examine的init完成后，LED停止；was_examined=0。
3. 执行目标examine之后LED仍停。

examine前raw读取DTMCS1071、DMCONTROL80000001、DMSTATUS000C0382，DPC/SP/RA=0，DCSR400000C3、mstatus1800、其他关键CSR0。后续显式halt/双区认证60/45056字节SRAM读取完成，最终halt、清理成功。

用户再次新上电、确认LED闪烁，执行phased_attach_split_chain_002：只做适配器初始化及jtag arp_init，在任何OpenOCD init/examine/显式halt/认证之前暂停，用户确认LED已经停止。因此可观察停止点已经确定落在jtag arp_init阶段，而不是后续init或examine所必需。随后完成读取和清理，PC/SP仍0。该轮后续LED未逐阶段再询问，不伪造额外观察。

## 厂商二进制证据（仅离线检查）

IDE2.3.17 OpenOCD2.5.32中：

- cmsis_dap_execute_queue的JTAG_TLR_RESET处理先发送标准SWJ TMS序列，再检查haawking_halt_mode（0x100753CA8）与link_time（0x100753CA0）。
- 在该模式启用、首次连接且cfg_idcode不属于两个排除型号时，构造并发送7字节`01 03 00 00 00 00 00`，之后置link_time=1。HX280025的cfg_idcode35C03不在该排除集合中。
- cmd_target_halt（0x10041B230）构造同一01/03报文类型，其地址参数按大端写入2..5字节，末尾为另一个参数。上述TLR路径中的报文等价于该构造的零参数形式；不能只凭函数名断言其固件内部是否重置PC。
- cmsis_dap_usb_open会根据所识别的设备版本/类型置haawking_halt_mode=1；cmsis_dap_hid_open将其置0。这不是已确认可直接由cfg设置的公开开关。
- 公开cmsis_dap_backend支持auto/usb_bulk/hid。尝试仅适配器初始化的HID连接（不扫描链、不操作CPU）返回HAAWKING-LINK CMD_INFO failed，不能采用该后端作为当前可用绕过方案，没有自动回退或继续硬件操作。

链扫描阶段停止的LED证据与该额外停机报文吻合。PC零值是否由该报文造成，尚需新上电的受控绕过对照，不能宣称已证明。

## 独立直接读取路径验证

用户最新明确要求只通过PowerShell调用OpenOCD/GDB，不调用或修改capture。新增direct_dmi_attach_read_only.ps1，仅_dev：

- 空jtag_init钩子与-defer-examine，跳过jtag arp_init。
- 用公开cmsis-dap cmd直接发送标准DAP_SWJ_Sequence `12 08 FF`，仅同步TAP状态机，绕开JTAG_TLR_RESET队列附带的厂商停机帧。该3字节序列已对照本机cmsis_dap_cmd_dap_swj_sequence实现，既不是系统复位命令，也不是任意猜测的厂商管理报文。TAP状态机同步与CPU系统复位应区别记录。
- 校验IR1 IDCODE=00035C03、DTMCS地址宽度7。无效时停止，不自动复位/回退全扫描。
- 必要时仅启用dmactive，随后只发标准Hart0 DMI halt请求80000001（无reset/resumereq位），确认any/allhalted与authenticated才读DPC/SP/CSR。
- 原密码认证、SRAM读取后，再由独立无ELF GDB batch读取PC/SP/RA/mstatus，disconnect退出（公开模板gdb-detach为空），最后确认halt并清理。

direct_no_chain_current_001未同步TAP即校验IDCODE，返回0并安全停止；未执行后续halt/认证/GDB，不作为有效寄存器读数。补充标准TAP同步后，direct_no_chain_current_002完整执行成功：IDCODE/DTMCS校验通过，45056字节RAM与CSR读取，GDB exit0、OpenOCD exit0、halt/清理成功。当前现场本来已停机、从未resume，PC/SP仍0不能评价新路径是否保留运行现场。

已请求用户准备一次新上电、LED正常闪烁现场。新路径将观察：无链扫描init后、仅TAP同步/只读状态后、标准DMI halt后，再读RAM/CSR及GDB交叉值。回复前不再次连接硬件。未修改原厂二进制、正式capture、IDE配置或固件；无单步、恢复运行、CPU系统复位、烧录或setPC。
