# 双区认证与接管状态排查接续

2026-11-05。用户最后明确选择“先保存进度，稍后再做”。当前停止硬件操作，只保存代码与记录。

## 已确认

- 用户确认本地Zone1密码当前有效、KEY0..3顺序正确，并提供IDE密码界面及正常烧录证据。随后在本机比较025 launch的8个FlashPassword字段与独立本地文件：全部相等。没有输出密码值，没有修改launch、密码文件或IDE设置。
- 用户确认正常IDE调试可停在main并读取寄存器/变量。但launch自定义otherInitCommands含 monitor hxs320f280025c_edd probe 0、monitor reset init、monitor hxs320f280025c_edd unlock 0。两项Reset选项关闭不阻止自定义reset init执行。未将此流程用于Attach。
- 025 IDE cfg为trst_only、5000kHz、prefer_sba on，ID35c03，Flash驱动edd；用户cfg用1000kHz。没有自动调整TRST或执行复位作猜测性验证。
- 用户确认本演示没有外部运行指示，因此目前缺乏独立Flash启动/仅USB接入是否保持运行的外部证据，不否定其已有观察，但不能由正常IDE调试推断独立启动已通过。

## 认证突破与证据

auth_003（完整OTP前置字段但按Zone顺序分别处理）仍Zone1 CR40。开发诊断key_delivery_001把4个KEY置于一条monitor命令，四个KEY读回与配置均相等，但仍CR40，排除传输值/字序及单纯KEY间隔问题。

key_delivery_002对照native hxs320f280025c_edb_unlock，先读两个Zone配置区，再读两个Zone密码锁存区，最后写KEY。两区均CR60，成功传输45056字节；证明跨Zone前置顺序不可省略。未执行generic unlock、Flash probe、ROM API、reset/erase/program/resume。native目标ID35c03路径审查到相关认证仅OTP/KEY访问；未执行其外围可能有副作用的流程。

认证成功不等于状态有效：PC/SP仍0，RAM LS4..LS7及GS0全零。基础分析Partial；带真实演示ELF的分析因PC不在执行范围Failed，无虚构栈/变量。

## 正式脚本0.3.2-dev

- 使用持久Tcl控制连接，捕获返回码和输出，异步等待时持续排空后端输出、显示进度、执行无有效进展超时。
- Halt与DCSM前置读取/双区锁存/认证先完成，然后才启动GDB，避免GDB先读取受保护寄存器。
- 按型号的ZsbConfigOffsets、ZsbPasswordOffsets分组，两个Zone配置先读、两个Zone密码后读，再检查需要的密码是否齐全，才写KEY。无需KEY即可开放的Zone不要求密码。KEY按区一次连续四写，立即读CR，不失败重试。
- Security新增AfterLatch，Before保留初始化前原值，Attempted只表示KEY写入尝试。敏感初始化起抑制所有后端日志至退出，秘钥不放OS argv，不归档/哈希密码文件。
- 同一持久Tcl连接发送shutdown，防止服务只处理现有连接而将第二条连接排队，导致shutdown未执行而强杀。CleanupDiagnostics只存阶段/状态/退出码，不存命令或原始错误文本。清理失败有明确Error。
- PC和SP同时为0也触发ReadbackWarnings，不再要求所有GPR都为0才警告。认证后仍清GDB缓存/原生force回读。

## 实板最新结果

用户曾按要求重新上电独立运行并接回USB，auth_before_gdb_001（Tcl先认证）仍PC/SP0，45056字节，但因Tcl连接清理问题需要强杀。

native_before_gdb_001/002开发诊断：在GDB启动之前，原生reg pc/sp force已为0，mstatus1800；Flash起始地址读到非零指令；FLASH FRD_INTF_CTRL(7af014)=0，DATA_CACHE_EN关闭；DMSTATUS382；CPUSYS RESC(38300)=c0000000，XRSN_PIN_STATUS高、DCON置位，未见复位原因低位标志。不能凭此断言USB/连接从未复位，部分复位标志可由BootROM清除。

Flash前32字节中ELF定义的20字节匹配当前demo ELF（其余为段间空洞，不参与比较）。这只验证程序头部，不证明完整Flash一致。ELF SHA256=421df20665e4276cec5b57d2206d1c0e5e69e5969dd59c3f1c1eeb0e77a738d9。

最新正式auth_before_gdb_002：两个区Before8、AfterLatch40、After60；Zone1指针fffffff0、ZSB7a00c0，Zone2指针ffffffff、ZSB7a0440。45056/45056、MissingRegisterCount0、HaltBeforeExit=true、CleanupComplete=true；OpenOCD/GDB/version进程退出码均0；PC/SP0警告，Partial/1，ExitHoldVerified仍false。基础分析auth_before_gdb_002_analysis_basic保留警告，0栈帧。不能宣称全零问题已解决，不发布为现场合格版。

## 软件验证

输出均在_dev/hx2000_attach_debug/artifacts/20261105_auth（忽略）：

- persistent_ps51、persistent_ps7：各8认证用例通过（双型号、全1/非全1指针、已开放区、拒绝、缺密码、超时；地址顺序、凭据不落盘、认证失败不启动GDB）。
- persistent_full_ps51：19项原有采集/新PC-SP零值检查及配置回归通过。
- final_sdk_config_ps51：13项输入/独立SDK常量检查通过，密码偏移直接对照SDK，不镜像假实现。
- persistent_native_ps7：真实厂商OpenOCD noinit、无Probe/target，持久Tcl成功/错误响应和清理通过。此前PS5 native协议也通过。
- 真实分析拒绝不相容PC/缺内存输入并保留基础报告。没有用ELF内容填充现场RAM。

## 下次唯一优先测试

用户已选择稍后准备：正常IDE启动演示，确认有效变量，继续运行，再结束IDE调试，保持板卡独立供电与USB，不重新上电、不再启动IDE调试。用户明确准备好后，用正式capture新目录接管；若PC/SP/RAM有效，继续基础/ELF分析；若仍零，再围绕连接初始化/退出接管比较，不复位或设置PC制造成功。

真实密码、所有captures及临时结果不提交。保留两个型号用户launch修改及025 language.settings.xml。开发diagnose_key_delivery是0.3.1旧MI路径实验，不是0.3.2认证验收入口；不重复运行其旧流程。当前板卡最后由工具保持Halt，用户后续可能改变状态，恢复任务时以用户准备通知为准。
