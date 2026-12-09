[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Use a new output directory.'}
$null=New-Item -ItemType Directory -Path (Join-Path $OutputRoot 'logs')
$module=Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -Force -PassThru
try {
    $report=& $module {
        param($Output,$Exe)
        $ports=Get-HxPorts
        $context=[pscustomobject]@{Output=$Output;Clock=[Diagnostics.Stopwatch]::StartNew();TimeoutSeconds=10;LastProgress=0L;LastUi=-1000L;LastTextUi=0L;UiUpdates=0;
            Stage='Host-only listener check';ReadBytes=0L;TotalBytes=0L;Backends=(New-Object 'System.Collections.Generic.List[object]');OpenOcd=$null;Gdb=$null;Connected=$false;GdbPort=$ports[0];TclPort=$ports[1]}
        $clean=$false;$client=$null
        try {
            # Explicit noinit, no adapter or target: cannot initialize a Probe or touch a chip.
            $args=@('-c','noinit','-c','bindto 127.0.0.1','-c','gdb_port disabled','-c',('tcl_port '+$context.TclPort),'-c','telnet_port disabled')
            $context.OpenOcd=Start-HxManagedProcess $context 'OpenOcd' $Exe $args
            do {
                Update-HxProcesses $context
                if($context.OpenOcd.Process.HasExited){throw 'Host-only OpenOCD exited unexpectedly.'}
                $listeners=Get-HxServerListeners $context
                if($listeners.Tcl){break}
                Start-Sleep -Milliseconds 30
            } while($true)
            if($listeners.Gdb){throw 'Disabled GDB port unexpectedly appeared.'}
            $client=New-Object Net.Sockets.TcpClient
            $task=$client.BeginConnect('127.0.0.1',$context.TclPort,$null,$null)
            if(-not $task.AsyncWaitHandle.WaitOne(1000)){throw 'Host-only Tcl connect timed out.'}
            $client.EndConnect($task);$client.ReceiveTimeout=1000;$client.SendTimeout=1000
            $request=[Text.Encoding]::ASCII.GetBytes('expr {1 + 1}'+[char]26)
            $client.GetStream().Write($request,0,$request.Length)
            $answer='';$buffer=New-Object byte[] 64
            while($answer.IndexOf([char]26) -lt 0){$count=$client.GetStream().Read($buffer,0,$buffer.Length);if($count -eq 0){throw 'Missing Tcl response.'};$answer += [Text.Encoding]::ASCII.GetString($buffer,0,$count)}
            if($answer -ne ('2'+[char]26)){throw 'Unexpected host-only expression response.'}
            $client.Close();$client=$null
            $controlOk=Invoke-HxMonitor $context 'echo HX_MONITOR_OK'
            $controlError=Invoke-HxMonitor $context 'error HX_MONITOR_EXPECTED_ERROR'
            $controlNegative=Invoke-HxMonitor $context 'proc hx_negative {} {return -code -4 HX_MONITOR_NEGATIVE_ERROR}; hx_negative'
            # Vendor echo uses stdout directly, while mdw/targets use captured logs.
            if(-not $controlOk.Success -or $controlError.Success){throw 'Native capture/catch control protocol failed.'}
            if($controlNegative.Success -or $controlNegative.Console -notmatch 'HX_MONITOR_NEGATIVE_ERROR'){throw 'Negative native return code was not preserved as failure.'}
        } finally {
            if($null -ne $client){$client.Close()}
            $clean=Stop-HxBackends $context
        }
        $log=Get-Content (Join-Path $Output 'logs/OpenOcd.log') -Raw
        if(-not $clean -or $log -match 'Listening on port'){throw 'Native listener behavior or cleanup differs from the diagnosis.'}
        return [ordered]@{Pass=$true;HardwareAccess=$false;AdapterConfigured=$false;TargetConfigured=$false;NoInit=$true;TclListening=$true;TclHostExpression='2';ControlProtocolVerified=$true;NegativeCodeRejectedAsFailure=$true;StandardReadyMessageAbsent=$true;GdbDisabled=$true;CleanupComplete=$clean}
    } $OutputRoot (Join-Path $IdeRoot 'haawking-tools/openocd/bin/openocd.exe')
    $report|ConvertTo-Json|Set-Content (Join-Path $OutputRoot 'result.json') -Encoding UTF8
    $report|ConvertTo-Json
}finally{Remove-Module $module -Force}
