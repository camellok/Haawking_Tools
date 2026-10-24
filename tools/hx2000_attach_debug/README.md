# HX2000 Attach Debug

## Attach Only — DO NOT RESET / DO NOT LOAD

共用文档和脚本位于本目录；芯片源码、配置及验证记录保存在各芯片工程中。当前仅适配 HX280025 EDD 的实验工程，板上 Attach 能力与无复位结论均为 **UNKNOWN**。

以下命令只用于供电稳定、已烧写正确测试固件的独立实验板。先阅读[操作流程](docs/attach_debug.md)，确认芯片工程内配置、Probe、JTAG/cJTAG 和内存边界。不要使用 IDE 的原下载/重启流程做 Attach。

```powershell
# Terminal 1；切换到本 README 所在目录。LogPath 必须尚不存在。
.\scripts\start_attach_server.ps1 `
    -ProjectPath .\hx28002x_attach_debug_base `
    -Transport jtag -LogPath .\server_001.log

# Terminal 2；将 ElfPath 替换成此次实验实际构建、烧写的 ELF。
.\scripts\collect_context.ps1 `
    -ProjectPath .\hx28002x_attach_debug_base `
    -ElfPath .\hx28002x_attach_debug_base\Debug\hx28002x_attach_debug_base.elf
```

两个入口均支持 `-PrepareOnly`：校验路径、显示将使用的参数，**不连接硬件**。GDB 使用 `-nx`，采集后保持交互会话；不自动 resume、detach 或关闭 server。`-DumpRam` 可额外保存芯片配置列出的 RAM。

默认 IDE 根目录为 `D:\Haawking-IDE-2.3.17`，可传 `-IdeRoot`；也可显式传 `-OpenOcdPath` / `-GdbPath`。GDB 端口默认 3333，支持 `-GdbPort`。

## 入口

- [共用调试流程与限制](docs/attach_debug.md)
- [GDB 命令](docs/gdb_commands.md)、[OpenOCD 命令与禁止操作](docs/openocd_commands.md)
- [HX28002x 实验工程](hx28002x_attach_debug_base/README.md)
- [芯片验证矩阵](hx28002x_attach_debug_base/validation/test_results.md)
- [设计](docs/design.md)、[实施记录](docs/implementation_plan.md)

每次采集保存 ELF SHA256、命令清单、日志与内存文件，不能把部分读取成功作为完整验收。共享脚本无芯片地址；新增芯片时提供自己的配置和边界，逐型号验证。

启动异常时可增加 `-DebugLevel 3` 并使用新的日志文件名；脚本会记录原生异常码。当前厂商版本避免使用 `-d3` 短选项，详细级别由脚本内部的 `debug_level` 命令设置。
