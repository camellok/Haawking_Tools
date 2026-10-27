# 第 1 步完成记录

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
