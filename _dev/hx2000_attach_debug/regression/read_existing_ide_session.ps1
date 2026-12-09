[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[Parameter(Mandatory)][int]$ExpectedOpenOcdPid,[int]$TclPort=6666)
$ErrorActionPreference='Stop'
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Choose a new output directory.'}
$process=Get-Process -Id $ExpectedOpenOcdPid
if($process.ProcessName -ne 'openocd'){throw 'Expected IDE OpenOCD process is not present.'}
$listener=@(netstat -ano -p tcp | Where-Object {$_ -match ('^\s*TCP\s+127\.0\.0\.1:'+ $TclPort+'\s+\S+\s+LISTENING\s+'+$ExpectedOpenOcdPid+'\s*$')})
if($listener.Count -ne 1){throw 'Existing IDE Tcl listener ownership was not verified.'}
$null=New-Item -ItemType Directory -Path $OutputRoot
$reads=New-Object 'System.Collections.Generic.List[object]'
$client=New-Object Net.Sockets.TcpClient
$failed=$false;$message=$null
try {
    $client.Connect('127.0.0.1',$TclPort)
    $client.ReceiveTimeout=5000;$client.SendTimeout=2000
    $stream=$client.GetStream()
    foreach($command in @('targets','reg pc force','reg sp force','reg ra force','reg dcsr force',
        'mdw 0x00010320 12','mdw 0x00010018 1','mdw 0x00039430 1','mdw 0x00039480 1',
        'mdw 0x000394A4 2','mdw 0x00038E50 1','mdw 0x00000F50 44','riscv dmi_read 0x10',
        'riscv dmi_read 0x11','riscv dmi_read 0x16','riscv info','targets')) {
        # Fixed public read commands only. No auth, halt/resume, reset, or shutdown.
        $request='set hx_read_rc [catch {capture {'+$command+'}} hx_read_reply]; format "%d\n%s" $hx_read_rc $hx_read_reply'
        $bytes=[Text.Encoding]::ASCII.GetBytes($request+[char]26)
        $stream.Write($bytes,0,$bytes.Length)
        $reply=New-Object Text.StringBuilder;$buffer=New-Object byte[] 4096
        do {
            $count=$stream.Read($buffer,0,$buffer.Length)
            if($count -eq 0){throw 'Existing IDE control socket closed.'}
            $null=$reply.Append([Text.Encoding]::UTF8.GetString($buffer,0,$count))
            if($reply.Length -gt 65536){throw 'Existing IDE response exceeds limit.'}
        }while($reply.ToString().IndexOf([char]26) -lt 0)
        $text=$reply.ToString().TrimEnd([char]26).Replace("`r",'')
        $match=[regex]::Match($text,'^(-?\d+)\n(.*)$',[Text.RegularExpressions.RegexOptions]::Singleline)
        if(-not $match.Success){throw 'Invalid existing IDE response format.'}
        $reads.Add([ordered]@{Command=$command;Success=($match.Groups[1].Value -eq '0');Console=$match.Groups[2].Value})
        if($command -eq 'targets' -and $match.Groups[2].Value -notmatch '\bhalted\b'){throw 'IDE target is not confirmed paused; stop read-only comparison.'}
    }
} catch {$failed=$true;$message=$_.Exception.Message}
finally {
    $client.Close()
    $report=[ordered]@{ExistingIdeOpenOcdPid=$ExpectedOpenOcdPid;TclPort=$TclPort;NewBackendStarted=$false;GdbConnected=$false;
        ResetHaltAuthResumeShutdownIssued=$false;Failed=$failed;Error=$message;Reads=$reads.ToArray()}
    $report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $OutputRoot 'existing_ide_reads.json') -Encoding UTF8
}
if($failed){throw $message}
$report | ConvertTo-Json -Depth 8
