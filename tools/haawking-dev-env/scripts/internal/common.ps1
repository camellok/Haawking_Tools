Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:PackageRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))

function Stop-Hde([string]$Code, [string]$Message, $Details = $null) {
    $e = [InvalidOperationException]::new($Message)
    $e.Data['HdeStatus'] = $Code
    if ($null -ne $Details) { $e.Data['HdeDetails'] = $Details }
    throw $e
}

function Read-HdeJson([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Stop-Hde 'MissingFile' "File not found: $Path" }
    try { $data = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable }
    catch { Stop-Hde 'InvalidConfiguration' "Invalid JSON: $Path" }
    if ($data -isnot [System.Collections.IDictionary] -or $data['schemaVersion'] -ne 1) {
        Stop-Hde 'InvalidConfiguration' "Expected schemaVersion 1 object: $Path"
    }
    return $data
}

function Read-HdeXml([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Stop-Hde 'MissingFile' "File not found: $Path" }
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = $null
    try {
        $reader = [Xml.XmlReader]::Create($Path, $settings)
        $xml = [Xml.XmlDocument]::new()
        $xml.XmlResolver = $null
        $xml.Load($reader)
        return ,$xml
    }
    catch { Stop-Hde 'InvalidProject' "Invalid or unsupported XML: $Path" }
    finally { if ($reader) { $reader.Dispose() } }
}

function Get-HdeProject([string]$ProjectRoot) {
    if (-not (Test-Path -LiteralPath $ProjectRoot -PathType Container)) { Stop-Hde 'MissingProject' "Directory not found: $ProjectRoot" }
    $root = (Resolve-Path -LiteralPath $ProjectRoot).Path.TrimEnd('\', '/')
    $px = Read-HdeXml (Join-Path $root '.project')
    $hx = Read-HdeXml (Join-Path $root '.haawking')
    $cx = Read-HdeXml (Join-Path $root '.cproject')
    $name = [string]$px.SelectSingleNode('/projectDescription/name').InnerText
    $deviceNode = $hx.SelectSingleNode('/haawking/device-macro')
    if (-not $deviceNode) { Stop-Hde 'InvalidProject' 'Missing device-macro in .haawking.' }
    $device = $deviceNode.InnerText.Trim()
    if ($name -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$') { Stop-Hde 'UnsupportedProject' 'Project name must be a plain file name without separators, spaces or regex characters.' }
    $configurations = @()
    foreach ($node in $cx.SelectNodes('//storageModule[@moduleId="cdtBuildSystem"]/configuration')) {
        $configurations += $node.GetAttribute('name')
    }
    $binding = $null
    $bindingPath = Join-Path $root '.agent/environment.json'
    if (Test-Path -LiteralPath $bindingPath) { $binding = Read-HdeJson $bindingPath }
    $linked = @($px.SelectNodes('/projectDescription/linkedResources/link') | ForEach-Object { $_.SelectSingleNode('name').InnerText })
    $candidates = @()
    # Generated files are hints only. Do not read .launch or print credential fields.
    foreach ($configuration in $configurations) {
        if ($configuration -notmatch '^[a-zA-Z0-9_-]+$') { continue }
        $make = Join-Path $root "$configuration/makefile"
        if (Test-Path -LiteralPath $make) {
            $content = Get-Content -LiteralPath $make -Raw
            $candidates += @([regex]::Matches($content, 'Haawking-IDE[-/]([0-9]+\.[0-9]+\.[0-9]+)') | ForEach-Object { 'haawking-' + $_.Groups[1].Value })
        }
    }
    return [ordered]@{
        status = 'ProjectInspected'; projectRoot = $root; projectName = $name
        device = $device; configurations = $configurations; linkedResources = $linked
        binding = $binding; toolchainHints = @($candidates | Sort-Object -Unique)
        hardwareAccess = $false
    }
}

function Resolve-HdeEnvironment([string]$ProjectRoot, [string]$RegistryPath, [string]$Toolchain, [string]$Configuration) {
    $info = Get-HdeProject $ProjectRoot
    if (-not $RegistryPath) { $RegistryPath = Join-Path $script:PackageRoot '.local/toolchains.local.json' }
    $registry = Read-HdeJson $RegistryPath
    if (-not $registry.Contains('toolchains') -or $registry.toolchains -isnot [System.Collections.IDictionary]) { Stop-Hde 'InvalidConfiguration' 'Registry must contain a toolchains object.' }
    $binding = $info.binding
    if ($binding) {
        if ($Toolchain -and $binding['toolchain'] -and $Toolchain -cne $binding['toolchain']) { Stop-Hde 'SelectionConflict' 'Explicit toolchain conflicts with project binding.' }
        if ($Configuration -and $binding['configuration'] -and $Configuration -cne $binding['configuration']) { Stop-Hde 'SelectionConflict' 'Explicit configuration conflicts with project binding.' }
        if (-not $Toolchain) { $Toolchain = [string]$binding['toolchain'] }
        if (-not $Configuration) { $Configuration = [string]$binding['configuration'] }
    }
    if (-not $Toolchain) { Stop-Hde 'NeedSelection' 'Select a toolchain explicitly or bind .agent/environment.json.' @{registeredToolchains = @($registry.toolchains.Keys); toolchainHints = $info.toolchainHints; configurations = $info.configurations} }
    if (-not $Configuration) {
        if ($info.configurations.Count -eq 1) { $Configuration = $info.configurations[0] }
        else { Stop-Hde 'NeedSelection' 'Select a build configuration.' @{configurations = $info.configurations} }
    }
    if ($Configuration -notmatch '^[a-zA-Z0-9_-]+$') { Stop-Hde 'UnsupportedProject' 'Configuration must be a simple directory name.' }
    if ($info.configurations -cnotcontains $Configuration) { Stop-Hde 'SelectionConflict' "Configuration not found: $Configuration" }
    if (-not $registry.toolchains.Contains($Toolchain)) { Stop-Hde 'UnknownToolchain' "Toolchain not registered: $Toolchain" }
    $tc = $registry.toolchains[$Toolchain]
    if ($tc -isnot [System.Collections.IDictionary] -or $tc['backend'] -cne 'cdt-headless') { Stop-Hde 'UnsupportedBackend' 'Expected cdt-headless backend.' }
    $ide = [string]$tc['ideRoot']
    if (-not [IO.Path]::IsPathFullyQualified($ide)) { Stop-Hde 'InvalidConfiguration' 'ideRoot must be absolute.' }
    if ($tc['ideVersion'] -notmatch '^V[0-9]+\.[0-9]+\.[0-9]+[a-zA-Z0-9_.]*$') { Stop-Hde 'InvalidConfiguration' 'Invalid expected IDE version.' }
    $ide = [IO.Path]::GetFullPath($ide).TrimEnd('\', '/')
    $compiler = Join-Path $ide 'haawking-tools/compiler'
    $required = @('jre/bin/java.exe', 'configuration/config.ini', 'configuration/org.eclipse.equinox.simpleconfigurator/bundles.info',
        'plugins/com.haawking.info/version.ini', 'haawking-tools/compiler/Haawking-RISCV-LLVM/bin/riscv32-haawking-elf-gcc.exe',
        'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-ld.exe', 'haawking-tools/compiler/bin/make.exe')
    foreach ($rel in $required) {
        $file = Join-Path $ide $rel
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Stop-Hde 'MissingTool' "Required tool file missing: $file" }
    }
    $versionFile = Get-Content -LiteralPath (Join-Path $ide 'plugins/com.haawking.info/version.ini') -Raw
    $versionMatch = [regex]::Match($versionFile, '(?m)^Haawking_IDE_Version=([^\r\n]+)')
    if (-not $versionMatch.Success -or $versionMatch.Groups[1].Value.Trim() -cne $tc.ideVersion) { Stop-Hde 'VersionMismatch' "Installation metadata does not match $($tc.ideVersion): $ide" }
    $launchers = @(Get-ChildItem -LiteralPath (Join-Path $ide 'plugins') -Filter 'org.eclipse.equinox.launcher_*.jar')
    if ($launchers.Count -ne 1) { Stop-Hde 'MissingTool' 'Expected exactly one Eclipse launcher JAR.' }
    if ($info.linkedResources.Count) { Stop-Hde 'UnsupportedProject' 'Linked resources require explicit snapshot support.' }
    $cx = Read-HdeXml (Join-Path $info.projectRoot '.cproject')
    $selected = @($cx.SelectNodes('//storageModule[@moduleId="cdtBuildSystem"]/configuration') | Where-Object { $_.GetAttribute('name') -ceq $Configuration })
    if ($selected.Count -ne 1) { Stop-Hde 'InvalidProject' 'Selected configuration is ambiguous.' }
    $node = $selected[0]
    if ($node.GetAttribute('buildArtefactType') -notmatch '\.exe$') { Stop-Hde 'UnsupportedProject' 'Only executable managed-build projects are supported.' }
    foreach ($step in @('prebuildStep', 'postbuildStep')) {
        if ($node.GetAttribute($step).Trim()) { Stop-Hde 'UnsupportedProject' "Custom $step requires explicit support." }
    }
    if ($node.GetAttribute('artifactName') -cne '${ProjName}') { Stop-Hde 'UnsupportedProject' 'Only artifactName=${ProjName} is currently supported.' }
    $pathRemaps = @()
    foreach ($builder in $node.SelectNodes('.//builder')) {
        if ($builder.GetAttribute('managedBuildOn') -cne 'true') { Stop-Hde 'UnsupportedProject' 'Expected managed build.' }
        $buildPath = $builder.GetAttribute('buildPath')
        $expectedBuildPath = '${workspace_loc:/' + $info.projectName + '}/' + $Configuration
        if ($buildPath -ne $expectedBuildPath) {
            $simpleLayout = '^\$\{workspace_loc:/[a-zA-Z0-9_.-]+\}/' + [regex]::Escape($Configuration) + '$'
            if ($buildPath -notmatch $simpleLayout) { Stop-Hde 'UnsupportedProject' "Unsupported build output layout: $buildPath" }
            $pathRemaps += [ordered]@{from = $buildPath; to = $expectedBuildPath}
        }
        if ($builder.GetAttribute('command').Trim()) { Stop-Hde 'UnsupportedProject' 'Custom builder command requires explicit support.' }
    }
    foreach ($attr in $node.SelectNodes('.//@value | .//@paths | .//@location | .//@buildPath')) {
        foreach ($m in [regex]::Matches($attr.Value, '(?<![a-zA-Z0-9_])[a-zA-Z]:[\\/][^";\r\n<>]*')) {
            $path = $m.Value.Trim()
            if (-not ($path.StartsWith($ide + '\', [StringComparison]::OrdinalIgnoreCase) -or $path.StartsWith($ide.Replace('\', '/') + '/', [StringComparison]::OrdinalIgnoreCase))) {
                Stop-Hde 'UnsupportedProject' 'Absolute external project paths require explicit snapshot support.'
            }
        }
        if ($attr.Value -match '(^|["\s])\\\\|\.\.[\\/]\.\.[\\/]|PARENT-[2-9]|\$\{env_var:|\$\{workspace_loc:' -and $attr.Name -ne 'buildPath') {
            Stop-Hde 'UnsupportedProject' 'External or dynamic source dependency requires explicit support.'
        }
    }
    if (Get-ChildItem -LiteralPath $info.projectRoot -File | Where-Object { $_.Name -in @('makefile.init', 'makefile.defs', 'makefile.targets') }) { Stop-Hde 'UnsupportedProject' 'Custom makefile hooks require explicit support.' }
    $defines = @($node.SelectNodes('.//option[contains(@superClass,".c.compiler.defs")]/listOptionValue') | ForEach-Object { $_.GetAttribute('value') })
    $chipDefines = @($defines | Where-Object { $_ -match '^(DSC|HXS320F)[0-9].*_' })
    $expectedDefine = $info.device -replace '^HXS320F', 'DSC'
    if ($chipDefines.Count -and $chipDefines -cnotcontains $expectedDefine) { Stop-Hde 'SelectionConflict' 'Chip macro in .cproject conflicts with .haawking.' }
    $extensions = @('elf')
    $hex = $node.SelectNodes('.//option[contains(@superClass,".addtools.createflash")]')
    if (@($hex | Where-Object { $_.GetAttribute('value') -ceq 'true' }).Count) { $extensions += 'hex' }
    # The vendor's managed executable linker always emits a map in this backend.
    $extensions += 'map'
    $info.status = 'EnvironmentReady'
    $info['configuration'] = $Configuration
    $info['toolchain'] = $Toolchain
    $info['ideRoot'] = $ide
    $info['ideVersion'] = $tc.ideVersion
    $info['verification'] = [string]$tc['verification']
    $info['launcher'] = $launchers[0].FullName
    $info['expectedArtifacts'] = $extensions
    $info['snapshotBuildPathRemaps'] = $pathRemaps
    return $info
}

function Get-HdeInputs($Info) {
    $exclude = @('.agent', '.git', '.metadata') + @($Info.configurations)
    $files = [Collections.Generic.List[string]]::new()
    $stack = [Collections.Generic.Stack[string]]::new()
    $stack.Push($Info.projectRoot)
    while ($stack.Count) {
        $dir = $stack.Pop()
        foreach ($entry in Get-ChildItem -LiteralPath $dir -Force) {
            if ($dir -eq $Info.projectRoot -and $entry.Name -in $exclude) { continue }
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { Stop-Hde 'UnsupportedProject' "Reparse point cannot be snapshotted: $($entry.FullName)" }
            if ($entry.PSIsContainer) { $stack.Push($entry.FullName) }
            elseif ($entry.Extension -ne '.launch') { $files.Add($entry.FullName.Substring($Info.projectRoot.Length + 1)) }
        }
    }
    return @($files | Sort-Object)
}

function Get-HdeFingerprint([string]$Root, [string[]]$Files) {
    $hashes = [ordered]@{}
    foreach ($relative in $Files) { $hashes[$relative] = (Get-FileHash -LiteralPath (Join-Path $Root $relative) -Algorithm SHA256).Hash }
    return $hashes
}

function Write-HdeJson($Object, [string]$Path) {
    $text = $Object | ConvertTo-Json -Depth 12
    if ($Path) { [IO.File]::WriteAllText($Path, $text + "`n", [Text.UTF8Encoding]::new($false)) }
    else { Write-Output $text }
}

function Get-HdeFailure($ErrorRecord) {
    $status = [string]$ErrorRecord.Exception.Data['HdeStatus']
    if (-not $status) { $status = 'Failed' }
    $failure = [ordered]@{ status = $status; error = $ErrorRecord.Exception.Message; hardwareAccess = $false }
    if ($ErrorRecord.Exception.Data.Contains('HdeDetails')) { $failure['details'] = $ErrorRecord.Exception.Data['HdeDetails'] }
    return $failure
}
