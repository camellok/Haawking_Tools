[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$tool = Join-Path $repo 'tools/hx2000_attach_debug'
$OutputRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
[IO.Directory]::CreateDirectory($OutputRoot) | Out-Null
$summary = @()
foreach ($chip in @('hx2800137', 'hx280025')) {
    $folder = Join-Path $tool ('configs/templates/' + $chip)
    $profile = Import-PowerShellDataFile -LiteralPath (Join-Path $folder 'capture.psd1')
    if ($profile.SchemaVersion -ne 1 -or $profile.Xlen -ne 32 -or $profile.GprCount -ne 32) { throw 'Unexpected profile schema.' }
    $end = 0L
    $bytes = 0L
    foreach ($region in $profile.RamRegions) {
        if ($region.Start -lt $end -or $region.End -le $region.Start -or $region.End -gt 0x1A000) { throw 'Invalid/overlapping region.' }
        if (($region.Start % 4) -ne 0 -or ($region.End % 4) -ne 0) { throw 'Unaligned region.' }
        $end = [long]$region.End
        $bytes += [long]$region.End - [long]$region.Start
    }
    $expected = if ($chip -eq 'hx280025') { 45056 } else { 32768 }
    if ($bytes -ne $expected -or $profile.Csrs.Count -ne 7) { throw 'Unexpected SRAM bytes/CSR list.' }
    $cfgPath = Join-Path $folder 'attach.cfg'
    $cfg = Get-Content -LiteralPath $cfgPath
    if (@($cfg | Where-Object { $_ -match '^\s*(init|halt|reset|program|flash\s+(erase|write|probe))\b' }).Count) { throw 'Active operation in config.' }
    foreach ($required in @('gdb_flash_program disable', 'gdb_memory_map disable', 'reset_config none')) {
        if ($cfg -notcontains $required) { throw "Missing $required" }
    }
    if (@($cfg | Where-Object { $_ -match '^flash bank ' }).Count -ne 2) { throw 'Missing vendor metadata.' }
    $summary += [pscustomobject]@{ Chip = $profile.Chip; TemplateId = $profile.TemplateId; RamBytes = $bytes;
        Csrs = $profile.Csrs.Count; NoActiveTargetCommands = $true; HardwareVerified = $false }
}
foreach ($project in @('hx2800137_attach_demo', 'hx280025_attach_demo')) {
    $folder = Join-Path $tool ('demos/' + $project)
    $xml = [xml](Get-Content -LiteralPath (Join-Path $folder '.project') -Raw)
    if ($xml.projectDescription.name -ne $project) { throw 'Project identifier mismatch.' }
    $null = [xml](Get-Content -LiteralPath (Join-Path $folder '.cproject') -Raw)
    $null = [xml](Get-Content -LiteralPath (Join-Path $folder ($project + '.launch')) -Raw)
}
$summary | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $OutputRoot 'foundation_result.json') -Encoding UTF8
$summary | ConvertTo-Json -Depth 4
