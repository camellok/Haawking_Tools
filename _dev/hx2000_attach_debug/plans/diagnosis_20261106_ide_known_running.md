# IDE 已验证运行现场接管对照

用户已确认：在 IDE 中检查有效 PC/SP 和演示变量，继续运行后结束调试；保持供电与 USB，允许接管。单 agent 操作，不复位、不烧录、不修改架构寄存器、不恢复运行。

## 本轮结果

- ide_known_running_001：双区认证最终 CR=0x60，LS4 变量首次有有效演示数据。PC/SP 仍为0。WDCR=0x40，与演示关闭看门狗一致。SRAM 可读事实不再依赖密码区判断。
- ide_known_running_capture_001：正式采集读取45056/45056字节；全部内存块已通过后续 SHA256 校验。退出 Halt=true、Cleanup=true；OpenOCD/GDB exit=0。状态 Partial/1，仍有 PC/SP 零值警告、ExitHoldVerified=false，未认证模板未擅自放行。
- 正式采集中 x10=0x30000，因此不能说全部 GPR 都为零；PC、SP、RA 仍为0。
- 离线按本地 ELF 已知符号地址检查真实采集块（非ELF初始化数据）：counter=0x10000；sample_ptr=0x10328；samples={0x10000,0xA5A4A5A5,0x12345678,0x87654321}；status={1,1,0x10000,0x10000,0}。保存为 ide_known_running_raw_variables.json，明确 ELF 身份未确认，仅原始字解释。phase=1、marker=0，不能宣称已进入 demoStallLeaf 的稳定死循环。
- ide_known_running_raw_regs_001：直接对 DMI COMMAND 提交 Access Register 读取，aarsize32、transfer1、write0、postexec0，轮询busy并检查cmderr。读取DPC、x2、x1、mepc、mcause、mtval均0；DCSR=0x400000C3。命令无错误；未经过GDB或OpenOCD寄存器缓存。写入DMI COMMAND仅请求读取，没有写入CPU架构寄存器或执行progbuf。不能用这些结果证明CPU状态此前未变化。

## 分析端现状

- ide_known_running_analysis_001：正式带ELF分析已校验45056字节，但因PC=0不在ELF可执行段而Failed，尚未进入变量解析/栈恢复。未使用ElfMatchConfirmed。
- ide_known_running_basic_analysis_002：不带ELF的正式分析Partial/1成功保存，保留原始寄存器与全部有效内存。
- basic_analysis_001 首次在沙箱中被File.Replace权限拦截，沙箱外新目录重跑成功；与板卡或客户管理员权限无关。
- 发现后续设计改进点：故障PC无效时，现有ELF兼容性gate会连带阻止独立的变量分析。尚未修改该规则，未伪造PC/SP或调用栈。

## 结论与下一步

现有解锁/系统总线通道至少可以读取这次受保护LS4的演示数据；旧独立上电现场与本次IDE运行现场的数据不同。寄存器零值不能仅归因于GDB解析或缓存，根因仍未确定。当前不能区分IDE结束会话时状态变化与新OpenOCD初始化接管时状态变化。

已请求用户再次启动IDE并暂停，确认PC/SP有效，保持IDE调试会话打开。准备完成后先检查已有服务/端口，只读比较同一会话，绝不另开OpenOCD或第二个GDB。不自动关闭用户IDE会话。所有自有硬件后端现已退出，目标保持Halt；收到准备完成回复前不再连接。
