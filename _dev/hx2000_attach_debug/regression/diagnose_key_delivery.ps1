param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$env:HAAWKING_IDE_ROOT = 'D:\Haawking-IDE-2.3.17'
$module = Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -PassThru -Force
try {
    & $module {
        $script:HxOriginalMi = (Get-Command Invoke-HxMi).ScriptBlock
        $script:HxBatchedZones = @{}
        function script:Invoke-HxMi($Context, [string]$Command, [switch]$Cleanup) {
            if ($Command -match '^-interpreter-exec console "monitor mww 0x([0-9A-Fa-f]+) 0x([0-9A-Fa-f]{8})"$') {
                $address = [Convert]::ToInt64($Matches[1],16)
                $zone = @($Context.Configuration.Profile.Security.Zones | Where-Object { $address -ge ($_.Base+0x20) -and $address -le ($_.Base+0x2c) })[0]
                if (-not $script:HxBatchedZones.ContainsKey($zone.Name)) {
                    $script:HxBatchedZones[$zone.Name] = $true
                    $commands = @()
                    # Match the native debugger's cross-zone ordering: load both
                    # ZSB configurations, then both password latches, then write keys.
                    $blocks = @()
                    $metadata = $Context.Configuration.Profile.Security
                    foreach ($candidate in $metadata.Zones) {
                        $link = Read-HxSecurityWord $Context $candidate.Base
                        $zsb = [long]$candidate.OtpBase + 0x40
                        for ($bit=[int]$metadata.LinkTopBit; $bit -ge 0; $bit--) {
                            if (($link -band (1L -shl $bit)) -eq 0) { $zsb=[long]$candidate.OtpBase+($bit+$metadata.LinkBias)*$metadata.LinkStride; break }
                        }
                        $blocks += $zsb
                    }
                    foreach ($block in $blocks) { foreach ($offset in @(0,4,8,12)) { $commands += 'mdw 0x{0:X8} 1' -f ($block+$offset) } }
                    foreach ($block in $blocks) { foreach ($offset in @(16,20,24,28)) { $commands += 'mdw 0x{0:X8} 1' -f ($block+$offset) } }
                    for ($i=0; $i -lt 4; $i++) { $commands += 'mww 0x{0:X8} 0x{1}' -f ($zone.Base+0x20+4*$i),$Context.Configuration.Passwords[$zone.Name][$i] }
                    $reply = & $script:HxOriginalMi $Context ('-interpreter-exec console "monitor ' + ($commands -join '; ') + '"') -Cleanup:$Cleanup
                    if (-not $Context.Manifest.Security.Contains('KeyReadbackChecks')) { $Context.Manifest.Security.KeyReadbackChecks = New-Object 'System.Collections.Generic.List[object]' }
                    for ($i=0; $i -lt 4; $i++) {
                        $available=$false; $same=$false
                        try {
                            $value = Read-HxSecurityWord $Context ($zone.Base+0x20+4*$i)
                            $available=$true
                            $same = $value -eq [Convert]::ToInt64($Context.Configuration.Passwords[$zone.Name][$i],16)
                        } catch { }
                        $Context.Manifest.Security.KeyReadbackChecks.Add([ordered]@{Zone=$zone.Name;Key=('CSMKEY'+$i);ReadReturned=$available;EqualsConfiguredWord=$same})
                    }
                    $Context.Manifest.Security.KeyCommandMode='BothZoneLatchesThenFourWritesInOneMonitorRequest'
                    return $reply
                }
                return [pscustomobject]@{Success=$true;Class='done';Payload='';Console=''}
            }
            return & $script:HxOriginalMi $Context $Command -Cleanup:$Cleanup
        }
    }
    $result = Invoke-HxCapture -Config (Join-Path $repo 'tools/hx2000_attach_debug/configs/user/hx280025_board.cfg') -Output $Output
    $result | ConvertTo-Json
} finally { Remove-Module $module -Force }
