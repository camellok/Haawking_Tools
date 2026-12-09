#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectRoot,
    [string]$RegistryPath, [string]$Toolchain, [string]$Configuration,
    [string]$OutputRoot,
    [ValidateRange(1, 3600)][int]$TimeoutSeconds = 180
)
. (Join-Path $PSScriptRoot 'internal/common.ps1')
$result = [ordered]@{ status = 'BuildFailed'; hardwareAccess = $false }
$run = $null
$before = $null
$process = $null
$oldPath = $env:PATH
try {
    $info = Resolve-HdeEnvironment $ProjectRoot $RegistryPath $Toolchain $Configuration
    $files = @(Get-HdeInputs $info)
    $before = Get-HdeFingerprint $info.projectRoot $files
    if (-not $OutputRoot) { $OutputRoot = Join-Path $info.projectRoot '.agent/runs' }
    $output = [IO.Path]::GetFullPath($OutputRoot)
    $projectPrefix = $info.projectRoot + [IO.Path]::DirectorySeparatorChar
    $agentPrefix = [IO.Path]::GetFullPath((Join-Path $info.projectRoot '.agent')) + [IO.Path]::DirectorySeparatorChar
    if ($output -eq $info.projectRoot -or ($output.StartsWith($projectPrefix, [StringComparison]::OrdinalIgnoreCase) -and -not $output.StartsWith($agentPrefix, [StringComparison]::OrdinalIgnoreCase))) {
        Stop-Hde 'InvalidOutputPath' 'Output inside the source project must be below .agent/.'
    }
    # Refuse existing reparse points in output ancestors before creating files.
    $ancestor = $output
    while ($ancestor) {
        if (Test-Path -LiteralPath $ancestor) {
            if ((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { Stop-Hde 'InvalidOutputPath' 'Output ancestors cannot be reparse points.' }
        }
        $ancestor = Split-Path -Parent $ancestor
    }
    $run = Join-Path $output ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $snapshot = Join-Path $run $info.projectName
    $null = New-Item -ItemType Directory -Path $snapshot -Force
    $result['projectRoot'] = $info.projectRoot
    $result['projectName'] = $info.projectName
    $result['device'] = $info.device
    $result['configuration'] = $info.configuration
    $result['toolchain'] = $info.toolchain
    $result['ideRoot'] = $info.ideRoot
    $result['ideVersion'] = $info.ideVersion
    $result['runDirectory'] = $run
    $result['sourceSnapshot'] = $snapshot
    foreach ($relative in $files) {
        $destination = Join-Path $snapshot $relative
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force
        Copy-Item -LiteralPath (Join-Path $info.projectRoot $relative) -Destination $destination
        if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -cne $before[$relative]) { Stop-Hde 'InputsChanged' 'Source changed while copying the snapshot.' }
    }
    Write-HdeJson $before (Join-Path $run 'input-sha256.json')
    # A renamed project's managed builder can still name its former workspace
    # project. Rebind only that simple output path inside the isolated copy.
    $result['snapshotBuildPathRemaps'] = $info.snapshotBuildPathRemaps
    if ($info.snapshotBuildPathRemaps.Count) {
        $copyPath = Join-Path $snapshot '.cproject'
        $copyXml = Read-HdeXml $copyPath
        foreach ($configurationNode in $copyXml.SelectNodes('//storageModule[@moduleId="cdtBuildSystem"]/configuration')) {
            if ($configurationNode.GetAttribute('name') -ceq $info.configuration) {
                foreach ($builder in $configurationNode.SelectNodes('.//builder')) {
                    $builder.SetAttribute('buildPath', ('${workspace_loc:/' + $info.projectName + '}/' + $info.configuration))
                }
            }
        }
        $copyXml.Save($copyPath)
    }
    $eclipseConfig = Join-Path $run 'eclipse-configuration'
    $null = New-Item -ItemType Directory -Path $eclipseConfig
    Copy-Item -LiteralPath (Join-Path $info.ideRoot 'configuration/config.ini') -Destination $eclipseConfig
    Copy-Item -LiteralPath (Join-Path $info.ideRoot 'configuration/org.eclipse.equinox.simpleconfigurator') -Destination $eclipseConfig -Recurse
    $stdout = Join-Path $run 'stdout.log'
    $stderr = Join-Path $run 'stderr.log'
    $result['stdout'] = $stdout
    $result['stderr'] = $stderr
    $compilerRoot = Join-Path $info.ideRoot 'haawking-tools/compiler'
    $env:PATH = (@((Join-Path $compilerRoot 'Haawking-RISCV-LLVM/bin'),
        (Join-Path $compilerRoot 'haawking-elf-gcc/bin'), (Join-Path $compilerRoot 'bin')) -join ';') + ';' + $oldPath
    # GUI startup sets this property; headless otherwise falls back to 2_1_0.
    $arguments = @(('-DHaawking_IDE_Version=' + $info.ideVersion), '-jar', $info.launcher,
        '-install', $info.ideRoot, '-configuration', $eclipseConfig, '-nosplash',
        '-application', 'org.eclipse.cdt.managedbuilder.core.headlessbuild',
        '-data', (Join-Path $run 'workspace'), '-import', $snapshot,
        '-build', ($info.projectName + '/' + $info.configuration), '-no-indexer')
    $argumentLine = ($arguments | ForEach-Object {
        if ($_ -match '["\r\n]') { Stop-Hde 'InvalidArgument' 'A launch argument contains quotes or newlines.' }
        '"' + $_ + '"'
    }) -join ' '
    $java = Join-Path $info.ideRoot 'jre/bin/java.exe'
    $process = Start-Process -FilePath $java -ArgumentList $argumentLine -WorkingDirectory $info.ideRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $result['processId'] = $process.Id
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        $process.Kill($true)
        $result['cleanupCompleted'] = $process.WaitForExit(5000)
        Stop-Hde 'BuildTimedOut' "Build exceeded $TimeoutSeconds seconds; terminated this build process tree."
    }
    $process.WaitForExit()
    $result['exitCode'] = $process.ExitCode
    $logText = [IO.File]::ReadAllText($stdout) + "`n" + [IO.File]::ReadAllText($stderr)
    $result['warningOccurrences'] = [regex]::Matches($logText, '(?im)^.*\bwarning:').Count
    $result['ideManifestDiagnosticOccurrences'] = [regex]::Matches($logText, '(?im)^Managed Build system manifest file error:').Count
    $result['errorOccurrences'] = [regex]::Matches($logText, '(?im)^(?!Managed Build system manifest file error:).*\b(?:fatal error|error):').Count
    if ($process.ExitCode -ne 0 -or $result.errorOccurrences -gt 0 -or $logText -notmatch 'Build Finished\.\s+0 errors') {
        Stop-Hde 'BuildFailed' 'Native build failed or no successful CDT summary was found; see logs.'
    }
    $buildDir = Join-Path $snapshot $info.configuration
    $generatedMake = Get-Content -LiteralPath (Join-Path $buildDir 'makefile') -Raw
    $symbol = 'IDE_VERSION_' + $info.ideVersion.TrimStart('V').Replace('.', '_')
    if (-not $generatedMake.Contains($symbol + '=0')) { Stop-Hde 'VersionMismatch' "Generated linker symbol does not match $symbol." }
    $result['generatedIdeVersionSymbol'] = $symbol
    $artifacts = @()
    foreach ($extension in $info.expectedArtifacts) {
        $file = Join-Path $buildDir ($info.projectName + '.' + $extension)
        if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Item -LiteralPath $file).Length -eq 0) { Stop-Hde 'MissingArtifact' "Fresh nonempty artifact not found: $file" }
        $artifacts += [ordered]@{path = $file; bytes = (Get-Item -LiteralPath $file).Length; sha256 = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash}
    }
    $elf = [IO.File]::ReadAllBytes((Join-Path $buildDir ($info.projectName + '.elf')))
    if ($elf.Length -lt 52 -or $elf[0] -ne 0x7f -or $elf[1] -ne 69 -or $elf[2] -ne 76 -or $elf[3] -ne 70 -or $elf[4] -ne 1 -or $elf[5] -ne 1 -or [BitConverter]::ToUInt16($elf, 18) -ne 243) { Stop-Hde 'InvalidArtifact' 'Expected an ELF32 little-endian RISC-V executable.' }
    $result['artifacts'] = $artifacts
    $result.status = 'BuildSucceeded'
}
catch {
    $failure = Get-HdeFailure $_
    $result.status = $failure.status
    $result['error'] = $failure.error
}
finally {
    $env:PATH = $oldPath
    if ($process) {
        try {
            if (-not $process.HasExited) { $process.Kill($true); $result['cleanupCompleted'] = $process.WaitForExit(5000) }
        }
        catch { $result.status = 'CleanupFailed'; $result['cleanupError'] = $_.Exception.Message }
        $process.Dispose()
    }
    if ($before) {
        try {
            $after = Get-HdeFingerprint $info.projectRoot @(Get-HdeInputs $info)
            $changed = @($before.Keys | Where-Object { -not $after.Contains($_) -or $after[$_] -cne $before[$_] })
            $changed += @($after.Keys | Where-Object { -not $before.Contains($_) })
            $result['originalInputChangedFiles'] = $changed
            if ($changed.Count) { $result.status = 'InputsChanged'; $result['error'] = 'Original inputs changed; this run does not represent the current source state.' }
        }
        catch { $result.status = 'InputsChanged'; $result['error'] = 'Could not verify original inputs after build.' }
    }
    if ($run -and (Test-Path -LiteralPath $run)) { Write-HdeJson $result (Join-Path $run 'summary.json') }
}
Write-HdeJson $result
if ($result.status -ne 'BuildSucceeded') { exit 1 }
