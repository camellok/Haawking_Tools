# 随工具提供的独立演示

- `hx2800137_attach_demo/`、`hx280025_attach_demo/`：分别保留型号对应的原厂启动、驱动、device 初始化、链接脚本和构建选项。
- `common/app/`：两型号唯一的一份应用 `demo_app.c/.h`，包含正常运行、软件停滞和非法指令 Trap 模式。

两工程的 `.project` 均通过 `PARENT-1-PROJECT_LOC/common/app` 链接为 demo_app 文件夹。保留整个 demos 目录，不要单独拷贝一个型号工程或再复制一份应用。旧 fault_test/trap_capture 已移出正式演示，历史副本仍在仓库 _dev。

## 构建与准备

在 Haawking IDE 中以 Existing Projects 导入两个型号目录，确认能看到 demo_app 链接文件夹，再使用原厂 Debug 配置构建。不要在尚未生成 Makefile 的源码根目录直接执行 make clean。输出在各自 Debug 目录。演示工程的调试配置已按 IDE 2.3.17 对应型号模板恢复。

common/app/demo_app.h 的 DEMO_MODE 选择演示模式：DEMO_MODE_RUNNING（0）使 LED 持续闪烁，DEMO_MODE_STALL（1）演示软件死循环，DEMO_MODE_TRAP（2）演示非法指令异常。修改头文件，或给演示工程添加编译定义 DEMO_MODE=0/1/2，然后 Clean/Build。两型号使用同一选择。模式只在构建前确定，采集工具不写任何变量。每种构建保留对应 ELF，不能混用。

本机 IDE 2.3.17 的 CDT 构建系统已在隔离副本中完成两型号、三个模式的实际编译/链接。TRAP 产物另核对了非法指令编码、调用函数符号、原厂异常入口和 HEX 无 OTP 数据。未修改原 `.cproject` 或 IDE 安装配置；只调整 `.project` 共享资源引用和 main 调用。工程仍是原厂 Flash 工程，构建通过不代表板上运行通过。

只在专用演示板上按原厂流程预先烧入固件，然后关闭 IDE 下载/调试会话，断开 Probe USB，再给样机独立上电。烧写属于实验准备，capture/analyze 不执行烧写。故障后不要启动演示 launch，它可能下载或改变现场。

## 可核对状态

共用应用通过 DriverLib 配置 LED1，并在前台循环中翻转引脚。引脚沿用各工程 device/device.h 的 DEVICE_GPIO_PIN_LED1 和 DEVICE_GPIO_CFG_LED1，当前 HX280025 为 GPIO31，HX2800137 为 GPIO24。烧写前核对板卡 LED 接线，其他板卡可修改对应工程的这两个定义。

每次应用循环延时约 1 ms，每 250 次循环翻转一次 LED，完整闪烁周期约 500 ms。原厂 Device_init 保留，包括关闭看门狗。停滞模式在第 65536 次循环进入原有五层调用链，约在启动 66 秒后停止翻转；实际时间还包含函数和变量更新开销。显式调试暂停也会停止翻转，单凭 LED 停止不能判断是软件停滞还是调试停机。

Trap 模式使用同一计数阈值，在约 66 秒后通过 `demoTrapEntry → demoTrapLeaf` 执行明确编码的全零非法指令（`.2byte 0x0000`）。该触发编码在支持或不支持压缩指令时均为非法指令，不使用调试断点或未知地址访问。保留原厂 `mtvec` 初始化和异常入口，不新增异常处理器或专用上下文保存区。LED 在进入异常后停止翻转。

| 对象 | 正常运行 | 软件停滞后 |
| --- | --- | --- |
| g_demo_status.mode / phase | 0 / 1 | 1 / 2 |
| g_demo_counter / status.iteration | 运行中递增，Halt 后固定 | 65536（0x10000） |
| g_demo_status.marker | 0 | 0x5354414C |
| g_demo_samples | counter、counter XOR 0xA5A5A5A5、0x12345678、0x87654321 | 0x10000、0xA5A4A5A5、0x12345678、0x87654321 |
| s_demo_cookie（文件静态） | 0 | 0x5A5AA5A5 |
| g_demo_sample_ptr | g_demo_samples 的地址，只查看指针值 | 相同 |

正常模式可能在更新一组变量的中间被 Halt，跨对象不保证一致。停滞模式的预期栈为 `demoStallLeaf → demoStallEntry → demoProcessCycle → DEMO_run → main`。函数局部属性保留调用边界，不改变原厂全局优化选项。栈仍是尽力恢复，不能以演示预期替代实际报告。

### Trap 模式的核对依据

| 项目 | 预期 |
| --- | --- |
| mode / phase | 2 / 3（TRAP_PENDING，执行非法指令前写入） |
| counter / iteration / stallIteration | 65536（0x10000） |
| marker | 0x54524150（TRAP，执行非法指令前写入） |
| samples / s_demo_cookie | 与软件停滞后的预期值相同 |
| mcause / mepc（HX280025） | mcause=2，非法指令同步异常，中断位为 0；mepc 为 demoTrapLeaf 中全零非法指令的地址，以本次 ELF 反汇编核对 |
| PC / mtvec 基址（HX280025） | PC 位于原厂 trap_entry 循环，mtvec 去除低两位后指向异常入口 |
| mtval | 由芯片实际实现决定，不作为固定通过条件 |

phase 和 marker 在故障指令之前写入，单凭它们不能证明已进入异常，需结合 `mcause`、`mepc` 和 PC。异常转移不通过普通 `call`，原厂入口也未建立普通 C 栈帧。分析时分别检查当前 PC 和 `mepc` 的符号定位，不承诺自动恢复跨越异常入口的完整调用栈，也不把软件停滞的五层栈作为 Trap 验收条件。若 PC 落在 demoTrapLeaf 的故障指令后备用循环而非原厂入口，应视为非预期行为并保留现场。

两型号原厂异常入口存在差异。HX280025 为 `trap_entry: j trap_entry`，可以保留首次非法指令异常的 CSR。HX2800137 的入口先执行 `ebreak`，随后才是 `trap_loop`。在没有调试接管的独立运行状态下，`ebreak` 可能引发第二次断点异常，按标准异常行为将 `mcause` 覆盖为 3、`mepc` 覆盖为原厂入口中 `ebreak` 的地址，并反复进入异常。因此 HX2800137 不套用 HX280025 的 CSR 预期，需结合其原厂入口和实际调试配置判读，板上结果仍待验证。本轮保留这一原厂差异，未为了演示统一而修改启动文件。

在工具根目录采集后分析：

```powershell
.\scripts\analyze.ps1 -Capture .\captures\现场_001 -Elf .\demos\hx280025_attach_demo\Debug\hx280025_attach_demo.elf `
    -Variable g_demo_status,g_demo_counter,g_demo_samples,g_demo_sample_ptr,s_demo_cookie
```

确认 ELF 是所烧固件时可加 -ElfMatchConfirmed；静态对象有歧义时用 -VariableFile demo_app.c 限定。HX2800137 使用对应工程 ELF。HX280025 的正常/停滞模式已完成指定 JTAG 组合功能验证，TRAP 模式和 HX2800137 仍待板上测试，见 [板上验证](../docs/hardware_validation.md)。

正式采集/分析不依赖本目录，客户使用已有固件时不需要烧写或构建演示。
