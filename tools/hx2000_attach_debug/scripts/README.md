# 脚本入口

`capture.ps1` 已实现，参数为 `-Config`、可选 `-Output`、`-NoProgressTimeoutSeconds`（默认 120）、`-PrepareOnly`。操作见 [采集说明](../docs/capture.md)。internal 为内部依赖。

- 第 2 步已实现 `capture.ps1`。
- 第 3 步已实现 `analyze.ps1`：无 ELF 基础报告、ELF 辅助函数/调用栈及全局/静态对象查询，见 [离线分析说明](../docs/analyze.md)。

旧入口在仓库 `_dev/hx2000_attach_debug/legacy/pre_refactor/scripts` 中留作历史参考，不属于新版用法。
