# Haawking 个人共用开发环境设计

日期：2026-12-09。状态：会话方案已认可，本文待用户审阅；尚未实施共用化迁移。

## 目标与使用者

用户通过 Codex 辅助 Haawking 工程开发、验证和问题研究。期望进入工程并提出普通开发任务后，Agent 主动定位环境、选对版本、运行检查、完成离线构建并返回可信结果，不要求用户逐次提供工具路径。

本阶段只交付本机共用环境发现与离线构建。岗位 SOP、云端资料库、VS Code 插件、MCP、硬件下载和调试另行处理。当前独立样板已验证构建；不把该结果等同于共用化、新聊天自动发现或实板验收。

## 已确认现状

- 当前仓库用于独立实用工具，工具文件不得包含本机绝对路径或临时输出；本机配置应独立忽略。
- 已安装的 Haawking IDE 包括 2.3.15Pre、2.3.16Pre、2.3.17Pre、2.3.18.1.0、2.3.19Pre；另发现 2.3.13 目录，未验证其安装完整性。
- 本机用户级 `C:\Users\lutia\.codex\AGENTS.md` 当前为空文件。安装时仍须重新检查，不能依赖本次快照覆盖未来内容。
- 样板工程为 `D:\WorkSpaceHaawk\system_interrupt\jbd_interrupt_nested_driverlib`，`.haawking` 声明 HXS320F2800137 EDE，Debug / Flash；已使用 IDE 2.3.17Pre 在隔离快照中构建出 ELF、HEX、MAP。
- 样板原 Makefile 含搬迁前路径，不能直接作为可靠构建入口。
- 原厂无界面构建需要显式设置 JVM 属性 `Haawking_IDE_Version`，否则生成的链接标记回退到 `IDE_VERSION_2_1_0`。已验证显式设置能生成 `IDE_VERSION_2_3_17Pre`。
- 样板有编译参数警告及 IDE 插件 manifest 诊断；这些与源码编译错误分别记录，不声称零警告。

## 总体结构与路径

共用包放在当前仓库 `tools/haawking-environment/`，遵循仓库工具目录规范；本机所有工程调用这一份脚本。内部模块按实际需要拆分，不为每个动作建立一套独立框架。

```text
tools/haawking-environment/
  README.md
  .gitignore
  scripts/
    inspect-project.ps1
    check-environment.ps1
    build-project.ps1
    install-entry.ps1
  skill/
    SKILL.md
  examples/
    toolchains.example.json
    environment.example.json
  docs/
    troubleshooting.md
  .local/
    toolchains.local.json

用户技能目录/haawking-environment/
  SKILL.md
  installation.local.json

具体工程/.agent/
  environment.json             # 仅在需要明确绑定时存在
  runs/                        # 运行生成，不参与源码版本管理
```

`.local/` 整体忽略。工具链登记文件在本机共用包中仅一份。可分发源码和示例使用占位路径；真实绝对路径不得进入仓库提交。技能规范以官方支持的用户技能位置为准，首选 `C:\Users\lutia\.agents\skills\haawking-environment`，安装前核实当前客户端支持情况。

安装技能的 `installation.local.json` 只保存共用包绝对路径。Skill 先读此绑定，然后读取共用包内本机登记表；不维护第二份工具链列表。共用包移动后更新这个绑定，失效时给出明确诊断。

## 入口与 token 控制

用户级 AGENTS.md 增加带起止标记的短段落，说明 Haawking 任务应使用环境 Skill、禁止静默换版本，并提供共用包入口作为 Skill 未发现时的后备路径。安装器只管理这一段，保留已有用户指令，更新前备份，重复安装不重复追加。

Skill 元数据描述 Haawking 工程识别、环境检查、离线构建及相关失败排查的适用场景。正文保留必要流程，详细问题处理按需读取 troubleshooting。不得把所有工具版本、目录清单和历史实验日志写进 AGENTS.md 或 Skill 正文。

常规工程不要求 AGENTS.md。项目特殊指令仅在确有需要时保留；工程必须绑定的选择写入 environment.json，避免给每个工程复制通用流程。样板原 AGENTS.md 的通用长说明迁移后删减为短说明；除去已确认由此次试用创建的内容，不修改其他指令。

入口属于指令引导，不能承诺强制触发。新聊天自动发现单独验收。脚本在每次执行构建时内部调用环境检查，不依赖 Agent 是否先独立运行检查；不改变当前权限策略。

## 配置与识别规则

本机登记表 schemaVersion=1，包含以稳定 ID 为键的 toolchains。每项记录 ideRoot、预期 IDE 版本、可用后端类型及验证状态。只有实测版本标记为 buildVerified；目录存在不等同于可构建。GDB/OpenOCD 本阶段只记录可用位置，不执行目标连接。

工程 environment.json schemaVersion=1，最小字段为 toolchain 和 configuration。对样板使用 `haawking-2.3.17`、`Debug`。projectName、deviceMacro 等能够从原工程可靠读取的信息不重复维护。超时等运行参数使用共用默认值或显式命令参数，不复制到每个工程。

inspect-project 接受显式 ProjectRoot，不从当前目录任意推断其他工程。解析 .project、.haawking、.cproject，返回名称、芯片、构建配置、关联资源、外部绝对路径和绑定信息。它不导入工程、不执行构建、不写项目配置。

工具链以项目显式绑定为准。没有绑定时，历史生成文件和日志仅提供候选线索；即使线索单一，也在首次构建前请求确定版本，不能把“最新”“唯一安装”或 PATH 顺序作为隐式绑定。配置只有一个时可作为候选；多个时必须明确选择。

明确绑定、工程元数据和已选配置发生冲突时停止，并列出证据。Agent 在用户完成选择后可写入小配置，后续正常任务不重复询问。CLI 不自行交互等待输入，返回结构化 NeedSelection 状态及候选项。

## 统一执行契约

公共入口为 PowerShell 脚本，首个支持运行环境为当前 Windows PowerShell 7；PowerShell 5.1 在通过对应验证后再声明支持。不安装 Python、Node 或其他新运行时作为构建前置依赖。

- inspect-project：输入 ProjectRoot，输出结构化发现结果。
- check-environment：输入 ProjectRoot，读取其绑定与共用登记表，验证 IDE 版本、Java、launcher、构建工具、配置和源依赖；不执行目标程序或连接硬件。
- build-project：输入 ProjectRoot，可选 OutputRoot 和 TimeoutSeconds；内部检查后执行隔离全量构建。
- install-entry：输入共用包位置，生成或更新用户入口和技能绑定，检查现有内容并备份；不自动修改全部工程。

面向 Agent 的 stdout 仅输出最终 JSON；原厂过程日志重定向到运行目录。命令成功退出 0；缺失信息、环境检查失败或构建失败退出非 0，JSON 保留可区分的状态。异常和原厂日志不泄露调试密钥。

每次构建在当前进程内设置 PATH 并恢复，使用选定 IDE 的绝对 Java 和构建器路径，不修改全局环境变量、执行策略或 IDE 安装目录。Eclipse configuration 和 workspace 均独立创建。

## 隔离构建与结果

每次使用唯一运行目录，默认在工程 `.agent/runs/`。原源码、.cproject、.settings、.launch 和历史 Debug 不被构建器写入。快照包含构建所需源码、启动文件、链接脚本和库；排除 .agent、.git、.metadata、所有声明构建配置的输出目录，以及不参与构建的 .launch。既有配置含密码时不得输出其内容。

关联资源、重解析点、工程外源依赖和未支持的自定义构建动作，首版检查失败并指出原因；不静默跳过依赖或执行未识别的外部动作。明确的原厂安装依赖允许指向已选工具链，其他外部引用需先完成支持与验证。

构建用 CDT 原生配置生成 Makefile，保留原编译选项，不转成 CMake、不修改生成文件。启动显式传入已验证的版本属性，并检查生成 Makefile 中的版本标记。

summary.json 至少包含状态、原工程、配置、芯片、工具链身份、快照位置、输入指纹、退出码、日志位置、实际编译警告、源码/链接错误、IDE manifest 诊断，以及新 ELF/HEX/MAP 的绝对路径、长度和 SHA256。检查退出码、成功汇总、新 ELF 与声明的附加产物；不能强制要求工程未配置生成的 HEX/MAP。

构建前后核对原始输入，若实验过程中输入变化则该结果不代表当前源码。原始快照输入指纹保留供追溯。ELF 调试路径对应快照，不自动把它用于原 .launch；HEX 一致也不证明实板运行成功。

超时有界，只清理本次创建的 Java 及其子进程，记录超时和清理结果，不终止用户已有 IDE/GDB/OpenOCD。正常构建不自动清理历史结果。首版文档给出按明确运行目录清理的方法；后续独立增加有边界的清理命令，不阻塞首版交付。

## 样板迁移与回退

实施前重新读取、备份样板 AGENTS.md、.agent/environment.local.json、invoke-environment.ps1 和 .agent/.gitignore。只处理此次试用创建的文件；若内容与已验证版本不同，保留差异并报告。

共用入口验证成功后，将样板绑定迁成 environment.json，停用工程私有脚本和旧配置，不留下两个可用入口。备份保存在工程 runs 之外的明确备份目录，并记录恢复步骤。旧运行结果原位保留。

全程保留样板原应用源码、IDE 配置和 Debug 产物；保留当前仓库其他未提交工作。不创建新工作树，不向远程发布或推送。可分发工具文档加入根工具索引；本机配置和构建结果不提交。

## 验收与完成定义

1. 检查脚本不连接硬件，正常绑定通过；路径缺失、版本冲突、未绑定、多配置不明确时给出可定位的非成功状态。
2. 样板使用共用包隔离全量构建通过，版本标记正确，新产物与日志完整，原工程文件不变。
3. 通过第二个既有 Haawking 工程验证脚本共用；不得把样板的芯片或配置硬编码到共用逻辑。第二工程具体版本由元数据与用户已有授权确定，存在歧义时再问。
4. 用户级入口与 Skill 安装后，新建以样板目录为工程的 Codex 聊天，只输入“编译这个工程，告诉我结果”，主动找到共用入口并返回本次产物。若只能由用户完成该新聊天测试，明确标注待用户验收，不声称已通过。
5. 报告各验收状态、所改文件、回退位置，以及剩余限制；只做与变更相关的检查。

## 审阅后的实施顺序

先形成实施计划，再依次完成共用包、样板迁移、入口安装、第二工程复用和新聊天验收。实施计划须明确每步输入输出、验证与回退。用户对本设计文档审阅通过后，才进入该阶段。
