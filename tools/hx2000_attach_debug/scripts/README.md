# 脚本入口

`capture.ps1` 已实现，参数为 `-Config`、可选 `-Output`、`-NoProgressTimeoutSeconds`（默认 120）、`-PrepareOnly`。操作见 [采集说明](../docs/capture.md)。internal 为内部依赖。

- `capture.ps1`：一条命令完成现场采集和收尾。
- `analyze.ps1`：无 ELF 基础报告、ELF 辅助函数/调用栈及全局/静态对象查询，见 [离线分析说明](../docs/analyze.md)。

独立使用时保留整个 scripts 和 configs 目录，不单独复制入口脚本。
