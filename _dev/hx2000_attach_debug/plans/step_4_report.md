# 第 4 步：共享演示、集成与本地候选完成记录

日期：2026-10-27；分支 refactor/hx2000_attach_debug。软件工作完成，真实板上验收 UNKNOWN。没有连接/烧写设备，没有发布或合并。

## 共享演示

两个原厂工程通过 .project 的 PARENT-1-PROJECT_LOC/common/app 链接同一份 demo_app.c/.h；main 仅调用各自原厂 Device_init 和 DEMO_run。普通函数按 DriverLib 简单演示规范命名/排版，不引入 HAL 分层。保留 Device_init 的原厂关闭看门狗等默认行为，没有新增引脚、外设或 Trap Handler。

共享应用支持构建时 DEMO_MODE=0 正常运行和 1 软件停滞，默认 1，65536 次循环后停滞。提供结构体、计数器、数组、指针值和文件静态 cookie。停滞预期调用链 demoStallLeaf → demoStallEntry → demoProcessCycle → DEMO_run → main；函数局部属性保留调用边界，不改 .cproject 默认优化。循环不是校准秒数计时器。

HX280025 的旧 fault_test.c/.h、trap_capture.S 从正式 src 移除，之前已有 _dev/legacy 历史副本，本步还保存在 artifacts/step_4/pre_state/hx280025_src。用户 launch 自定义保留未提交，不导出到候选包。

## 构建和集成证据

- build_demos.py 复制源码、Eclipse 配置及工作区到独立 artifacts，使用实际 IDE 2.3.17 的 Java/CDT、原厂 .cproject、Makefile 生成器和 LLVM/GCC。链接资源确实出现在生成的 demo_app/subdir.mk 中，不是只做 XML 静态检查。
- 两型号各模式 0/1，共四次实际编译/链接通过，产物和 ELF SHA256 在 vendor_build_final/result.json。原厂命令行给编译阶段携带链接参数会有 unused 参数提示，未为此修改原厂项目选项。默认普通沙箱中 CDT 原生进程启动器报 Launching failed；允许该次本地开发进程后构建通过，不意味着客户必须管理员运行。
- create_demo_snapshots.py 根据这四份 ELF 的实际函数序言、栈大小和调用点构造寄存器/SRAM，显式标注 SYNTHETIC；这不是运行仿真或硬件采集。数据范围取两个模板，字节数为 32768/45056。
- PS5.1.19041.6456 的四组正式采集模块→分析模块闭环通过：假 GDB 只提供合成数据，真实厂商 GDB 分析实际 demo ELF；停滞恢复五层、正常状态快照三层，5 个对象均 Decoded。计数器、phase、静态 cookie 与构造值一致。模拟采集返回 Partial，退出认证仍为 false；分析也保留源采集警告，没有借测试提升模板认证。
- PS7.6.5 在不含 demos/_dev 的独立 core_only 副本、含空格路径中重复四组闭环通过。PS5.1 实际独立 capture.ps1 -PrepareOnly 通过。最终候选的所有运行脚本与该已测副本逐文件相同。
- 保全检查通过：297 个原有文件与本步起始 SHA256 一致；允许变更仅两个 .project、两个 main、演示说明和移除的旧应用。两套原厂 .cproject、.haawking、启动/驱动/链接文件及用户 launch 均未改。

## 本地候选与正式说明

docs/quick_start.md、compatibility.md、hardware_validation.md 及 demos/README.md 已给出使用、构建、变量预期和硬件验收步骤。板上表各项保持 UNKNOWN；不把没有 reset 命令或合成回归通过作为无复位证明。

package_candidate.py 生成完整包（286 文件，含可分离演示源码工程）和精简包（28 文件，无 demos/_dev）。不含编译输出、采集目录、真实用户 cfg、开发文件、IDE 工具链。每包有 candidate_manifest.json 和文件 SHA256；完整包 launch 取 Git 已提交基线，排除用户未提交自定义；工作区用户文件保持原样。

候选位于忽略的 artifacts/step_4/release_candidate_final，ZIP 完整性、归档 SHA256、文件边界和个人配置排除检查通过。完整包包含原厂项目所需 lib/*.a 和版权来源文件；不附带本次生成 ELF，操作者需在自己的 IDE 中构建并保存对应固件。清理 _dev 会删除这些临时 ZIP/构建证据，正式源码与操作文档不受影响。尚未创建 GitHub Release。

原始证据：vendor_build_final、demo_snapshots、integration_ps51_run2、portable integration ps7、preservation_and_package_result.json；汇总见 step_4_result.json。

## 剩余外部验收

两芯片的独立冷启动、USB 接入、Probe/transport/速率、实际 CSR/SRAM 可读性、初始化无复位、退出保持 Halt 及实际栈/变量均待真实演示板证据。ExitHaltVerified 保持 false，不宣称正式硬件支持。按 hardware_validation.md 记录组合与 PASS/FAIL/UNKNOWN 后再定位/更新认证；本轮不启动任何现场动作，不自动恢复目标执行。
