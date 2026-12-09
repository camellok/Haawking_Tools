# Haawking Dev Env

供 Codex 和开发者共用的 Haawking 开发环境工具，用于识别工程、检查工具链和离线编译。本机维护一份工具链登记表，各工程只保存版本与构建配置的选择。

支持 Windows、PowerShell 7 和 Haawking IDE 的 Eclipse CDT 托管构建工程。当前已验证 IDE 2.3.17Pre；工具调用其自带 Java、编译器和 Make，不连接板卡。

## 快速开始

### 安装

在 `tools/haawking-dev-env` 目录打开 PowerShell 7，复制本机配置：

```powershell
New-Item -ItemType Directory -Path ./.local -Force | Out-Null
if (Test-Path ./.local/toolchains.local.json) { throw '本机登记已存在，请编辑而非覆盖。' }
Copy-Item ./examples/toolchains.example.json ./.local/toolchains.local.json
```

编辑 `.local/toolchains.local.json`，填写 IDE 安装路径和版本。版本取自安装目录的 `plugins/com.haawking.info/version.ini`。本机配置不提交到 Git。

安装 Codex 入口：

```powershell
./scripts/install-entry.ps1
```

默认更新 `$CODEX_HOME/AGENTS.md` 并安装 `$CODEX_HOME/skills/haawking-dev-env/`；未设置 CODEX_HOME 时使用用户目录 `.codex`。安装器保留其他指引，修改前备份到 `.local/backups/`，重复安装不重复追加。

### 日常使用

在 Codex 中打开工程目录，新建聊天，直接提出任务，例如“编译这个工程，告诉我结果”或“检查开发环境，暂时不编译”。首次使用新工程时，确认 IDE 版本和构建配置，将选择保存为工程的 `.agent/environment.json`：

```json
{
  "schemaVersion": 1,
  "toolchain": "haawking-2.3.17",
  "configuration": "Debug"
}
```

工程无需复制脚本。后续构建读取这份绑定，内部先检查环境。新聊天是否能主动找到入口，需在安装后实际验收。

也可在工具目录手动构建，替换为实际工程路径：

```powershell
./scripts/build-project.ps1 -ProjectRoot C:/work/my-project
```

结果保存在工程 `.agent/runs/<唯一目录>/`，包括 `summary.json`、完整日志、源码快照和新产物。原源码、IDE 配置与原 `Debug` 目录保持不变。工程应忽略 `.agent/runs/`，保留需要共享的环境绑定。

隔离 ELF 的源码路径指向快照；下载和实板调试仍使用 Haawking IDE。当前不支持的关联资源、外部依赖或自定义构建步骤会明确报错。详细处理见 [排错说明](docs/troubleshooting.md)。

## 目录结构

```text
haawking-dev-env/
├─ scripts/
│  ├─ inspect-project.ps1       读取工程信息
│  ├─ check-environment.ps1     检查工具链与工程配置
│  ├─ build-project.ps1         隔离构建并返回结果
│  ├─ install-entry.ps1         安装 Codex 指引和 Skill
│  └─ internal/common.ps1       共用函数
├─ skill/SKILL.md               Agent 使用说明
├─ examples/                   配置示例
├─ docs/troubleshooting.md      排错说明
├─ tests/check-contracts.ps1    契约测试
└─ .local/                     本机登记和安装备份，不提交
```

## 验证与来源

2026-12-09：HX2800137 EDE 中断工程构建通过；HX280025C EDD ADC 工程验证了真实源码错误返回；17 项契约测试通过。新聊天自动发现待验收，其他 IDE 版本未验证。

脚本与 Skill 为本仓库自研，不捆绑原厂工具链、SDK 或客户工程；相关文件遵循各自许可。
