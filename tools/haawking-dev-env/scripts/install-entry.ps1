#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$CodexHome = $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }),
    [string]$SkillRoot
)
. (Join-Path $PSScriptRoot 'internal/common.ps1')
$backupRoot = $null
$changes = [Collections.Generic.List[object]]::new()
function Set-HdeInstalledFile([string]$Path, [string]$Text) {
    $existing = if (Test-Path -LiteralPath $Path -PathType Leaf) { [IO.File]::ReadAllText($Path) } else { $null }
    if ($existing -ceq $Text) { return }
    $backup = $null
    if ($null -ne $existing) {
        $backup = Join-Path $backupRoot ([guid]::NewGuid().ToString('N') + '-' + (Split-Path -Leaf $Path))
        Copy-Item -LiteralPath $Path -Destination $backup
    }
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
    $changes.Add([ordered]@{path = $Path; backup = $backup; existed = ($null -ne $existing)})
}
try {
    if (-not $SkillRoot) { $SkillRoot = Join-Path $CodexHome 'skills' }
    $guidancePath = Join-Path $CodexHome 'AGENTS.md'
    $skillDir = Join-Path $SkillRoot 'haawking-dev-env'
    $backupRoot = Join-Path $script:PackageRoot ('.local/backups/install-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $null = New-Item -ItemType Directory -Path $backupRoot -Force
    $start = '<!-- haawking-dev-env:start -->'
    $end = '<!-- haawking-dev-env:end -->'
    $text = if (Test-Path -LiteralPath $guidancePath) { [IO.File]::ReadAllText($guidancePath) } else { '' }
    $starts = [regex]::Matches($text, [regex]::Escape($start)).Count
    $ends = [regex]::Matches($text, [regex]::Escape($end)).Count
    if ($starts -gt 1 -or $ends -gt 1 -or $starts -ne $ends -or ($starts -eq 1 -and $text.IndexOf($end) -lt $text.IndexOf($start))) { Stop-Hde 'InvalidGuidance' 'Managed guidance markers are ambiguous; no files updated.' }
    $block = @"
$start
Haawking 工程的环境识别、离线构建和构建排错使用 haawking-dev-env Skill；先读工程绑定，不静默切换工具链。Skill 未发现时，读取共用包入口：$script:PackageRoot/README.md。仅离线构建不启动硬件调试。
$end
"@
    if ($starts -eq 1) {
        $index = $text.IndexOf($start)
        $afterIndex = $text.IndexOf($end) + $end.Length
        $text = $text.Substring(0, $index) + $block.TrimEnd("`r", "`n") + $text.Substring($afterIndex)
    }
    else {
        $separator = if ($text.Length -gt 0 -and -not $text.EndsWith("`n")) { "`n`n" } elseif ($text.Length -gt 0) { "`n" } else { '' }
        $text += $separator + $block.TrimEnd("`r", "`n") + "`n"
    }
    $skillSource = Join-Path $script:PackageRoot 'skill/SKILL.md'
    $skillTarget = Join-Path $skillDir 'SKILL.md'
    if ((Test-Path -LiteralPath $skillDir) -and -not (Test-Path -LiteralPath (Join-Path $skillDir 'installation.local.json'))) { Stop-Hde 'ExistingSkill' 'An unmanaged skill directory already exists; refusing overwrite.' }
    Set-HdeInstalledFile $guidancePath $text
    Set-HdeInstalledFile $skillTarget ([IO.File]::ReadAllText($skillSource))
    $binding = ([ordered]@{schemaVersion = 1; environmentRoot = $script:PackageRoot} | ConvertTo-Json) + "`n"
    Set-HdeInstalledFile (Join-Path $skillDir 'installation.local.json') $binding
    $manifest = [ordered]@{status = 'EntryInstalled'; changes = @($changes.ToArray()); guidance = $guidancePath; skill = $skillDir; environmentRoot = $script:PackageRoot; newChatAcceptance = 'Pending'}
    Write-HdeJson $manifest (Join-Path $backupRoot 'manifest.json')
    $manifest['backupManifest'] = Join-Path $backupRoot 'manifest.json'
    Write-HdeJson $manifest
}
catch {
    # Restore only files this invocation actually changed, in reverse order.
    $rollbackErrors = @()
    for ($i = $changes.Count - 1; $i -ge 0; $i--) {
        $item = $changes[$i]
        try {
            if ($item.existed) { Copy-Item -LiteralPath $item.backup -Destination $item.path -Force }
            else { Remove-Item -LiteralPath $item.path -Force }
        }
        catch { $rollbackErrors += $item.path }
    }
    $failure = Get-HdeFailure $_
    $failure['rollbackErrors'] = $rollbackErrors
    Write-HdeJson $failure
    exit 1
}
