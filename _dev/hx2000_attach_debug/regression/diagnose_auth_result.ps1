[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use a new diagnostic output.'}
$null=New-Item -ItemType Directory -Path (Join-Path $OutputRoot 'logs')
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -Force -PassThru
try {
    $result=& $module {
        param($Output,$Ide)
        $ports=Get-HxPorts
        $context=[pscustomobject]@{Output=$Output;Clock=[Diagnostics.Stopwatch]::StartNew();TimeoutSeconds=30;LastProgress=0L;LastUi=-1000L;LastTextUi=0L;UiUpdates=0;
            Stage='Read-only native diagnostics';ReadBytes=0L;TotalBytes=0L;Backends=(New-Object 'System.Collections.Generic.List[object]');OpenOcd=$null;Gdb=$null;Connected=$false;GdbPort=$ports[0];TclPort=$ports[1]}
        $client=$null;$entries=New-Object 'System.Collections.Generic.List[object]';$clean=$false
        try {
            $cfg=Join-Path $script:HxToolRoot 'configs/templates/hx280025/attach.cfg'
            $context.OpenOcd=Start-HxManagedProcess $context 'OpenOcd' (Join-Path $Ide 'haawking-tools/openocd/bin/openocd.exe') @('-c','debug_level 2','-f',$cfg.Replace('\','/'),'-c',('gdb_port '+$context.GdbPort),'-c',('tcl_port '+$context.TclPort),'-c','init')
            do {Update-HxProcesses $context;if($context.OpenOcd.Process.HasExited){throw 'OpenOCD exited.'};$ready=Get-HxServerListeners $context;if($ready.Gdb -and $ready.Tcl){break};Start-Sleep -Milliseconds 30}while($true)
            $client=New-Object Net.Sockets.TcpClient
            $connect=$client.BeginConnect('127.0.0.1',$context.TclPort,$null,$null)
            if(-not $connect.AsyncWaitHandle.WaitOne(1000)){throw 'Control connection timed out.'}
            $client.EndConnect($connect);$client.ReceiveTimeout=3000;$client.SendTimeout=1000
            # All commands pause/read or inspect host/debug metadata; no reset, resume, probe, unlock, or target writes.
            $commands=@('halt','mdw 0x00039400 1','mdw 0x00039450 1','mdw 0x00039430 1','mdw 0x00039480 1','mdw 0x007A0000 1','mdw 0x007A0008 1','mdw 0x007A0010 1','mdw 0x007A0400 1','mdw 0x007A0408 1','mdw 0x007A0410 1','mdw 0x00039400 1','mdw 0x00039450 1','mdw 0x00039430 1','mdw 0x00039480 1')
            foreach($command in $commands){
                Write-Host ('READ: '+$command)
                $request=[Text.Encoding]::ASCII.GetBytes('capture {'+$command+'}'+[char]26)
                $client.GetStream().Write($request,0,$request.Length)
                $reply='';$buffer=New-Object byte[] 4096
                while($reply.IndexOf([char]26) -lt 0){
                    $read=$client.GetStream().ReadAsync($buffer,0,$buffer.Length)
                    while(-not $read.IsCompleted){Update-HxProcesses $context;Start-Sleep -Milliseconds 10}
                    $count=$read.GetAwaiter().GetResult();if($count -eq 0){throw 'Control socket closed.'}
                    $reply += [Text.Encoding]::UTF8.GetString($buffer,0,$count)
                }
                $reply=$reply.TrimEnd([char]26)
                $entries.Add([ordered]@{Command=$command;Reply=$reply});Write-Host $reply
                Set-HxProgress $context;Update-HxProcesses $context
            }
        }finally{
            if($null -ne $client){$client.Close()}
            $clean=Stop-HxBackends $context
            Write-HxJson (Join-Path $Output 'diagnostic.json') ([ordered]@{HardwareAccess=$true;ReadOnlyDiagnostic=$true;CleanupComplete=$clean;Entries=$entries.ToArray()})
        }
        return [pscustomobject]@{Output=$Output;CleanupComplete=$clean;Commands=$entries.Count}
    } $OutputRoot $IdeRoot
    $result|ConvertTo-Json
}finally{Remove-Module $module -Force}
