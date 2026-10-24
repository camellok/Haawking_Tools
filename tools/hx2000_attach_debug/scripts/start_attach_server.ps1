[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectPath,
    [string]$IdeRoot = 'D:\Haawking-IDE-2.3.17',
    [string]$OpenOcdPath,
    [ValidateSet('jtag', 'cjtag')][string]$Transport = 'jtag',
    [ValidateRange(1, 5000)][int]$SpeedKHz = 1000,
    [ValidateRange(1024, 65535)][int]$GdbPort = 3333,
    [ValidateRange(0, 3)][int]$DebugLevel = 2,
    [Parameter(Mandatory)][string]$LogPath,
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath $ProjectPath).Path
$profile = Import-PowerShellDataFile -LiteralPath (Join-Path $project 'config/attach_target.psd1')
$config = (Resolve-Path -LiteralPath (Join-Path $project $profile.OpenOcdConfig)).Path
if (-not $OpenOcdPath) { $OpenOcdPath = Join-Path $IdeRoot 'haawking-tools/openocd/bin/openocd.exe' }
$exe = (Resolve-Path -LiteralPath $OpenOcdPath).Path
$log = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LogPath)
if (Test-Path -LiteralPath $log) { throw "Refusing to overwrite: $log" }
# Vendor OpenOCD uses Tcl/Cygwin: backslashes in log_output paths are escapes.
$openOcdConfig = $config.Replace('\', '/')
$openOcdLog = $log.Replace('\', '/')
$nativeArgs = @('-l', $openOcdLog, '-c', "debug_level $DebugLevel", '-c', "set ATTACH_TRANSPORT $Transport", '-c', "set ATTACH_SPEED_KHZ $SpeedKHz",
    '-f', $openOcdConfig, '-c', "gdb_port $GdbPort", '-c', 'init')
if ($PrepareOnly) {
    [pscustomobject]@{ Executable = $exe; Arguments = $nativeArgs; Chip = $profile.Chip } | ConvertTo-Json -Depth 4
    return
}
[System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($log)) | Out-Null
Write-Host 'ATTACH ONLY: external power required. Keep this server running while collecting.'
& $exe @nativeArgs
$exitCode = $LASTEXITCODE
if ($exitCode -ne 0) {
    $exitHex = '0x{0:X8}' -f ([long]$exitCode -band 0xFFFFFFFFL)
    $detail = if ($exitHex -eq '0xC0000005') { ' Native access violation; inspect the final debug log lines before retrying on a live target.' } else { '' }
    throw "OpenOCD exited with code $exitCode ($exitHex). Inspect $log.$detail"
}
