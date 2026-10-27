# 目录结构修订：随工具演示与用户配置

日期：2026-10-27
状态：用户已确认目录方案，并已创建 HX2800137 空白工程；第 1 步目录与配置基础已整理，演示共用应用尚待第 4 步。执行分四步，每步完成停止等待继续，见 implementation_plan.md 和 checkpoint_status.md。

本修订优先于前述计划中的仓库根 demos 和 targets 布局。正式工具内部携带演示，配置划分模板和用户两区，_dev 仍集中管理临时开发材料。

```text
Haawking_Tools/
  tools/hx2000_attach_debug/
    README.md
    scripts/
      capture.ps1
      analyze.ps1
    configs/
      templates/
        hx2800137/
          attach.cfg
          capture.psd1
        hx280025/
          attach.cfg
          capture.psd1
      user/
        README.md
    demos/
      README.md
      common/
        app/
          demo_app.c
          demo_app.h
      hx2800137_attach_demo/
      hx280025_attach_demo/
    docs/
  _dev/hx2000_attach_debug/
    plans/
    regression/
    artifacts/
    legacy/
```

## 演示的分发与代码归属

演示随正式工具提供，在工具内部的 demos 中；采集和分析入口不引用 demos，整个 demos 可移除而不影响工具运行。可选组件不等于必须放在工具目录外。

所有型号的演示应用采用同一份 common/app 下的 C 源码和头文件。两套 IDE 工程通过链接资源或原厂构建体系支持的相对引用编译这份源码，不各自复制一份再手工同步，不在应用代码中堆叠型号条件分支。

每个型号工程保留对应原厂启动、链接脚本、设备初始化、驱动和工程配置。工程 main.c 只承担必要的原厂初始化与共用演示应用调用；芯片差异留在各自原厂基础中，不进入共用故障场景逻辑。实际链接资源方式在接收空白工程后核实，不另造一套构建系统。

HX2800137 空白工程由用户创建提供，Agent 等待该工程，不自行选择其他旧工程代替。现有 HX280025 工程作为另一套演示的基础，保留用户已有修改，按新结构对齐。

## 配置的两区布局

configs/templates/<chip>/ 保存维护者提供、测试过的连接模板与芯片采集描述。capture.psd1 记录关联芯片、SRAM 范围及 CSR 等信息，不从 Tcl 文本中猜测。此布局取代原 targets 目录，避免相同适配数据分散维护。

configs/user/ 保存用户基于模板形成的命名配置。预置配置可以直接使用，需要个性化时复制/派生到 user 后编辑，不能覆盖 templates。实际用户文件默认不进入仓库版本控制，升级时不覆盖或清空；目录中保留说明文件。

用户配置必须关联明确的模板/芯片描述，不直接加载任意 IDE 下载 cfg。建议可修改项限于已支持的连接参数，如 Probe 标识、JTAG/cJTAG 和速度；芯片 SRAM 范围、只读操作序列与退出策略由维护者适配控制。

cfg 是可执行 Tcl，不能承诺仅用关键字扫描就能证明任意修改后的 cfg 没有 reset/program。用户配置最终采用何种受限格式、支持哪些改动及如何校验，需要在该结构确认后冻结；不能把“存入 user 目录”当作安全或兼容性证明。本轮不实现加载器，不扩大为任意 Tcl 支持。

接口路径示意：

```powershell
.\scripts\capture.ps1 -Config .\configs\templates\hx280025\attach.cfg
.\scripts\capture.ps1 -Config .\configs\user\customer_board.cfg
```

第二条仅表示入口允许用户配置，并不表示这些文件已创建或其加载协议已经实现。

## 迁移与交付边界

1. 不再创建仓库根 demos/hx2000_attach_debug。
2. 原 targets 规划合并进 configs/templates；脚本和正式文档只保留这一套配置定位方式。
3. 工具发布目录包含 scripts、configs、docs，并可附带 demos；验证删除 demos 后采集/分析仍能正常工作。
4. _dev 在正式工具之外，发布可整体排除。演示 IDE 的 Debug/Release 等产物继续忽略，不搬入正式源码。
5. 用户现场数据、用户 configs 和原 .launch 修改不因迁移、升级或发布整理而删除。

后续实施计划依此调整，首个动作仍为已约定的最小可行性验证；本轮只确认目录，不开始代码重构。
