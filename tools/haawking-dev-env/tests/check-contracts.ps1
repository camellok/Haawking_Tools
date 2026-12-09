#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$package = Split-Path -Parent $PSScriptRoot
$run = Join-Path $PSScriptRoot ('.runs/' + [guid]::NewGuid().ToString('N'))
$project = Join-Path $run 'fixture'
$ide = Join-Path $run 'fake-ide'
$null = New-Item -ItemType Directory -Path $project -Force
$pwsh = (Get-Process -Id $PID).Path
$checks = 0
function Invoke-Check([string]$Script, [string[]]$Arguments, [string]$Expected) {
    $raw = & $pwsh -NoProfile -File (Join-Path $package "scripts/$Script") @Arguments
    $code = $LASTEXITCODE
    $value = ($raw -join "`n") | ConvertFrom-Json -AsHashtable
    if ($value.status -cne $Expected) { throw "Expected $Expected, got $($value.status): $($value.error)" }
    if ($Expected -in @('EnvironmentReady', 'ProjectInspected', 'EntryInstalled') -and $code -ne 0) { throw 'Successful status with nonzero exit.' }
    if ($Expected -notin @('EnvironmentReady', 'ProjectInspected', 'EntryInstalled') -and $code -eq 0) { throw 'Failure status with zero exit.' }
    $script:checks++
    return $value
}
function Save-Text([string]$Path, [string]$Text) {
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force
    [IO.File]::WriteAllText($Path, $Text)
}
$baseXml = @'
<cproject><storageModule moduleId="cdtBuildSystem"><configuration name="Debug" artifactName="${ProjName}" buildArtefactType="org.eclipse.cdt.build.core.buildArtefactType.exe"><folderInfo><toolChain><builder managedBuildOn="true" buildPath="${workspace_loc:/fixture}/Debug"/><option superClass="example.c.compiler.defs"><listOptionValue value="DSC2800137_EDE"/></option></toolChain></folderInfo></configuration></storageModule></cproject>
'@
Save-Text (Join-Path $project '.project') '<projectDescription><name>fixture</name></projectDescription>'
Save-Text (Join-Path $project '.haawking') '<haawking><device-macro>HXS320F2800137_EDE</device-macro></haawking>'
Save-Text (Join-Path $project '.cproject') $baseXml
$required = @('jre/bin/java.exe','configuration/config.ini','configuration/org.eclipse.equinox.simpleconfigurator/bundles.info',
    'plugins/org.eclipse.equinox.launcher_fixture.jar','haawking-tools/compiler/Haawking-RISCV-LLVM/bin/riscv32-haawking-elf-gcc.exe',
    'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-ld.exe','haawking-tools/compiler/bin/make.exe')
foreach ($rel in $required) { Save-Text (Join-Path $ide $rel) '' }
Save-Text (Join-Path $ide 'plugins/com.haawking.info/version.ini') "Haawking_IDE_Version=V2.3.17Pre`n"
$registry = Join-Path $run 'registry.json'
@{schemaVersion=1;toolchains=@{fixture=@{ideRoot=$ide;ideVersion='V2.3.17Pre';backend='cdt-headless';verification='unverified'}}} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $registry
$argsBase = @('-ProjectRoot', $project, '-RegistryPath', $registry)
$null = Invoke-Check 'inspect-project.ps1' @('-ProjectRoot',$project) 'ProjectInspected'
$null = Invoke-Check 'check-environment.ps1' $argsBase 'NeedSelection'
$selected = $argsBase + @('-Toolchain','fixture','-Configuration','Debug')
$null = Invoke-Check 'check-environment.ps1' $selected 'EnvironmentReady'
Save-Text (Join-Path $ide 'plugins/com.haawking.info/version.ini') 'Haawking_IDE_Version=V9.9.9'
$null = Invoke-Check 'check-environment.ps1' $selected 'VersionMismatch'
Save-Text (Join-Path $ide 'plugins/com.haawking.info/version.ini') 'Haawking_IDE_Version=V2.3.17Pre'
Save-Text (Join-Path $project '.cproject') ($baseXml.Replace('<folderInfo>', '<folderInfo>').Replace('name="Debug" artifactName=', 'name="Debug" prebuildStep="echo custom" artifactName='))
$null = Invoke-Check 'check-environment.ps1' $selected 'UnsupportedProject'
Save-Text (Join-Path $project '.cproject') ($baseXml.Replace('DSC2800137_EDE','DSC280025C_EDD'))
$null = Invoke-Check 'check-environment.ps1' $selected 'SelectionConflict'
Save-Text (Join-Path $project '.cproject') ($baseXml.Replace('workspace_loc:/fixture','workspace_loc:/former_name'))
$remapped = Invoke-Check 'check-environment.ps1' $selected 'EnvironmentReady'
if ($remapped.snapshotBuildPathRemaps.Count -ne 1) { throw 'Missing snapshot-only path remap.' }
Save-Text (Join-Path $project '.cproject') $baseXml
Save-Text (Join-Path $project '.project') '<projectDescription><name>fixture</name><linkedResources><link><name>outside</name><type>2</type><location>../outside</location></link></linkedResources></projectDescription>'
$null = Invoke-Check 'check-environment.ps1' $selected 'UnsupportedProject'
Save-Text (Join-Path $project '.project') '<projectDescription><name>fixture</name></projectDescription>'
Save-Text (Join-Path $project '.cproject') ($baseXml.Replace('</toolChain>', '<option value="C:/outside/header"/></toolChain>'))
$null = Invoke-Check 'check-environment.ps1' $selected 'UnsupportedProject'
Save-Text (Join-Path $project '.cproject') ($baseXml.Replace('</storageModule>', '<configuration name="Release"/></storageModule>'))
$null = Invoke-Check 'check-environment.ps1' ($argsBase + @('-Toolchain','fixture')) 'NeedSelection'
Save-Text (Join-Path $project '.cproject') $baseXml
Save-Text (Join-Path $project 'makefile.init') 'custom'
$null = Invoke-Check 'check-environment.ps1' $selected 'UnsupportedProject'
Remove-Item -LiteralPath (Join-Path $project 'makefile.init')
Save-Text (Join-Path $project '.agent/environment.json') '{"schemaVersion":1,"toolchain":"fixture","configuration":"Debug"}'
$null = Invoke-Check 'check-environment.ps1' $argsBase 'EnvironmentReady'
$null = Invoke-Check 'check-environment.ps1' ($argsBase + @('-Toolchain','other')) 'SelectionConflict'
Remove-Item -LiteralPath (Join-Path $ide 'haawking-tools/compiler/bin/make.exe')
$null = Invoke-Check 'check-environment.ps1' $argsBase 'MissingTool'
$codex = Join-Path $run 'codex'
Save-Text (Join-Path $codex 'AGENTS.md') "Existing personal guidance.`n"
$first = Invoke-Check 'install-entry.ps1' @('-CodexHome',$codex) 'EntryInstalled'
$firstText = [IO.File]::ReadAllText((Join-Path $codex 'AGENTS.md'))
if (-not $firstText.StartsWith("Existing personal guidance.`n")) { throw 'Existing guidance was changed.' }
$second = Invoke-Check 'install-entry.ps1' @('-CodexHome',$codex) 'EntryInstalled'
if ($second.changes.Count -ne 0 -or [IO.File]::ReadAllText((Join-Path $codex 'AGENTS.md')) -cne $firstText) { throw 'Installation is not idempotent.' }
Save-Text (Join-Path $codex 'AGENTS.md') '<!-- haawking-dev-env:start -->broken'
$null = Invoke-Check 'install-entry.ps1' @('-CodexHome',$codex) 'InvalidGuidance'
if ([IO.File]::ReadAllText((Join-Path $codex 'AGENTS.md')) -cne '<!-- haawking-dev-env:start -->broken') { throw 'Malformed guidance was overwritten.' }
[ordered]@{status='Passed';checks=$checks;runDirectory=$run} | ConvertTo-Json
exit 0
