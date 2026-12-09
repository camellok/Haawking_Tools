# 构建与入口排错

按返回 JSON 的 status 处理，先看具体 error；不反复扫描整盘。

| 状态 | 处理 |
| --- | --- |
| NeedSelection | 读取候选和工程配置，取得明确工具链/配置选择，保存最小绑定。历史输出不等于正式绑定。 |
| MissingFile / MissingTool | 核对本机登记路径及安装完整性，保留具体缺失文件，不改用 PATH 中其他版本。 |
| SelectionConflict | 对照工程绑定、.haawking 与 .cproject 的芯片宏，报告冲突，不能覆盖绑定继续。 |
| VersionMismatch | 检查安装 version.ini 和登记版本；若生成版本标记不符，保留日志并检查 JVM 属性，不修改 Makefile。 |
| UnsupportedProject | 关联资源、自定义命令或外部依赖需单独支持；不要复制不完整输入后宣称成功。 |
| BuildFailed | 查看本次 stderr/stdout 中实际源码和链接错误。IDE manifest 错误单列，不能把它们当作源码错误，也不能忽略真实编译错误。 |
| BuildTimedOut / CleanupFailed | 保留运行目录和清理结果。确认是否本机子进程限制或工具链启动异常，不终止其他 IDE/调试器。 |
| InputsChanged | 构建期间原输入变化，本次结果属于旧快照；待编辑结束后重新构建。 |
| InvalidGuidance / ExistingSkill | 检查入口标记或同名技能归属，保留用户内容，不通过删除整个目录解决。 |

## 无界面构建的两个已知细节

原厂 UI 启动会设置 `Haawking_IDE_Version`；纯 headless 可能回退到旧链接标记。共用入口显式传入版本并检查生成结果。

工程移动或更名后，旧 Debug/makefile 及 builder 的 workspace 路径可能残留旧位置。不要直接运行旧 Makefile。共用构建重新生成；简单同配置 builder 路径在快照内重绑，并记录修改；复杂布局明确拒绝。

## Agent 未主动发现

确认当前客户端实际加载的个人指引和 Skill 位置，检查 Skill 的 installation.local.json 是否指向仍存在的共用包。然后在新聊天验收，不把当前上下文中已知路径当作自动发现证据。入口为指令引导，不是强制执行钩子。
