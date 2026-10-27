[CmdletBinding()]
param([Parameter(Mandatory)][string]$IdeRoot)
$ErrorActionPreference = 'Stop'
function Resolve-ProbeTools([string]$Root) {
    if ([string]::IsNullOrWhiteSpace($Root)) { throw 'HAAWKING_IDE_ROOT is required before any connection.' }
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { throw 'IDE directory does not exist.' }
    $items = @{
        OpenOcd = 'haawking-tools/openocd/bin/openocd.exe'
        Gdb = 'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe'
    }
    $result = @{}
    foreach ($key in $items.Keys) {
        $path = Join-Path $Root $items[$key]
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing $key executable." }
        $result[$key] = (Resolve-Path -LiteralPath $path).Path
    }
    return $result
}
$cases = @()
foreach ($entry in @(@{Name='empty'; Value=''}, @{Name='missing'; Value=(Join-Path $PSScriptRoot 'not_an_ide')})) {
    $rejected = $false
    try { $null = Resolve-ProbeTools $entry.Value } catch { $rejected = $true }
    if (-not $rejected) { throw ('Unexpected accepted invalid root: ' + $entry.Name) }
    $cases += $entry.Name + ': rejected without starting any process'
}
$tools = Resolve-ProbeTools $IdeRoot
[pscustomobject]@{ Pass=$true; InvalidCases=$cases; Tools=$tools; ProcessesStarted=0 } | ConvertTo-Json -Depth 4
