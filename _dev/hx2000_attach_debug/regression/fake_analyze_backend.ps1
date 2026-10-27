param([string]$Scenario)
$ErrorActionPreference='Stop'
while($null -ne ($line=[Console]::ReadLine())) {
    if($line -notmatch '^(\d+)(-.+)$'){throw 'Malformed MI command.'}
    $token=$Matches[1];$command=$Matches[2]
    if($command -match '^-file-symbol-file') {
        if($Scenario -eq 'crash'){exit 23}
        if($Scenario -eq 'stall'){
            while($true){[Console]::Out.WriteLine('~"still waiting\n"');[Console]::Error.WriteLine('repeated diagnostic');Start-Sleep -Milliseconds 100}
        }
    }
    if($command -eq '-gdb-exit'){
        if($Scenario -eq 'cleanup_failure'){[Console]::Out.WriteLine($token+'^error,msg="refused exit"');continue}
        [Console]::Out.WriteLine($token+'^exit');break
    }
    if($command -eq '-target-select core snapshot.core'){[Console]::Out.WriteLine($token+'^connected');continue}
    if($command -eq '-stack-list-frames 0 32'){[Console]::Out.WriteLine($token+'^done,stack=[frame={level="0",addr="0x006000a0"}]');continue}
    [Console]::Out.WriteLine($token+'^done')
}
