# HX2000 Attach Debug

## Attach Only — DO NOT RESET / DO NOT LOAD

用于 HX2000 系列的 Attach 调试共用说明与命令行采集工具。首个计划验证的芯片为 HX280025。

当前状态：设计阶段，采集脚本和芯片 `.cfg` 尚未实现，板上能力为 UNKNOWN。此时没有可直接执行的现场 Attach 命令。

## 内容组织

- [设计与分工](docs/design.md)：共用文档、脚本与芯片专用配置的组织方式。
- `scripts/`（计划）：PowerShell 启动入口与 GDB 采集脚本。
- `hx28002x_attach_debug_base/config/`：现有芯片工程配置；独立 Attach 配置将在此新增。
- `hx28002x_attach_debug_base/debug/`（计划）：该芯片实际环境、测试矩阵及证据。

HX280025 Haawking IDE 工程已由用户创建于 `hx28002x_attach_debug_base/`。该工程保存芯片专用源码、配置与验证记录；共用文档和脚本保存在工程外，共用工具使用工程生成的 ELF、MAP、反汇编文件。后续其他芯片工程按相同方式独立加入。

不修改 IDE 配置，使用 PowerShell、独立 `.cfg` 和 GDB 完成后续 Attach。首次烧写与 Attach 分开；现场采集不复位、不下载、不擦除 Flash。

芯片的 CSR 支持、存储器边界、Probe、连接事件和无复位证据分别验证，不将某一个型号的结果直接推广到整个系列。
