# 离线验证记录

日期：2026-10-23。使用用户确认的 IDE 2.3.17 工具链，**未连接硬件、未烧写、未执行 init 或 Attach**。

## 构建

编译器：Haawking LLVM 13.0.1 / 10104 Beta1。使用实际工程中的 39 个原厂 C/汇编对象及新增测试源码。ISA 为 `rv32imfc_xhaawkaa1p0_xhaawkab1p0_xhaawkac1p0`、ABI 为 `ilp32f`，`-O0 -g3 -gdwarf-3 -fno-omit-frame-pointer -fno-optimize-sibling-calls`。通过 IDE 2.3.17 的 GCC sysroot/链接器链接原 Flash ld 和原库。

原始命令与输出在本机 `offline_build/build_commands.log`；[结构化记录](offline_verification.json)保留完整参数与检查结果。离线验证脚本运行于本地临时目录；工程仍以现有 IDE 构建体系维护，没有新增第二套产品构建系统。

| 模式 | 编译/链接 | ELF 字节数 | SHA256 |
| --- | --- | --- | --- |
| 0 | PASS | 143156 | `64ecdd895a8e8ec3ab1d2574b465c3ed93abc4192a3d6af45501d539c5d47dd7` |
| 1 | PASS | 145260 | `e9b1608e39563415055edb17d5f95487066f3d482d52c624fa0902d27f2940ae` |
| 2 | PASS | 145352 | `a49960014949738afb5617c45b562d940f26cfcafebbd29ddec9b7c9acf762db` |

每个模式的 ELF、MAP、LST 和符号列表位于 `offline_build/mode_0/`、`mode_1/`、`mode_2/`。产物忽略于 Git，避免与后续 IDE 构建混淆；它们仍保留在本机供实验使用。完整 IDE 界面构建尚未验证，不据此宣称 IDE 点击构建已通过。

## 检查结果

- PASS：三个模式均保留必要调试标记、快照与模式符号；专门修复过链接垃圾回收导致调试标记消失的问题。
- PASS：模式 1、2 的 `FAULT_run -> faultTestLevel1 -> faultTestLevel2 -> faultTestLevel3 -> triggerFault` 均为实际 jal 调用，局部栈标记和栈帧保留。
- PASS：Trap 快照入口为 64 条反汇编指令，无 SP 写入，无 SP 相对访存；原 SP 写入快照 offset 8，原 t0 写入 offset 20；mcause/mepc/mtval/mstatus 布局为 128/132/136/140 字节。
- PASS：模式 2 的 `fault_illegal_instruction` 对应两个全零 16 位编码（共 32 位 `.word`），反汇编为 unimp。实际芯片是否 Trap、mcause/mepc 是否正确仍是 UNKNOWN。
- PASS：两个 PowerShell 入口语法检查与 PrepareOnly；PrepareOnly 未创建采集目录、未启动 server/GDB。
- PASS：厂商 OpenOCD V2.5.32 解析独立 cfg 后直接 shutdown 成功；该检查不执行 init，不代表 Probe 初始化或连接无复位已验证。
- PASS：本机 GDB 12.1 的 ELF 夹具验证了 dump 上界裁剪（期望/实际 8 字节）、SP 等于排他上界时跳过、未对齐时跳过，以及含空格的 source 路径。夹具读取 ELF 中代码字节，不是芯片 SRAM 实测。
- PASS：已确认 GDB 无 Python；独立 -ex 的失败不会阻止后续 -ex。修正了该 GDB 的 source 文件名语法：路径直接作为命令余下部分传递，不在 source 参数外添加会被当作文件名的引号。
- PASS：Attach 命令清单无下载、复位、继续、单步、目标函数调用。初版 cfg 无 Flash bank、SRAM 工作区或解锁动作；2026-10-24 因厂商 examine 的空指针依赖补入 bank 元数据，见 openocd_startup_diagnostics.md。
- PASS：原 `.cproject`、`.project`、`.haawking`、`.launch`、`config/haawking.cfg`、`crt.S` 与 Flash 链接脚本的 SHA256 保持不变。

## 未完成的板上验收

Probe/板卡/硅版本、供电和复位线、CSR 实际可读性、程序缓冲区副作用、RAM 保留、Stack dump、backtrace、连接与退出行为均未实测。无复位结论维持 UNKNOWN，见[测试矩阵](test_results.md)。

## 2026-10-24：IDE 构建目录冲突修复

用户执行 Rebuild 时出现 `make: No rule to make target 'clean'`。实际工作区日志显示 `A resource exists with a different case: '/hx28002x_attach_debug_base/debug'`：文档目录 `debug` 与默认构建目录 `Debug` 在 Windows 上冲突，阻止 Makefile 生成。

已将芯片文档和验证记录迁至 `validation/`，更新共用说明中的引用，保留 IDE 默认 `Debug` 构建路径。原目录还被 Git 的 `Debug/` 忽略规则匹配，因此这次将验证文档补入版本控制。

验证：使用用户确认的 IDE 2.3.17 内置 `org.eclipse.cdt.managedbuilder.core.headlessbuild`，在独立临时工作区导入实际工程，执行 Debug 构建成功；生成 `Debug/makefile`、ELF、HEX 和 MAP。默认正常运行模式 ELF 为 115200 字节，size 输出 text=8713、data=28、bss=192；这与先前显式 -O0 的离线构建产物不同，采集时必须使用实际烧写版本的 ELF。

对生成目录执行 `make -O -j8 -n clean` 成功，确认 clean 规则存在；该检查只打印命令，不删除构建产物。`.cproject`、`.project` 未修改，独立构建器生成的语言扫描设置已恢复；用户已有 `.launch` 修改保持原样。没有下载、复位或连接硬件。

原 IDE 窗口需选择工程按 F5 刷新，再执行 Rebuild，使其资源缓存同步目录变化。此前关于 IDE 构建未验证的记录描述 2026-10-23 状态；现在默认模式已通过 IDE 无界面构建，另外两个模式仍仅有此前离线构建记录。