[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectPath,
    [Parameter(Mandatory)][string]$ElfPath,
    [string]$IdeRoot = 'D:\Haawking-IDE-2.3.17',
    [string]$GdbPath,
    [ValidateRange(1024, 65535)][int]$GdbPort = 3333,
    [string]$OutputRoot,
    [switch]$DumpRam,
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath $ProjectPath).Path
$elf = (Resolve-Path -LiteralPath $ElfPath).Path
if (-not $GdbPath) { $GdbPath = Join-Path $IdeRoot 'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe' }
$exe = (Resolve-Path -LiteralPath $GdbPath).Path
$profile = Import-PowerShellDataFile -LiteralPath (Join-Path $project 'config/attach_target.psd1')
if ($profile.StackLow -lt 0 -or $profile.StackHigh -le $profile.StackLow -or
    $profile.StackHigh -gt 0x100000000L -or $profile.MaxStackBytes -lt 4 -or
    $profile.MaxStackBytes -gt 65536 -or ($profile.MaxStackBytes % 4) -ne 0) {
    throw 'Invalid stack bounds or byte limit in chip profile.'
}
foreach ($region in $profile.RamRegions) {
    if ($region.Name -notmatch '^[a-zA-Z0-9_]+$' -or $region.Start -lt 0 -or
        $region.End -le $region.Start -or $region.End -gt 0x100000000L) { throw 'Invalid RAM region.' }
}
if (-not $OutputRoot) { $OutputRoot = Join-Path $project 'captures' }
$output = Join-Path ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)) ((Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$commands = @('set pagination off', 'set confirm on', 'set logging file crash_context.txt',
    'set logging overwrite off', 'set logging enabled on', "target remote 127.0.0.1:$GdbPort")
$commands += @(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'attach.gdb') |
    Where-Object { $_.Trim() -ne '' -and -not $_.TrimStart().StartsWith('#') })
$commands += @("set `$attach_stack_low = $($profile.StackLow)",
    "set `$attach_stack_high = $($profile.StackHigh)", "set `$attach_max_stack_bytes = $($profile.MaxStackBytes)",
    ('source ' + (Join-Path $PSScriptRoot 'stack_dump.gdb').Replace('\', '/')))
if ($DumpRam) {
    foreach ($region in $profile.RamRegions) {
        $commands += "dump binary memory $($region.Name).bin $($region.Start) $($region.End)"
    }
}
$commands += @('set logging enabled off', 'echo \nInspect read errors before marking any test PASS. No automatic disconnect.\n')
$nativeArgs = @('-nx', '-q', $elf)
foreach ($command in $commands) { $nativeArgs += @('-ex', $command) }
$manifest = [ordered]@{
    Chip = $profile.Chip; Project = $project; Elf = $elf
    ElfSha256 = (Get-FileHash -LiteralPath $elf -Algorithm SHA256).Hash
    Gdb = $exe; Endpoint = "127.0.0.1:$GdbPort"; CaptureDirectory = $output
    Timestamp = (Get-Date).ToString('o'); HardwareResult = 'UNKNOWN'; Commands = $commands
}
if ($PrepareOnly) { $manifest | ConvertTo-Json -Depth 6; return }
$manifest['GdbVersion'] = (& $exe --version 2>&1 | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Cannot query the selected GDB version.' }
$manifest['ElfArchive'] = 'firmware.elf'
if (Test-Path -LiteralPath $output) { throw "Capture directory already exists: $output" }
[System.IO.Directory]::CreateDirectory($output) | Out-Null
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $output 'capture_manifest.json') -Encoding UTF8
Copy-Item -LiteralPath (Join-Path $project 'config/attach_target.psd1') -Destination $output
Copy-Item -LiteralPath $elf -Destination (Join-Path $output 'firmware.elf')
foreach ($extension in @('.map', '.lst')) {
    $sibling = [System.IO.Path]::ChangeExtension($elf, $extension)
    if (Test-Path -LiteralPath $sibling) { Copy-Item -LiteralPath $sibling -Destination (Join-Path $output ('firmware' + $extension)) }
}
Write-Host "Capture directory: $output"
Write-Host 'The GDB session stays open after collection. Read errors are NOT a PASS.'
Push-Location -LiteralPath $output
try {
    & $exe @nativeArgs
    if ($LASTEXITCODE -ne 0) { throw "GDB exited with code $LASTEXITCODE; retain partial capture." }
}
finally { Pop-Location }
