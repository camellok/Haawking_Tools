"""Summarize completed offline checks and verify migration evidence."""
from pathlib import Path
import hashlib
import json

repo = Path(__file__).resolve().parents[3]
dev = repo / '_dev/hx2000_attach_debug'
tool = repo / 'tools/hx2000_attach_debug'
artifacts = dev / 'artifacts/step_1'

def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))

ps51 = read(artifacts / 'process_ps51/result.json')
ps7 = read(artifacts / 'process_ps7/result.json')
offline = read(artifacts / 'offline probe with spaces/result.json')
environment = read(artifacts / 'environment_result.json')
migration = read(artifacts / 'migration_result.json')
parses = read(artifacts / 'foundation/openocd_parse_result.json')
profiles = read(artifacts / 'foundation/foundation_result.json')
baseline = read(artifacts / 'before_refactor/inventory.json')
for data in [ps51, ps7]:
    assert data['Pass'] and all(row['Pass'] for row in data['Cases'])
assert offline['pass'] and environment['Pass']
assert all(row['ExitCode'] == 0 and row['InitExecuted'] is False for row in parses)
project137 = tool / 'demos/hx2800137_attach_demo'
current137 = {str(p.relative_to(project137)).replace('\\', '/'): hashlib.sha256(p.read_bytes()).hexdigest()
              for p in project137.rglob('*') if p.is_file()}
assert current137 == baseline['hx2800137'], 'HX2800137 original changed'
launch = (tool / 'demos/hx280025_attach_demo/hx280025_attach_demo.launch').read_bytes()
original = (artifacts / 'before_refactor/hx280025_project/hx28002x_attach_debug_base.launch').read_bytes()
assert launch.replace(b'hx280025_attach_demo', b'hx28002x_attach_debug_base') == original
for name, digest in baseline['root_logs'].items():
    assert hashlib.sha256((tool / 'captures/legacy_hx280025_20261027/root_logs' / name).read_bytes()).hexdigest() == digest
old_captures = artifacts / 'before_refactor/hx280025_project/captures'
for path in old_captures.rglob('*'):
    if path.is_file():
        target = tool / 'captures/legacy_hx280025_20261027/captures' / path.relative_to(old_captures)
        assert hashlib.sha256(path.read_bytes()).digest() == hashlib.sha256(target.read_bytes()).digest()
summary = {'step': 1, 'status': 'complete_offline_only', 'hardware_access': False,
    'powershell_5_1': ps51, 'powershell_7': ps7, 'offline_analysis': offline,
    'environment_preflight': environment, 'openocd_configuration_parses': parses,
    'profiles': profiles, 'migration_checks': {k:v for k,v in migration.items() if k != 'moves'},
    'customer_capture_and_logs_preserved': True, 'hx2800137_original_unchanged': True,
    'new_capture_implemented': False, 'new_analyzer_implemented': False,
    'shared_demo_app_implemented': False, 'next_step': 2}
(dev / 'plans/step_1_result.json').write_text(json.dumps(summary, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
report = '''# 第 1 步完成记录

日期：2026-10-27；分支 refactor/hx2000_attach_debug。
状态：第 1 步完成，停下等待用户继续。仅离线验证，未连接硬件；未进入第 2 步。

## 关键结论

PowerShell 主方案可继续，不需要新增 C++ 分析内核。Windows PowerShell 5.1.19041.6456 和 PowerShell 7.6.5 在本机 FullLanguage 环境均通过双输出流、含空格脚本路径、有效进展延长计时、持续心跳/错误仍超时、后端异常退出检查。回归阈值缩短为 1500 ms 验证逻辑，不冒称已完成正式 120 秒采集；正式入口与界面留在第 2 步。

本机 IDE 2.3.17 的 GDB 12.1 能使用标准 ELF core 容器读取合成 RV32 寄存器和 SRAM，借助匹配 ELF 的符号/CFI，恢复 fixture_leaf → fixture_middle → fixture_root 三层调用栈；全局、静态及结构体值读取与已知快照一致，而且不同于 ELF 初始值。

只用 -s 加载符号，不作为可执行内存来源；专门检查缺失 RAM 会报 Cannot access memory，不会用 ELF 初始值代替采集。合成 core 的信号元数据显示 Unknown signal，是测试容器的已知提示，不能被工具解释成客户故障原因。正式格式仍采用原始寄存器与内存索引，ELF core 只是一种离线解析适配路径。

Python 只用于 _dev 生成开发夹具和本次文件整理；发布工具不因此需要 Python。第 3 步可用 PowerShell/.NET 实现相同二进制封装，不依赖 GDB Python。尚未覆盖优化、栈损坏、复杂类型、所有 IDE 版本或所有芯片展开差异。

## 已整理内容

- 正式工具内部为 scripts、configs/templates、configs/user、demos、docs；新 capture.ps1/analyze.ps1 尚未实现，不创建虚假占位入口。
- HX280025 工程整理至 demos/hx280025_attach_demo，IDE 标识和 launch 文件名相应调整；原厂启动、链接与驱动逐文件校验不变。
- 用户 HX280025 launch 自定义内容完整保留，除必要项目名称替换外不变；Git 提交保持用户自定义为工作区修改，不静默纳入提交。原件在本地备份保全。
- HX2800137 用户空白工程逐文件校验未修改，尚未编译；两型号的同一份应用代码留到第 4 步。
- 原 scripts/docs、旧 validation 与旧工具配置归档至 _dev/legacy/pre_refactor。旧构建输出移入忽略的 _dev/artifacts/step_1/legacy_builds。
- 用户 captures、server 日志和 stackdump 保留于工具 captures/legacy_hx280025_20261027，逐文件摘要一致；不随 _dev 清理，且不提交原始现场数据。

## 配置基础

HX2800137 EDE 与 HX280025 EDD 已有模板和元数据；分别基于用户工程原厂布局声明 32 KiB 和 44 KiB 候选 SRAM。范围单位为字节，结束地址排他，不将演示栈段当作客户固定栈。物理范围完整性、保护状态及真实可访问性须后续资料/硬件验证。

两个型号的 JTAG/cJTAG 及序列号参数均通过厂商 OpenOCD V2.5.32 配置解析，执行 shutdown 前没有 init，不访问 Probe。配置不执行复位、解锁、擦写或 SRAM 工作区；保留厂商 bank 描述，禁用 GDB 编程/memory-map。解析通过不代表已获板上认证。

用户配置约定为模板 ID 加受限字面量参数：transport、速度及可选序列号，不直接执行任意 Tcl。提供 user_config.cfg 样本与 user 目录说明；加载器在第 2 步实现。用户真实配置默认不入 Git、不随更新覆盖。

## 检查与证据

结构化结果见 step_1_result.json。原始 stdout/stderr、GDB 转录、core/ELF/内存夹具、迁移清单、保全副本和 cfg 解析日志在 _dev/hx2000_attach_debug/artifacts/step_1，下次接续可直接读取。回归入口保存在 _dev/regression，仅用于开发。

本步不运行真实采集，不对设备烧写、不修改客户固件，不声称 USB 接入无复位、SRAM 保留、所有 CSR 可读或退出保持 Halt 已通过。受管客户电脑策略也未实测。

## 下一步

用户说“继续”后执行第 2 步：基于此配置契约实现 capture.ps1、异步后端管理、有界 SRAM/CSR 采集、实际状态显示、120 秒无进展超时和会话收尾。不得提前开始第 3 步或第 4 步。
'''
(dev / 'plans/step_1_report.md').write_text(report.strip() + '\n', encoding='utf-8')
checkpoint = '''# 执行接续记录

更新日期：2026-10-27
分支：refactor/hx2000_attach_debug

## 当前检查点

第 1 步已完成：关键可行性、文件保全、目录与配置基础整理。停下等待用户“继续”。
详细结果：step_1_report.md 与 step_1_result.json。
下一步：第 2 步采集端。未开始。

## 四步状态

1. 可行性验证与基础整理：完成（离线，不含硬件验收）。
2. 采集端：待用户继续。
3. 离线分析端：待开始。
4. 共用应用演示、集成验证与发布整理：待开始。

每步完成后停止。下一次“继续”从第 2 步开始，不重新执行一次性迁移；迁移脚本有起始状态保护，重复运行应拒绝覆盖。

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
'''
(dev / 'plans/checkpoint_status.md').write_text(checkpoint.strip() + '\n', encoding='utf-8')
for name in ['implementation_plan.md', 'refactoring_plan.md']:
    path = dev / 'plans' / name
    text = path.read_text(encoding='utf-8')
    text += '\n\n## 2026-10-27 第 1 步执行结果\n\n第 1 步已完成，详细产物、验证及限制见 [完成记录](step_1_report.md)。当前停止等待用户继续；第 2 步尚未开始。实际目录与接续状态以 [checkpoint_status.md](checkpoint_status.md) 为准，前文“未开始”描述保留为计划建立时的历史状态。\n'
    path.write_text(text, encoding='utf-8', newline='\n')
print('Step 1 reports/checkpoint written. All preservation and offline checks passed; step 2 not started.')
