[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectPath,
    [string]$IdeRoot = 'D:\Haawking-IDE-2.3.17',
    [string]$OpenOcdPath,
    [ValidateSet('jtag', 'cjtag')][string]$Transport = 'jtag',
    [ValidateRange(1, 5000)][int]$SpeedKHz = 1000,
    [ValidateRange(1024, 65535)][int]$GdbPort = 3333,
    [Parameter(Mandatory)][string]$LogPath,
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath $ProjectPath).Path
$profile = Import-PowerShellDataFile -LiteralPath (Join-Path $project 'config/attach_target.psd1')
$config = (Resolve-Path -LiteralPath (Join-Path $project $profile.OpenOcdConfig)).Path
if (-not $OpenOcdPath) { $OpenOcdPath = Join-Path $IdeRoot 'haawking-tools/openocd/bin/openocd.exe' }
$exe = (Resolve-Path -LiteralPath $OpenOcdPath).Path
$log = [System.IO.Path]::GetFullPath($LogPath)
if (Test-Path -LiteralPath $log) { throw "Refusing to overwrite: $log" }
$nativeArgs = @('-c', "set ATTACH_TRANSPORT $Transport", '-c', "set ATTACH_SPEED_KHZ $SpeedKHz",
    '-f', $config, '-c', "gdb_port $GdbPort", '-l', $log, '-c', 'init')
if ($PrepareOnly) {
    [pscustomobject]@{ Executable = $exe; Arguments = $nativeArgs; Chip = $profile.Chip } | ConvertTo-Json -Depth 4
    return
}
[System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($log)) | Out-Null
Write-Host 'ATTACH ONLY: external power required. Keep this server running while collecting.'
& $exe @nativeArgs
if ($LASTEXITCODE -ne 0) { throw "OpenOCD exited with code $LASTEXITCODE. Inspect $log" }
