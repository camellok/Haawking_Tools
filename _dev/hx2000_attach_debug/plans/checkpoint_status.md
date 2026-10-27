# 执行接续记录

更新日期：2026-10-27
分支：refactor/hx2000_attach_debug

## 当前检查点

第 3 步已完成，停止等待用户继续。
详细结果：step_3_report.md 与 step_3_result.json；前两步记录保留。
下一步为第 4 步共用应用演示、集成验证与发布整理；硬件未验收。

## 四步状态

1. 可行性验证与基础整理：完成（离线，不含硬件验收）。
2. 采集端：完成（隔离后端/真实 GDB 离线验证，未板上验收）。
3. 离线分析端：完成（PS5.1/7 真实 GDB + 合成快照、异常后端回归）。
4. 共用应用演示、集成验证与发布整理：待开始。

每步完成后停止。下一次“继续”从第 4 步开始，不重复迁移或覆盖用户 launch 修改。

## 已保全和调整

- HX2800137 空白工程在 tools/hx2000_attach_debug/demos/hx2800137_attach_demo，逐文件未变；还未构建。
- HX280025 在 tools/hx2000_attach_debug/demos/hx280025_attach_demo，工程名/launch 名称已调整，原厂文件不变；应用仍为待第 4 步替换的旧逻辑。
- 用户 launch 自定义仍保留为新路径下的未提交修改，不纳入本步提交；原件有校验过的备份。
- 用户现场数据及日志在 tools/hx2000_attach_debug/captures/legacy_hx280025_20261027，默认忽略，不能删除。
- _dev/artifacts/step_1/before_refactor 保存迁移前完整校验备份，legacy_builds 保存旧构建产物；都是开发本机数据，不提交。
- 旧入口和旧文档归档 _dev/legacy/pre_refactor；正式 README 已避免旧入口误用。

## 第 2 步实现依据

configs/templates/<chip>/attach.cfg 是已知配置代码，capture.psd1 提供型号/CSR/SRAM；configs/user 为受限参数数据，不直接执行 Tcl。契约见工具 configs/README.md 和 configs/user/README.md。

优先兼容 PowerShell 5.1/.NET，使用异步双输出流；无有效进展 120 秒超时，日志/心跳不能重置计时。原始 GDB 12.1 不支持 Python，但离线 core+符号路径已证明可行。不要要求采集端加载演示 ELF 或读取 g_trap_frame。

没有后台调试服务或硬件实验由本步启动。只测试了本步专门启动、已清理的假后端进程以及纯离线工具；不应终止用户其他进程。
