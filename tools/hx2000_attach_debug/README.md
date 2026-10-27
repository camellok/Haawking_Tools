# HX2000 Attach Debug

用于客户样机长时间运行/试产停滞后的状态采集与离线分析。目标是不复位、不烧录、不修改客户程序，使用厂商工具链读取寄存器与可访问 SRAM；匹配 ELF 在事后用于函数、调用栈及全局/静态变量解析。

**采集 capture.ps1 和离线分析 analyze.ps1 已实现，通过隔离采集后端及真实 GDB 离线验证。尚未连接硬件验收；共用应用演示留待第 4 步。**

| 目录 | 职责 |
| --- | --- |
| scripts/ | capture.ps1、analyze.ps1 与内部实现 |
| configs/templates/ | HX2800137 EDE、HX280025 EDD 预置模板与采集描述 |
| configs/user/ | 用户基于模板形成的受限连接参数文件 |
| demos/ | 随工具提供、可移除的两个型号演示；共用应用待第 4 步 |
| docs/ | 正式工具使用和兼容性说明 |

[采集操作](docs/capture.md) · [离线分析](docs/analyze.md) · [配置约定](configs/README.md) · [用户配置](configs/user/README.md) · [演示状态](demos/README.md)

已在本机 PowerShell 5.1/7 验证异步进程、双输出流、无进展超时的可行性；厂商 GDB 12.1 已通过纯离线合成快照的函数、三层调用栈及全局/静态变量验证。不依赖 GDB Python，不需要新增 C++ 内核；受管客户环境和真实板上能力仍需单独验证。

运行环境以 HAAWKING_IDE_ROOT 指向用户 IDE，采集不要求 ELF，不要求客户程序定义任何专用变量或 Trap Handler。演示不是工具运行依赖。步骤、输出和限制见 [采集说明](docs/capture.md)。

原项目已整理至 demos/hx280025_attach_demo；原用户现场文件保留于 captures/legacy_hx280025_20261027。captures 是用户数据，默认不入 Git，也不随开发材料清理。仓库 _dev 保存旧实现、计划和回归，发布工具不会依赖它。
