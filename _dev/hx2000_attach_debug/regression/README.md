# 第 1 步开发验证

所有文件仅用于开发，不是正式工具运行依赖。输出放入忽略的 `../artifacts/step_1/`；不连接 Probe 或目标。

- `verify_processes.ps1`：可重复执行的 PowerShell 5.1/7 异步双输出流、含空格路径、有效进展及超时/退出检查；只启动并清理 `fake_backend.ps1`。
- `verify_environment.ps1`：无进程启动的工具路径及无效根目录检查。
- `verify_offline.py`、`offline_fixture.c`、`offline_frames.S`、`offline_fixture.ld`：开发用 Python 生成合成 RV32 ELF/core 与已知内存；调用厂商编译器/GDB验证符号、栈、变量及缺失内存行为。链接文件不是芯片启动/生产链接脚本。正式解析适配可使用 PowerShell/.NET，无需发布 Python。
- `verify_foundation.ps1`：检查芯片描述结构、区间、配置无主动目标操作及 IDE XML 名称一致性。
- `migrate_layout_step_1.py`、`create_foundation_step_1.py`：本次一次性整理辅助文件，不属于回归套件；完成迁移后不要再次运行，更不能对这些文件执行通配批处理。
- `finalize_step_1.py`：本次检查与完成记录辅助文件，仅用于第 1 步收尾；后续步骤不能运行它覆盖接续状态。

结果摘要在 `../plans/step_1_report.md` 与 `step_1_result.json`。真实采集数据保留在工具 `captures/`，不放到可随发布删除的开发输出中。
