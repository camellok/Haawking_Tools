# 执行接续记录

更新日期：2026-10-27
分支：refactor/hx2000_attach_debug

## 当前检查点

已完成：需求讨论、目录确认、四步实施计划。
当前：第 1 步尚未开始，等待用户“继续”。
已完成的实施步骤：无。

## 四步状态

1. 可行性验证与基础整理：待开始。
2. 采集端：待开始。
3. 离线分析端：待开始。
4. 共用应用演示、集成验证与发布整理：待开始。

每步完成后必须停止，不自动进入下一步。用户“继续”表示执行下一个未完成步骤；如上次在步骤中途被打断，则恢复当前步骤。

## 已提供工程与需保留内容

- HX2800137 空白工程已找到：tools/hx2000_attach_debug/demos/hx2800137_attach_demo；本轮仅读取工程标识，尚未构建。
- 现有 HX280025 工程：tools/hx2000_attach_debug/hx28002x_attach_debug_base，待保全后整理入 demos。
- 用户未提交修改：hx28002x_attach_debug_base/hx28002x_attach_debug_base.launch，禁止静默覆盖。
- 未跟踪 openocd.exe.stackdump、已有 captures 和 server 日志：保留，区分现场数据和开发材料，不自动删除。

## 接续依据与下一动作

目录以 directory_structure.md 的最新方案为准；具体工作和四步边界见 implementation_plan.md；行为要求见 tool_design.md。旧实现与旧文档只作待复核材料。

下一动作：开展第 1 步最小可行性验证，临时输出写入 _dev/hx2000_attach_debug；通过关键路径后再保全与迁移。此处尚无需要恢复的运行进程或已执行实验。
