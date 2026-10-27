"""Materialize agreed stage-1 metadata/docs; does not implement capture/analyze."""
from pathlib import Path
import shutil

repo = Path(__file__).resolve().parents[3]
tool = repo / 'tools/hx2000_attach_debug'
dev = repo / '_dev/hx2000_attach_debug'

def write(relative, text):
    path = tool / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text.strip() + '\n', encoding='utf-8', newline='\n')

chips = {
    'hx280025': ('HX280025C_EDD', 'hx280025_edd', '0x35c03', 'hxs320f280025c_edd', '0x800', [
        ('ram_m0_m1', 0, 0x1000), ('ram_ls4_ls7', 0x10000, 0x18000), ('ram_gs0', 0x18000, 0x1a000)]),
    'hx2800137': ('HX2800137_EDE', 'hx2800137_ede', '0x77c03', 'hxs320f2800137_ede', '0x3000', [
        ('ram_stack', 0, 0x800), ('ram_m0', 0x800, 0x4000), ('ram_ls0', 0x10000, 0x14000)])}

for chip, (device, identity, tapid, driver, bank_size, regions) in chips.items():
    cfg = f'''# TemplateId: {identity}; configuration-only, never issues init itself.
# STEP 1: metadata parses with IDE 2.3.17, no board certification yet.
bindto 127.0.0.1
adapter driver cmsis-dap
if {{![info exists ATTACH_TRANSPORT]}} {{ set ATTACH_TRANSPORT jtag }}
if {{![info exists ATTACH_SPEED_KHZ]}} {{ set ATTACH_SPEED_KHZ 1000 }}
transport select $ATTACH_TRANSPORT
adapter speed $ATTACH_SPEED_KHZ
if {{[info exists ATTACH_ADAPTER_SERIAL] && $ATTACH_ADAPTER_SERIAL ne ""}} {{
    adapter serial $ATTACH_ADAPTER_SERIAL
}}
reset_config none
adapter power_open off
adapter power_close off
jtag newtap riscv cpu -irlen 5 -expected-id {tapid}
target create riscv.cpu riscv -chain-position riscv.cpu -coreid 0
# Vendor metadata dependency, not erase/program/probe. No SRAM work area.
flash bank vbank0 {driver} 0x600000 0x40000 32 32 riscv.cpu riscv.flash
flash bank vbank1 {driver} 0x640000 {bank_size} 32 32 riscv.cpu riscv.flash
riscv.cpu configure -event gdb-attach {{ halt }}
riscv.cpu configure -event gdb-detach {{ }}
gdb_flash_program disable
gdb_memory_map disable
gdb_report_data_abort enable
gdb_report_register_access_error enable
tcl_port disabled
telnet_port disabled
riscv set_command_timeout_sec 10
riscv set_prefer_sba on
riscv expose_csrs 768,772,773,832-835,836
'''
    write(f'configs/templates/{chip}/attach.cfg', cfg)
    psd = f'''@{{
    SchemaVersion = 1
    TemplateId = '{identity}'
    Chip = '{device}'
    Xlen = 32
    ByteOrder = 'little'
    OpenOcdConfig = 'attach.cfg'
    AdapterDriver = 'cmsis-dap'
    DefaultTransport = 'jtag'
    CandidateTransports = @('jtag', 'cjtag')
    DefaultSpeedKHz = 1000
    VerificationStatus = 'ConfigParsedOnly_NoHardware'
    PcRegister = 'pc'
    GprCount = 32
    # Chip-wide candidates from the supplied vendor linker MEMORY layout.
    # End is exclusive, addresses/lengths are bytes. Not a customer stack limit.
    RamRegions = @(
'''
    for name, start, end in regions:
        psd += f"        @{{ Name = '{name}'; Start = 0x{start:08X}; End = 0x{end:08X} }}\n"
    psd += '''    )
    Csrs = @(
        @{ Name = 'mstatus'; Number = 0x300 }
        @{ Name = 'mie'; Number = 0x304 }
        @{ Name = 'mtvec'; Number = 0x305 }
        @{ Name = 'mepc'; Number = 0x341 }
        @{ Name = 'mcause'; Number = 0x342 }
        @{ Name = 'mtval'; Number = 0x343 }
        @{ Name = 'mip'; Number = 0x344 }
    )
}
'''
    write(f'configs/templates/{chip}/capture.psd1', psd)
    write(f'configs/templates/{chip}/user_config.cfg', f'''# Copy to configs/user/<board>.cfg and edit the literal values.
# This is a restricted input to capture.ps1, not a standalone OpenOCD script.
set ATTACH_TEMPLATE {identity}
set ATTACH_TRANSPORT jtag
set ATTACH_SPEED_KHZ 1000
# Optional literal USB serial (not interpreted as Tcl):
# set ATTACH_ADAPTER_SERIAL "12345678"
''')

write('configs/user/.gitignore', '*\n!.gitignore\n!README.md')
write('configs/user/README.md', '''# 用户配置

从 `../templates/<chip>/user_config.cfg` 复制一份，按板卡命名，例如 `customer_board.cfg`。原始模板保持不变，用户配置不会随升级覆盖，也默认不进入 Git。

用户文件采用受限的 `.cfg` 语法，只允许空行、整行 `#` 注释和单行 `set` 字面量：

```tcl
set ATTACH_TEMPLATE hx280025_edd
set ATTACH_TRANSPORT jtag
set ATTACH_SPEED_KHZ 1000
# set ATTACH_ADAPTER_SERIAL "12345678"
```

`ATTACH_TEMPLATE` 必填，必须匹配已发布模板 ID；其他值可省略而采用模板默认。transport 仅接受模板声明的值，速度限制为 1–5000 kHz，序列号为受支持的字母、数字及 `._:-` 字符。不接受重复键、未知键、多条命令、变量替换、方括号求值、反斜杠转义、source 或其他 Tcl 代码。

采集入口在主机侧将这些内容解析为数据，再将受支持的参数交给已知模板。用户文件不会直接交给 OpenOCD 执行。不能把 IDE 下载 cfg 或整个 attach.cfg 复制到这里当作用户配置；需要新的芯片范围、Probe 驱动或执行流程时由维护者增加并验证模板。

加载器将在第 2 步实现。目前这些文件定义配置契约，尚无可运行的新 capture.ps1。
''')
write('configs/README.md', '''# 配置基础（第 1 步）

- `templates/`：受维护的 OpenOCD 连接模板、芯片采集描述和可复制的用户参数样本。
- `user/`：用户从样本派生的命名参数文件，不直接执行 Tcl，不提交真实用户配置。

第 2 步的 capture.ps1 将支持直接选择 `templates/<chip>/attach.cfg`，或选择 `user/<board>.cfg`。同一型号的型号身份、SRAM、CSR 仍取自模板，不在用户文件重复定义。

目前仅完成配置阶段解析和范围/原厂来源检查。JTAG/cJTAG、CSR 可读性、全部 SRAM 可访问性、USB 接入无复位、后端退出保持 Halt 均未板上认证。

来源为两套用户工程自带的原厂 `config/haawking.cfg`、Flash/RAM 链接脚本及 `.haawking`：HX280025C EDD 与 HX2800137 EDE。描述文件候选 SRAM 合计分别为 44 KiB、32 KiB，不把例程栈段当作客户固定栈边界；更全面的芯片物理内存覆盖仍需可靠资料/硬件验证。额外厂商寄存器与未知内存地址不会自动扫描。

bank 描述保留厂商初始化所需元数据；不执行 init、probe、复位、解锁、擦写或分配 SRAM 工作区。GDB 编程和 memory-map 自动 probe 路径保持禁用。需要读 SRAM 的具体会话只在新采集端中实现。
''')
write('scripts/README.md', '''# 新入口待实现

第 1 步已归档旧脚本，避免将旧交互会话误作重构后的采集方式。

- 第 2 步实现 `capture.ps1`。
- 第 3 步实现 `analyze.ps1`。

当前目录不提供占位可执行脚本。旧入口只在仓库 `_dev/hx2000_attach_debug/legacy/pre_refactor/scripts` 中留作历史参考。
''')
write('demos/README.md', '''# 随工具提供的独立演示

- `hx2800137_attach_demo/`：用户提供的原厂空白工程，本步保持文件内容不变。
- `hx280025_attach_demo/`：由原 hx28002x_attach_debug_base 保全后整理，IDE 项目标识和 launch 文件名已对应新名称；自定义 launch 设置保留。
- `common/app/`：第 4 步放置两个型号共同编译的唯一一份应用代码，目前尚未实现。

当前两套工程还没有完成同应用集成，HX280025 内的旧故障模式仅是待替换的历史基础，不是新工具要求。先不要把它们当作重构后已完成的演示。

原厂启动、链接、设备初始化与驱动保留各工程差异；以后通过 IDE 链接资源/相对引用接入 common/app，不维护两份应用副本。旧工作区的 HX280025 路径已经变化，后续按新路径重新导入，不删除或搬移旧 .metadata。

正式采集/分析不依赖本目录，客户使用已有固件时不需要烧写或构建演示。
''')
write('demos/common/app/README.md', '''# 共用演示应用预留位置

第 4 步才实现 demo_app.c / demo_app.h，并让两个原厂 IDE 工程引用同一份源码。第 1 步不创建虚假的应用实现，不修改用户 HX2800137 空白工程。
''')
write('demos/hx280025_attach_demo/README.md', '''# HX280025 演示工程基础

本目录由旧 hx28002x_attach_debug_base 迁移，IDE 工程名/launch 名称调整为 hx280025_attach_demo。除必要的项目名称引用之外，用户原 launch 自定义设置保持不变；原厂启动、链接与驱动逐文件校验不变。

应用仍是旧实现，新的共用演示应用留到第 4 步接入，不应作为正式工具的数据依赖。IDE 下载/重启配置原样保留，仅用于演示固件准备，不用于客户现场采集。

旧构建输出在仓库 _dev/hx2000_attach_debug/artifacts/step_1/legacy_builds 保全；旧 validation 和说明已归档 _dev/legacy；原 captures 与 server 日志仍在工具 captures/legacy_hx280025_20261027 下保存，不随 _dev 清理。
''')
write('demos/.gitignore', '**/Debug/\n**/Release/\n**/offline_build/\n**/captures/\n*.log\n*.stackdump')
write('docs/README.md', '''# 文档状态

重构第 1 步只完成可行性和目录/配置基础，正式用户操作指南在后续实现时编写。旧说明与旧执行过程已归档到仓库 _dev/hx2000_attach_debug/legacy，不能作为新入口说明。

当前配置约定见 [配置基础](../configs/README.md)，演示状态见 [演示说明](../demos/README.md)。采集和分析尚未完成，不执行旧教程中的命令来尝试新流程。
''')
write('README.md', '''# HX2000 Attach Debug

用于客户样机长时间运行/试产停滞后的状态采集与离线分析。目标是不复位、不烧录、不修改客户程序，使用厂商工具链读取寄存器与可访问 SRAM；匹配 ELF 在事后用于函数、调用栈及全局/静态变量解析。

**当前为重构第 1 步基础，尚无新的可用采集或分析入口，尚未连接硬件验证。**

| 目录 | 职责 |
| --- | --- |
| scripts/ | 后续的 capture.ps1、analyze.ps1 与少量内部实现 |
| configs/templates/ | HX2800137 EDE、HX280025 EDD 预置模板与采集描述 |
| configs/user/ | 用户基于模板形成的受限连接参数文件 |
| demos/ | 随工具提供、可移除的两个型号演示；共用应用待第 4 步 |
| docs/ | 正式工具使用和兼容性说明 |

[配置约定](configs/README.md) · [用户配置](configs/user/README.md) · [演示状态](demos/README.md)

已在本机 PowerShell 5.1/7 验证异步进程、双输出流、无进展超时的可行性；厂商 GDB 12.1 已通过纯离线合成快照的函数、三层调用栈及全局/静态变量验证。不依赖 GDB Python，不需要新增 C++ 内核；受管客户环境和真实板上能力仍需单独验证。

运行环境将以 HAAWKING_IDE_ROOT 指向用户 IDE，采集不要求 ELF，不要求客户程序定义任何专用变量或 Trap Handler。无需修改或烧写演示程序即可使用未来的正式采集入口。

原项目已整理至 demos/hx280025_attach_demo；原用户现场文件保留于 captures/legacy_hx280025_20261027。captures 是用户数据，默认不入 Git，也不随开发材料清理。仓库 _dev 保存旧实现、计划和回归，发布工具不会依赖它。
''')
for name in ['attach_only.cfg', 'attach_target.psd1']:
    source = tool / 'demos/hx280025_attach_demo/config' / name
    target = dev / 'legacy/pre_refactor/chip_config' / name
    if source.exists():
        if target.exists():
            raise RuntimeError('Legacy config destination already exists: ' + str(target))
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(source), str(target))

readme = repo / 'README.md'
text = readme.read_text(encoding='utf-8').replace('Attach 现场调试文档、采集脚本与测试工程（离线验证通过）',
    '现场采集与离线分析工具（重构中：第 1 步基础完成，新入口待实现）')
text = text.replace('HX2000；首个验证目标 HX280025，板上结果 UNKNOWN',
    '计划适配 HX2800137 / HX280025；板上结果 UNKNOWN')
readme.write_text(text, encoding='utf-8', newline='\n')
print('Created template/user contracts and phase-appropriate documentation. No capture/analyze implemented.')
