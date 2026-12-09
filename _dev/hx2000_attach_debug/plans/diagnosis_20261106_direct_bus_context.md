# 独立 PowerShell / OpenOCD / GDB：取得非零上下文

## 当前范围

用户要求后续只通过独立PowerShell调用GDB/OpenOCD读取RAM与CSR，不调用/修改capture。本轮所有实板实验均使用_dev脚本，没有ELF、没有CPU系统复位、烧录、单步、resume或setPC，没有修改厂商二进制或IDE配置。TAP同步使用已核对标准CMSIS-DAP `12 08 FF`（TAP状态机时钟同步，非CPU系统复位），绕过厂商链扫描队列的额外停机帧。

## 运行中直接停机未成功：003

用户新上电、USB连接、LED正常闪烁；direct_no_chain_fresh_003分阶段确认：

- 延后examine且不做jtag arp_init的init后，LED仍闪。
- 直接TAP同步、IDCODE=35C03/DTMCS=1071及DMI状态读取后，LED仍闪。
- 初始DMCONTROL=0，DMSTATUS=0x000C0C82（running）。启用dmactive、标准DMCONTROL80000001 halt请求后，2秒内仍为running，没有任何停机确认。
- 脚本安全停止，没有读取CPU寄存器、没有认证或GDB连接；退出后用户确认LED仍闪。FinalHaltConfirmed=false是准确结果，不能当成功采集或停机场景。

## 系统总线先认证：004/005

新增raw_sba_helpers.tcl，使用标准RISC-V SBA32访问DCSM；不执行CPU指令。SBA写操作仅允许已知两个Zone的8个KEY地址，禁止其他目标内存写入。读取及认证返回值私密保存于内存，后端输出不写盘，不保存密码或其摘要。

direct_bus_unlock_004沿用003仍闪烁现场：先清除haltreq（只写dmactive=1，不发resume），用SBA执行既有认证顺序，原密码认证到CR60。用户在标准halt之前观察LED已停；但此时DMSTATUS仍000C0C82（CPU仍运行）。标准halt之后为000C0382，并首次读到有效DPC/SP/RA。此前曾有未生效halt请求，故不作干净因果对照。

用户再次新上电、确认LED闪烁，direct_bus_unlock_fresh_005无前置halt请求，直接SBA认证，用户仍在halt前观察到LED停止；DMSTATUS亦仍running。随后标准halt成功，DMI/OpenOCD/GDB均读到下表值。这样排除了“必须有上次连接遗留停机请求才出现LED停止”的必要条件，但还不能在认证窗口内部定位原因。

## 已ARMED时仅写KEY：006

用户再新上电、确认LED闪烁。direct_armed_key_only_006使用UseArmedKeysOnly：

- Zone1起始CR40、Zone2 CR60。
- 检查两区状态/凭据后，仅对未开放且ARMED的Zone1写原四个KEY，不读取OTP、不重读ZSB/密码锁存，不自动回退其他认证方法；结果Zone1 40→60、Zone2 60→60。
- 用户在标准halt前确认LED已停；DMSTATUS仍000C0C82，即不是已halt的正常LED暂停。
- 标准halt之后上下文与005相同，全部45056字节SRAM读取、无ELF GDB交叉寄存器读取成功，最终halt与清理成功。

“仅写KEY”仍包含之前的dmactive配置、SBA配置及CR读取，不能将LED停止单独归因到KEY写入。它只证明OTP重读/密码重新锁存不是该现象必需条件。

## 实际读数与指令检查

005/006/当前halt现场的007三者一致：

| 寄存器 | 数值 |
| --- | --- |
| PC / DPC | 0x006001D4 |
| SP / x2 | 0x00000F90 |
| RA / x1 | 0x006002F4 |
| mstatus | 0x80007800 |
| mtvec | 0x006001D4 |
| mepc | 0x006001D4 |
| mcause | 2 |
| mtval | 0 |
| DCSR | 0x400000C3 |

标准halt确认后，先在目标examine之前直接DMI读，再examine并由OpenOCD读，再认证后raw复读及GDB batch读，PC/SP/RA/mstatus一致。CSR抽象命令检查无错误。GDB未加载ELF，默认“未指定可执行文件”警告是预期的，不据此猜测符号或源码位置。

direct_armed_key_inspect_007只重连当前halt现场，额外无ELF只读检查PC附近机器码：0x6001D4开头半字0xA001，GDB解码为跳转到自身（j 0）；PC=mtvec=mepc且mcause=2，与异常入口自循环相符。后面的unimp是该自循环之后的填充/其他位置，不能误称为当前正在执行的非法指令，也不能将这些反汇编行当作源代码函数识别。

005/006/007每次SRAM45056字节、44块，文件hash已保存；005统计870个非零字节。OpenOCD和GDB均退出0，最终halt、清理成功。后端不保存含认证内容的原始日志，GDB只保存不含密码的读取日志。

脚本早期继承的Read-State标签“before authentication”在总线先认证流程中实际发生在原始认证及标准halt之后；已改为“after initial standard halt”。旧005/006/007报告按实际命令顺序与Security记录解释，不能把这个旧标签误作认证前上下文。

## 结论及尚未完成事项

已证明：不使用capture，仅独立PS/OpenOCD/GDB可以读到非零的真实CPU上下文、完整RAM和关键CSR；三条寄存器读取途径一致，旧的零PC/SP不代表这些读取途径永远无效。

尚未证明无扰动现场采集。原先正常闪烁的LED在认证窗口内停止，而目标仍running；随后读到异常入口循环。因此不能将当前上下文当作最初LED正常运行的上下文，也不能把mcause=2称为客户原始故障原因。应继续细分dmactive设置、SBA首次访问/CR读取、KEY写入等阶段，或者核对厂商支持的停机/认证顺序。不能根据本轮结果直接修改capture认证流程或发布为已通过板上验收。

当前目标保持halt、所有自有后端已退出。没有自动恢复LED，不再自动执行后续硬件试验，下一阶段需要重新建立正常闪烁现场。
