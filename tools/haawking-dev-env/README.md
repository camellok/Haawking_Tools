# Haawking Dev Env

为个人维护一套共用 Haawking 工程环境入口。Codex 通过短指引和 Skill 找到工具；工程只保存必要的工具链选择，共用脚本负责检查与隔离构建。

## 适用范围

- Windows、PowerShell 7、Haawking IDE 的 Eclipse CDT managed executable 工程。
- 当前验证工具链：IDE 2.3.17Pre 自带 Java、LLVM/GCC 和 Make。其他版本仅可登记，未据此声明兼容。
- 已验证 HX2800137 EDE 的 DriverLib 工程成功构建；HX280025C EDD 的 ADC 工程验证了源码错误返回。详见下方验证记录。
- 首版仅离线识别、检查和构建，不启动 GDB、OpenOCD，不连接设备。不需要新增 Python、Node 或 CMake。

## 使用方法

### 1. 登记本机工具链

将 `examples/toolchains.example.json` 复制到 `.local/toolchains.local.json`，填写实际安装目录和内部版本标记。`.local` 不参与版本管理。`verification` 是记录项，不会自动提升兼容认证；检查仍逐项验证安装文件和版本。

```powershell
New-Item -ItemType Directory -Path ./.local -Force | Out-Null
if (Test-Path ./.local/toolchains.local.json) { throw '本机登记已存在，请编辑而非覆盖。' }
Copy-Item ./examples/toolchains.example.json ./.local/toolchains.local.json
```

登记 ID 可稳定为 `haawking-2.3.17`；IDE 移动时只改本机登记表。IDE 版本值读取安装目录的 `plugins/com.haawking.info/version.ini`。

### 2. 识别并选择工程环境

在工具目录运行（路径替换为实际工程）：

```powershell
./scripts/inspect-project.ps1 -ProjectRoot C:/work/my-project
./scripts/check-environment.ps1 -ProjectRoot C:/work/my-project `
    -Toolchain haawking-2.3.17 -Configuration Debug
```

历史 Makefile 的工具链引用只是线索。未绑定时需明确选择，脚本不自动使用最新版本。选定后，在工程 `.agent/environment.json` 保存：

```json
{
  "schemaVersion": 1,
  "toolchain": "haawking-2.3.17",
  "configuration": "Debug"
}
```

无需复制脚本、芯片信息或工具绝对路径。工程的版本控制忽略 `.agent/runs/`，保留需要共享的环境选择。显式命令参数不能越过已有冲突绑定。

### 3. 构建

```powershell
./scripts/build-project.ps1 -ProjectRoot C:/work/my-project
```

构建内部重新检查环境，不要求先调用另一个脚本。未绑定工程也可显式传 `-Toolchain` 和 `-Configuration`。`-RegistryPath` 可指定另一份本机登记表，`-TimeoutSeconds` 默认 180，`-OutputRoot` 可指定工程外输出目录。

脚本创建独立源码快照、Eclipse configuration 和 workspace，由原厂 CDT 重新生成 Makefile；原源码、IDE 配置和已有 Debug 产物保持原样。若简单 managed builder 路径残留旧工程名，只在快照内重新绑定并在 JSON 记录 `snapshotBuildPathRemaps`。

正常 stdout 为 JSON。成功退出 0；失败退出非 0。默认结果位于工程 `.agent/runs/<唯一目录>/`：

- `summary.json`：状态、输入是否变化、日志路径、诊断计数、产物路径和哈希。
- `input-sha256.json`：原始输入指纹；快照内路径重绑定单独记录。
- `stdout.log`、`stderr.log`：原厂完整输出，保留编译警告和 IDE 诊断。
- 工程快照内的构建目录：新 ELF、由工程选项声明的 HEX 和本后端 MAP。

脚本检查原厂退出状态、成功汇总、版本标记及 ELF32 RISC-V 文件头。警告计数是日志出现次数，可能包含重复诊断，不能等同于唯一问题数量。IDE manifest 诊断与源码错误分开统计。

### 4. 安装个人入口

```powershell
./scripts/install-entry.ps1
```

默认写入 `$CODEX_HOME/AGENTS.md` 与 `$CODEX_HOME/skills/haawking-dev-env/`；未设置 CODEX_HOME 时使用用户目录 `.codex`。可传 `-CodexHome`、`-SkillRoot` 改变位置。该操作不修改项目和全局 PATH。

安装器只管理 AGENTS.md 中带标记的短段落，保留其他指引；Skill 通过同目录 `installation.local.json` 定位共用包。修改前备份至工具 `.local/backups/`，返回 `backupManifest`。重复安装不重复追加；已有未受管理的同名 Skill 会明确拒绝覆盖。

安装文件已经更新不代表当前聊天已经加载。新开以工程目录为工作区的 Codex 聊天，仅输入“编译这个工程，告诉我结果”，检查是否主动发现、选对环境并返回新产物。此项需新聊天实测，不能用当前会话代替。

## 注意事项与限制

- 首版支持 `artifactName=${ProjName}`、简单配置名、标准配置输出目录，以及本后端默认工具命令。关联资源、重解析点、工程外绝对依赖、外部动态路径、自定义构建钩子和 pre/post 步骤未支持时会停止。
- 隔离 ELF 调试信息指向快照源码，不能直接视为原 IDE 下载调试产物；本工具不修改 `.launch`。不收集 `.launch` 文件，也不执行其中的命令。
- 安装脚本和构建脚本不会提升权限。受管理沙箱拒绝原厂子进程时，按当前环境的授权机制处理，不能据此修改执行策略或更换编译器。
- 源码包含的编译宏和普通构建日志仍可能含业务信息，输出默认留在本机，不自动上传或提交。
- 构建目录可能占用较多磁盘，不自动删除历史实验。手工清理时明确选择 `.agent/runs` 中已确认不再需要的单次目录，保留需要调试的快照和 ELF。
- 需要回退个人安装时，依据备份 manifest：原文件存在则从 backup 恢复，安装新增文件则仅删除 manifest 列出的文件；不要删除整个个人配置目录。

常见问题见 [排错说明](docs/troubleshooting.md)。

## 验证记录

2026-12-09，Windows / PowerShell 7.6.9，IDE 2.3.17Pre：

- HX2800137 EDE / DriverLib 中断工程：共用入口隔离全量构建通过，ELF/HEX/MAP 齐全，原始输入未变化；84 条警告出现记录、8 条 IDE manifest 诊断、0 条源码错误。
- HX280025C EDD / ADC ePWM 工程：进入原厂编译，返回 11 条源码错误（符号重名和寄存器成员不符），退出非 0；原始输入未变化。没有为通过测试修改该工程。
- 17 项合成工程夹具检查通过：选择缺失、冲突、版本不符、缺工具、关联/外部依赖、配置歧义、旧输出路径映射、自定义钩子拒绝；安装器保留用户指引、重复安装不变、损坏标记拒绝更新。
- 用户级短指引与 Skill 已安装，样板已迁为最小绑定，安装与迁移均有本机备份。Skill frontmatter 验证通过。
- 第二个成功构建案例尚未验证；ADC 案例只证明失败路径正常，不视为成功构建。新聊天自动发现待用户验收；无实板验证结论。

运行不依赖 IDE 的契约测试：

```powershell
./tests/check-contracts.ps1
```

## 来源与许可

本仓库自研 PowerShell 脚本与 Skill。构建依赖用户自行安装的原厂 IDE，不捆绑第三方编译器、Java、SDK 或客户工程；原工具链及工程内容遵循各自许可。
