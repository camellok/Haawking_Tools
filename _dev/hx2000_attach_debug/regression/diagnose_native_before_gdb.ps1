param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$env:HAAWKING_IDE_ROOT='D:\Haawking-IDE-2.3.17'
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -PassThru -Force
try {
    & $module {
        $script:HxOriginalStart=(Get-Command Start-HxManagedProcess).ScriptBlock
        function script:Start-HxManagedProcess($Context,[string]$Kind,[string]$FileName,[string[]]$Arguments) {
            if($Kind -eq 'Gdb') {
                $results=New-Object 'System.Collections.Generic.List[object]'
                foreach($command in @('reg pc force','reg sp force','reg mstatus force','mdw 0x00600000 8','mdw 0x007AF014 1','mdw 0x00038300 1','riscv dmi_read 0x11')) {
                    $reply=Invoke-HxMonitor $Context $command
                    $results.Add([ordered]@{Command=$command;Success=$reply.Success;Reply=$reply.Console})
                }
                Write-HxJson (Join-Path $Context.Output 'native_before_gdb.json') $results.ToArray()
            }
            return & $script:HxOriginalStart $Context $Kind $FileName $Arguments
        }
    }
    Invoke-HxCapture -Config (Join-Path $repo 'tools/hx2000_attach_debug/configs/user/hx280025_board.cfg') -Output $Output | ConvertTo-Json
} finally {Remove-Module $module}
