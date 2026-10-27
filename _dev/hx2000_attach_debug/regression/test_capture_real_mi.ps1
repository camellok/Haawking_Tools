[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputRoot, [Parameter(Mandatory)][string]$IdeRoot)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
if (Test-Path -LiteralPath $output) { throw 'Use a new test output directory.' }
$null = New-Item -ItemType Directory -Path $output
foreach ($dir in @('logs','memory')) { $null = New-Item -ItemType Directory -Path (Join-Path $output $dir) }
$fixture = Join-Path $repo '_dev/hx2000_attach_debug/artifacts/step_1/offline probe with spaces'
$elf = Join-Path $fixture 'fixture.elf'
$core = Join-Path $fixture 'snapshot.core'
$gdb = Join-Path $IdeRoot 'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe'
$module = Import-Module (Join-Path $repo 'tools/hx2000_attach_debug/scripts/internal/capture_support.psm1') -Force -PassThru
try {
    $report = & $module {
        param($Output, $GdbPath, $Elf, $Core, $Fixture)
        $manifest = [ordered]@{ Stage='OfflineMI'; ReadRamBytes=0; StatusUpdates=0; MemoryBlocks=(New-Object 'System.Collections.Generic.List[object]') }
        $registers = [ordered]@{ SchemaVersion=1; Pc=$null; Gpr=@(); Csrs=@() }
        $context = [pscustomobject]@{ Output=$Output; Clock=[Diagnostics.Stopwatch]::StartNew(); LastProgress=0L; TimeoutSeconds=10;
            LastUi=-1000L; LastTextUi=0L; UiUpdates=0; Stage='OfflineMI'; ReadBytes=0L; TotalBytes=1024;
            Backends=(New-Object 'System.Collections.Generic.List[object]'); Gdb=$null; OpenOcd=$null; Connected=$false;
            GdbPort=0; TclPort=0; NextToken=0; RegisterNames=@(); Manifest=$manifest; Registers=$registers;
            Configuration=@{ Profile=@{ RamRegions=@(@{Name='fixture_ram';Start=65536;End=66560}) } } }
        $clean = $false
        try {
            $context.Gdb = Start-HxManagedProcess $context 'Gdb' $GdbPath @('-nx','-q','--interpreter=mi2','-s',$Elf.Replace('\','/'),'-c',$Core.Replace('\','/'))
            $names = Assert-HxMi $context '-data-list-register-names'
            $context.RegisterNames = Get-HxRegisterNames $names.Payload
            $registers.Pc = Read-HxRegister $context 'pc' @('pc')
            $registers.Gpr = @((Read-HxRegister $context 'x2' @('x2','sp')))
            if ($registers.Pc.Status -ne 'Read' -or $registers.Gpr[0].Hex -ne '0x00012FD0') { throw 'Native register parse failed.' }
            Read-HxMemory $context
            if ($context.ReadBytes -ne 1024 -or $manifest.MemoryBlocks[0].Status -ne 'Read') { throw 'Native memory response parse failed.' }
            $expected = [IO.File]::ReadAllBytes((Join-Path $Fixture 'ram.bin'))
            $actual = [IO.File]::ReadAllBytes((Join-Path $Output $manifest.MemoryBlocks[0].File))
            for ($i=0; $i -lt 1024; $i++) { if ($actual[$i] -ne $expected[$i]) { throw 'Captured native bytes differ from fixture.' } }
        }
        finally { $clean = Stop-HxBackends $context }
        if (-not $clean) { throw 'Native GDB did not exit cleanly.' }
        return [pscustomobject]@{ Pass=$true; HardwareAccess=$false; NativeGdb=$GdbPath; Pc=$registers.Pc.Hex;
            Sp=$registers.Gpr[0].Hex; BytesMatched=$context.ReadBytes; CleanupComplete=$clean; PowerShell=$PSVersionTable.PSVersion.ToString() }
    } $output $gdb $elf $core $fixture
    $report | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $output 'result.json') -Encoding UTF8
    $report | ConvertTo-Json
}
finally { Remove-Module $module -Force }
