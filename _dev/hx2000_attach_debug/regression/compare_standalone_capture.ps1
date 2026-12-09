[CmdletBinding()]
param([Parameter(Mandatory)][string]$Standalone,[Parameter(Mandatory)][string]$Capture,[Parameter(Mandatory)][string]$Output)
$ErrorActionPreference='Stop'
$Standalone=(Resolve-Path -LiteralPath $Standalone).Path;$Capture=(Resolve-Path -LiteralPath $Capture).Path
if(Test-Path -LiteralPath $Output){throw 'Choose a new comparison output file.'}
$direct=Get-Content (Join-Path $Standalone 'read_only_result.json') -Raw | ConvertFrom-Json
$manifest=Get-Content (Join-Path $Capture 'manifest.json') -Raw | ConvertFrom-Json
$registers=Get-Content (Join-Path $Capture 'registers.json') -Raw | ConvertFrom-Json
if($direct.Failed -or -not $direct.FinalHaltConfirmed -or -not $direct.CleanupComplete){throw 'Standalone snapshot did not finish safely.'}
$blocks=@();$compared=0L;$different=0L
foreach($block in $direct.RamBlocks) {
    $address=[Convert]::ToInt64($block.Start.Substring(2),16)
    $other=@($manifest.MemoryBlocks | Where-Object {$_.Start -eq $address -and $_.Length -eq $block.Length -and $_.Status -eq 'Read'})
    if($other.Count -ne 1){throw 'Capture RAM block layout differs or a block is missing.'}
    $aPath=Join-Path $Standalone $block.File;$bPath=Join-Path $Capture $other[0].File
    if((Get-FileHash -LiteralPath $aPath).Hash -ne $block.Sha256 -or (Get-FileHash -LiteralPath $bPath).Hash -ne $other[0].Sha256){throw 'Saved block SHA256 mismatch.'}
    $a=[IO.File]::ReadAllBytes($aPath);$b=[IO.File]::ReadAllBytes($bPath)
    if($a.Length -ne $block.Length -or $b.Length -ne $block.Length){throw 'Saved block length mismatch.'}
    $count=0;$first=$null
    for($i=0;$i -lt $a.Length;$i++){if($a[$i] -ne $b[$i]){$count++;if($null -eq $first){$first='0x{0:X8}' -f ($address+$i)}}}
    $blocks+=@{Start=$block.Start;Length=$block.Length;Equal=($count -eq 0);DifferentBytes=$count;FirstDifferenceAddress=$first}
    $compared+=$a.Length;$different+=$count
}
if($compared -ne $direct.RamReadBytes -or $compared -ne $manifest.ReadRamBytes){throw 'Compared byte count differs from snapshot totals.'}
$regComparison=@()
foreach($pair in @(@{Name='pc';Capture=$registers.Pc},@{Name='sp';Capture=@($registers.Gpr | Where-Object Name -eq 'x2')[0]},@{Name='ra';Capture=@($registers.Gpr | Where-Object Name -eq 'x1')[0]})) {
    $read=@($direct.Reads | Where-Object {$_.Stage -eq 'after SRAM snapshot' -and $_.Command -eq ('reg '+$pair.Name+' force')})
    if($read.Count -ne 1 -or -not $read[0].Success -or $read[0].Console -notmatch '0x([0-9a-fA-F]{8})'){throw 'Standalone register value missing.'}
    $value=[Convert]::ToInt64($Matches[1],16)
    if($pair.Capture.Status -ne 'Read'){throw 'Capture register missing.'}
    $regComparison+=@{Name=$pair.Name;Standalone=('0x{0:X8}' -f $value);Capture=$pair.Capture.Hex;Equal=($value -eq $pair.Capture.Value)}
}
foreach($read in @($direct.Reads | Where-Object {$_.Stage -eq 'after SRAM snapshot' -and $_.PSObject.Properties.Name -contains 'CsrNumber'})) {
    $number=[Convert]::ToInt32($read.CsrNumber.Substring(2),16)
    $other=@($registers.Csrs | Where-Object Number -eq $number)
    if($other.Count -ne 1 -or $other[0].Status -ne 'Read'){throw 'Capture CSR missing.'}
    $value=[Convert]::ToInt64($read.Value.Substring(2),16)
    $regComparison+=@{Name=$other[0].Name;Number=$read.CsrNumber;Standalone=('0x{0:X8}' -f $value);Capture=$other[0].Hex;Equal=($value -eq $other[0].Value)}
}
$result=[ordered]@{Standalone=$Standalone;Capture=$Capture;HardwareAccess=$false;ElfUsed=$false;ComparedRamBytes=$compared;DifferentRamBytes=$different;
    AllRamEqual=($different -eq 0);RamBlocks=$blocks;Registers=$regComparison;AllComparedRegistersEqual=(@($regComparison | Where-Object {-not $_.Equal}).Count -eq 0);
    CaptureStatus=$manifest.Status;CaptureHalt=$manifest.Target.HaltBeforeExit;CaptureCleanup=$manifest.CleanupComplete;Security=$manifest.Security;
    Note='Sequential snapshots without resume; equality does not prove preservation of pre-connection CPU state.'}
$result | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $Output -Encoding UTF8
[pscustomobject]@{ComparedRamBytes=$compared;DifferentRamBytes=$different;AllRamEqual=$result.AllRamEqual;AllComparedRegistersEqual=$result.AllComparedRegistersEqual;Registers=$regComparison;CaptureStatus=$manifest.Status}|ConvertTo-Json -Depth 6
