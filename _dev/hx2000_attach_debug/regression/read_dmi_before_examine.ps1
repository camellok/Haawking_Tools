[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot,[string]$IdeRoot='D:\Haawking-IDE-2.3.17')
$ErrorActionPreference='Stop'
if(@(Get-Process | Where-Object {$_.ProcessName -match 'openocd|gdb'}).Count){throw 'IDE debug backend is still running; leave it untouched.'}
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$OutputRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if(Test-Path -LiteralPath $OutputRoot){throw 'Choose a new output directory.'}
$null=New-Item -ItemType Directory -Path $OutputRoot
$exe=Join-Path $IdeRoot 'haawking-tools/openocd/bin/openocd.exe'
$template=Join-Path $repo 'tools/hx2000_attach_debug/configs/templates/hx280025/attach.cfg'
$deferredTemplate=Join-Path $OutputRoot 'deferred_public_template.cfg'
$publicText=[IO.File]::ReadAllText($template)
$create='target create riscv.cpu riscv -chain-position riscv.cpu -coreid 0'
if(([regex]::Matches($publicText,[regex]::Escape($create))).Count -ne 1){throw 'Public target declaration changed.'}
[IO.File]::WriteAllText($deferredTemplate,$publicText.Replace($create,$create+' -defer-examine'),(New-Object Text.UTF8Encoding($false)))
$probe=Join-Path $PSScriptRoot 'read_dmi_before_examine.tcl'
# Public HX280025 JTAG template only. No local cfg, password, or OTP reads.
$args=@('-c','noinit','-f',$deferredTemplate,'-c','gdb_port disabled','-c','tcl_port disabled','-c','telnet_port disabled','-f',$probe)
foreach($arg in $args){if($arg.Contains('"') -or $arg.EndsWith('\')){throw 'Unsupported native argument quoting.'}}
$start=New-Object Diagnostics.ProcessStartInfo
$start.FileName=$exe;$start.Arguments=(@($args | ForEach-Object {'"'+$_+'"'}) -join ' ')
$start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
$process=New-Object Diagnostics.Process;$process.StartInfo=$start
$timedOut=$false;$code=2
try {
    $null=$process.Start()
    $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
    if(-not $process.WaitForExit(20000)){$timedOut=$true;$process.Kill();$process.WaitForExit()}
    $code=$process.ExitCode
    $output=$stdout.GetAwaiter().GetResult()+$stderr.GetAwaiter().GetResult()
} finally {if($process.Id -and -not $process.HasExited){$process.Kill();$process.WaitForExit()};$process.Dispose()}
$output | Set-Content (Join-Path $OutputRoot 'raw_probe.log') -Encoding UTF8
[ordered]@{ExitCode=$code;TimedOut=$timedOut;HardwareAccess=$true;BeforeExamineReadAttempted=$true;CredentialsLoaded=$false;ResetProgramEraseResumeIssued=$false;ArchitectureRegisterWriteIssued=$false} | ConvertTo-Json | Set-Content (Join-Path $OutputRoot 'result.json') -Encoding UTF8
$output
exit $code
