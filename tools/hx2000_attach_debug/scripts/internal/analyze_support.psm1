Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot 'config_support.ps1')
. (Join-Path $PSScriptRoot 'process_support.ps1')
. (Join-Path $PSScriptRoot 'snapshot_support.ps1')
. (Join-Path $PSScriptRoot 'elf_support.ps1')
. (Join-Path $PSScriptRoot 'console_support.ps1')
$script:HxProcessFactory=$null

function Get-HxCsrReport($Snapshot) {
    $result=New-Object 'System.Collections.Generic.List[object]'
    foreach($name in @('mstatus','mie','mtvec','mepc','mcause','mtval','mip')) {
        $reg=$Snapshot.Registers[$name];$decoded=[ordered]@{}
        if($null -ne $reg.Value) {
            $value=[long]$reg.Value
            switch($name) {
                'mstatus' { $decoded.MIE=($value -shr 3)-band 1; $decoded.MPIE=($value -shr 7)-band 1; $decoded.MPP=($value -shr 11)-band 3; $decoded.FS=($value -shr 13)-band 3 }
                'mtvec' { $decoded.Base='0x{0:X8}' -f ($value -band 4294967292L);$decoded.Mode=$value -band 3 }
                'mcause' {
                    $decoded.Interrupt=($value -band 2147483648L)-ne 0;$decoded.Code=$value -band 2147483647L
                    $exceptions=@{0='Instruction address misaligned';1='Instruction access fault';2='Illegal instruction';3='Breakpoint';4='Load address misaligned';5='Load access fault';6='Store/AMO address misaligned';7='Store/AMO access fault';8='Environment call from U-mode';9='Environment call from S-mode';11='Environment call from M-mode';12='Instruction page fault';13='Load page fault';15='Store/AMO page fault'}
                    $interrupts=@{3='Machine software interrupt';7='Machine timer interrupt';11='Machine external interrupt'}
                    $table=if($decoded.Interrupt){$interrupts}else{$exceptions}
                    $decoded.StandardMeaning=if($table.ContainsKey([int]$decoded.Code)){$table[[int]$decoded.Code]}else{'Unclassified/vendor-specific'}
                }
                {$_ -in @('mie','mip')} {$decoded.MachineSoftware=($value -shr 3)-band 1;$decoded.MachineTimer=($value -shr 7)-band 1;$decoded.MachineExternal=($value -shr 11)-band 1}
            }
        }
        $result.Add([ordered]@{Name=$name;Status=$reg.Status;Hex=$reg.Hex;Fields=$decoded})
    }
    return ,$result.ToArray()
}

function Get-HxStackData($Snapshot) {
    $sp=$Snapshot.Registers.x2.Value
    $words=New-Object 'System.Collections.Generic.List[object]'
    if($null -eq $sp){return [ordered]@{Status='Unavailable';Reason='SP was not captured.';Start=$null;Words=@()}}
    $region=@($Snapshot.Regions | Where-Object {$sp -ge $_.Start -and $sp -lt $_.End})
    if($region.Count -ne 1){return [ordered]@{Status='Unavailable';Reason='SP is outside declared SRAM.';Start=('0x{0:X8}' -f $sp);Words=@()}}
    $length=[int][Math]::Min(256,$region[0].End-$sp)
    for($offset=0;$offset+4 -le $length;$offset+=4) {
        $bytes=Read-HxSnapshotBytes $Snapshot ($sp+$offset) 4
        $words.Add([ordered]@{Address=('0x{0:X8}' -f ($sp+$offset));Value=$(if($null -ne $bytes){'0x{0:X8}' -f [BitConverter]::ToUInt32($bytes,0)}else{$null});Status=$(if($null -ne $bytes){'Read'}else{'Missing'})})
    }
    return [ordered]@{Status='RawData';Reason='256-byte bounded view from SP; these words are not a backtrace.';Start=('0x{0:X8}' -f $sp);Words=$words.ToArray()}
}

function Test-HxFileQualifier([string]$Actual,[string]$Requested) {
    if([string]::IsNullOrWhiteSpace($Requested)){return $true}
    $actual=$Actual.Replace('\','/');$requested=$Requested.Replace('\','/')
    return [string]::Equals($actual,$requested,[StringComparison]::OrdinalIgnoreCase) -or $actual.EndsWith('/'+$requested,[StringComparison]::OrdinalIgnoreCase)
}

function Get-HxVariableReport($Context,$Snapshot,$Elf,[string]$Name,[string]$File) {
    $result=[ordered]@{Name=$Name;FileQualifier=$File;Status='Unavailable';Reason=$null;Candidates=@();Address=$null;Size=$null;Type=$null;Value=$null;RawHex=$null;RawHexTruncated=$false}
    $objects=@($Elf.Symbols | Where-Object {$_.Kind -eq 1 -and $_.Name -ceq $Name})
    if($objects.Count -eq 0){$result.Reason='No global/file-static ELF object symbol with this name (locals/parameters/expressions are unsupported).';return $result}
    $candidates=New-Object 'System.Collections.Generic.List[object]'
    $reply=Assert-HxMi $Context ('-symbol-info-variables --name '+(ConvertTo-HxMiQuoted ('^'+$Name+'$')))
    $payload=ConvertFrom-HxMiPayload $reply.Payload
    if($payload.ContainsKey('symbols') -and $payload.symbols.ContainsKey('debug')) {
        foreach($fileEntry in $payload.symbols.debug) {
            $source=if($fileEntry.ContainsKey('fullname')){$fileEntry.fullname}else{$fileEntry.filename}
            # GDB source-qualified identifiers need no user expressions; unusual quoting is deliberately unsupported.
            if($source -match "['\x00-\x1f]"){continue}
            foreach($symbol in $fileEntry.symbols) {
                if($symbol.name -cne $Name){continue}
                $expr="'"+$source.Replace('\','/')+"'::"+$Name
                $addressReply=Invoke-HxMi $Context ('-data-evaluate-expression '+(ConvertTo-HxMiQuoted ('(void *)&'+$expr)))
                Set-HxProgress $Context
                $addressText=Get-HxMiString $addressReply.Payload 'value'
                if(-not $addressReply.Success -or $addressText -notmatch '^0x([0-9a-fA-F]+)(?:\s|$)'){continue}
                $address=[Convert]::ToInt64($Matches[1],16)
                $object=@($objects | Where-Object {$_.Address -eq $address})
                if($object.Count -eq 0){continue}
                if(@($candidates | Where-Object {$_.Address -eq $address -and $_.File -ceq $source}).Count -eq 0) {
                    $candidates.Add([pscustomobject]@{File=$source;Address=$address;Size=$object[0].Size;Type=$symbol.type;Expression=$expr})
                }
            }
        }
    }
    foreach($object in $objects) {
        if(@($candidates | Where-Object {$_.Address -eq $object.Address -and ($object.Binding -ne 0 -or (Test-HxFileQualifier $_.File $object.File))}).Count -eq 0){$candidates.Add([pscustomobject]@{File=$object.File;Address=$object.Address;Size=$object.Size;Type=$null;Expression=$null})}
    }
    $selected=@($candidates | Where-Object {Test-HxFileQualifier $_.File $File})
    $result.Candidates=@($candidates | ForEach-Object {[ordered]@{File=$_.File;Address=('0x{0:X8}' -f $_.Address);Size=$_.Size;Type=$_.Type}})
    if($selected.Count -gt 1){$result.Status='Ambiguous';$result.Reason='Multiple objects match; rerun with -VariableFile using a candidate file.';return $result}
    if($selected.Count -eq 0){$result.Reason='No candidate matches the file qualifier.';return $result}
    $item=$selected[0];$result.Address='0x{0:X8}' -f $item.Address;$result.Size=$item.Size;$result.Type=$item.Type
    if($item.Size -lt 1 -or $item.Size -gt 65536){$result.Reason='Object size is unknown or exceeds the 64 KiB query limit.';return $result}
    $bytes=Read-HxSnapshotBytes $Snapshot $item.Address ([int]$item.Size)
    if($null -eq $bytes){$result.Reason='Object storage is outside verified captured bytes; no ELF initial values are substituted.';return $result}
    $result.RawHex=([BitConverter]::ToString($bytes,0,[Math]::Min(256,$bytes.Length))).Replace('-','');$result.RawHexTruncated=$bytes.Length -gt 256
    if($null -eq $item.Expression){$result.Status='RawOnly';$result.Reason='No usable debug type/location; verified raw object bytes only.';return $result}
    $sizeReply=Invoke-HxMi $Context ('-data-evaluate-expression '+(ConvertTo-HxMiQuoted ('sizeof('+ $item.Expression +')')))
    Set-HxProgress $Context
    $sizeText=Get-HxMiString $sizeReply.Payload 'value'
    if(-not $sizeReply.Success -or $sizeText -notmatch '^[0-9]+$' -or [long]$sizeText -ne $item.Size){$result.Status='RawOnly';$result.Reason='Debug type size cannot be reconciled with ELF object size.';return $result}
    # /x suppresses char-pointer string following, including pointer fields in aggregates.
    $valueReply=Invoke-HxMi $Context ('-interpreter-exec console '+(ConvertTo-HxMiQuoted ('output /x '+$item.Expression)))
    Set-HxProgress $Context
    if(-not $valueReply.Success -or $valueReply.Console -match 'Cannot access memory|<optimized out>|<error reading|<unavailable>'){$result.Status='RawOnly';$result.Reason='GDB could not render this object from the snapshot.';return $result}
    $result.Status='Decoded';$result.Value=$valueReply.Console.Trim();$result.Reason='Hexadecimal object rendering; pointers are values, not followed. Array display is bounded.'
    return $result
}

function Test-HxCoveredRange($Regions,[long]$Start,[long]$End) {
    $cursor=$Start
    foreach($region in $Regions){
        if($region.End -le $cursor){continue}
        if($region.Start -gt $cursor){return $false}
        $cursor=[Math]::Min($End,[long]$region.End)
        if($cursor -eq $End){return $true}
    }
    return $false
}

function Invoke-HxAnalyze {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Capture,[string]$Elf,[string[]]$Variable=@(),[string]$VariableFile,
        [switch]$ElfMatchConfirmed,[string]$Output)
    $ErrorActionPreference='Stop';$context=$null;$report=$null;$outputPath=$null;$fatal=$null
    try {
        if($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage'){throw 'FullLanguage PowerShell is required.'}
        if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT){throw 'This build supports PowerShell on Windows.'}
        if($Variable.Count -gt 32){throw 'At most 32 object names per analysis.'}
        foreach($name in $Variable){if($name -cnotmatch '^[A-Za-z_][A-Za-z0-9_]*$'){throw 'Variable accepts only C object identifiers, not expressions.'}}
        if(($Variable.Count -gt 0 -or $VariableFile -or $ElfMatchConfirmed) -and -not $Elf){throw 'ELF is required for variables or ELF matching confirmation.'}
        Write-Host 'Checking capture files and SHA256 (offline only)...'
        $snapshot=Read-HxSnapshot $Capture
        if([string]::IsNullOrWhiteSpace($Output)){$Output=Join-Path (Split-Path $snapshot.Root -Parent) ('analysis_'+(Split-Path $snapshot.Root -Leaf)+'_'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'_'+[guid]::NewGuid().ToString('N').Substring(0,8))}
        $outputPath=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
        Assert-HxPlainPath $outputPath
        if($outputPath.StartsWith($snapshot.Root+'\',[StringComparison]::OrdinalIgnoreCase) -or $outputPath -eq $snapshot.Root){throw 'Analysis output must be outside the source capture.'}
        if(Test-Path -LiteralPath $outputPath){throw 'Analysis output already exists; choose a new directory.'}
        $null=New-Item -ItemType Directory -Path $outputPath;$null=New-Item -ItemType Directory -Path (Join-Path $outputPath 'logs')
        $registerList=@($snapshot.RegisterOrder | ForEach-Object {$snapshot.Registers[$_]})
        $report=[ordered]@{SchemaVersion=1;ToolVersion='0.3.2-dev';StartedUtc=[DateTime]::UtcNow.ToString('o');FinishedUtc=$null;Status='InProgress';ExitCode=$null;Error=$null;
            Source=[ordered]@{Capture=$snapshot.Root;CaptureId=$snapshot.Manifest.CaptureId;ManifestSha256=$snapshot.ManifestSha256;RegistersSha256=(Get-HxSha256 (Join-Path $snapshot.Root 'registers.json'));Status=$snapshot.Manifest.Status;Chip=$snapshot.Manifest.Target.Chip;SnapshotAtomic=$snapshot.Manifest.SnapshotAtomic};
            HardwareAccess=$false;VerifiedRamBytes=$snapshot.Read;PlannedRamBytes=$snapshot.Planned;MissingRanges=$snapshot.Missing.ToArray();Registers=$registerList;
            Csrs=(Get-HxCsrReport $snapshot);CsrCaution='CSR meanings describe saved values, not a proven cause of the current stop. Vendor extensions may differ.';
            RawStack=(Get-HxStackData $snapshot);Elf=$null;Addresses=@();Stack=[ordered]@{Status='Unavailable';Method=$null;Frames=@();StopReason='No ELF supplied.'};
            ReturnAddressCandidates=@();Variables=@();Notices=@();Issues=$snapshot.Issues;CleanupComplete=$true}
        Add-HxAnalysisNotices $report $null
        Write-HxJson (Join-Path $outputPath 'report.json') $report
        Write-HxJson (Join-Path $outputPath 'report.json') $report
        Write-Host ('Verified snapshot: {0}/{1} RAM bytes; offline only.' -f $snapshot.Read,$snapshot.Planned)
        if($Elf) {
            $originalElf=(Resolve-Path -LiteralPath $Elf).ProviderPath
            if((Get-Item -LiteralPath $originalElf).Length -gt 134217728){throw 'ELF exceeds 128 MiB.'}
            $elfCopy=Join-Path $outputPath 'symbols.elf';Copy-Item -LiteralPath $originalElf -Destination $elfCopy
            $image=Read-HxElf $elfCopy
            $report.Elf=[ordered]@{Input=$originalElf;Sha256=$image.Sha256;Architecture='RV32 little-endian';MatchStatus=$(if($ElfMatchConfirmed){'UserConfirmed'}else{'Unverified'});Compatibility='Unchecked';Gdb=$null}
            $pc=$snapshot.Registers.pc.Value
            if($null -ne $pc -and @($image.Loads | Where-Object {($_.Flags -band 1) -ne 0 -and $pc -ge $_.Start -and $pc -lt $_.End}).Count -eq 0){throw 'ELF is incompatible: captured PC is outside executable load ranges.'}
            foreach($section in $image.Sections) {
                if(($section.Flags -band 3) -ne 3 -or $section.Size -eq 0){continue}
                if(-not(Test-HxCoveredRange $snapshot.Regions $section.Address ($section.Address+$section.Size))){throw 'ELF is incompatible: allocated writable section is outside declared SRAM.'}
            }
            $report.Elf.Compatibility='AddressLayoutCompatible_NotIdentityProof'
            if(-not $ElfMatchConfirmed){$report.Issues.Add('ELF identity is unverified; symbols, frames and values are conditional on the supplied ELF matching the firmware.')}
            $addresses=New-Object 'System.Collections.Generic.List[object]'
            foreach($name in @('pc','x1','mepc','mtvec')) {if($null -ne $snapshot.Registers[$name].Value){$address=[long]$snapshot.Registers[$name].Value;if($name -eq 'mtvec'){$address=$address -band 4294967292L};$entry=Get-HxFunction $image $address;$entry.Register=$name;$addresses.Add($entry)}}
            $report.Addresses=$addresses.ToArray()
            $candidates=New-Object 'System.Collections.Generic.List[object]'
            foreach($word in $report.RawStack.Words) {
                if($word.Status -ne 'Read'){continue};$address=[Convert]::ToInt64($word.Value.Substring(2),16)
                $function=Get-HxFunction $image $address
                if($function.Status -eq 'Symbolized'){$candidates.Add([ordered]@{StackAddress=$word.Address;Address=$word.Value;Function=$function.Function;Offset=$function.Offset;Reliability='HeuristicOnly_NotAFrame'})}
            }
            $report.ReturnAddressCandidates=$candidates.ToArray()
            $root=[Environment]::GetEnvironmentVariable('HAAWKING_IDE_ROOT')
            if([string]::IsNullOrWhiteSpace($root)){throw 'Set HAAWKING_IDE_ROOT for ELF-assisted analysis.'}
            $gdb=Join-Path (Resolve-Path -LiteralPath $root).ProviderPath 'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe'
            if(-not(Test-Path -LiteralPath $gdb -PathType Leaf)){throw 'Vendor GDB is missing.'}
            $context=[pscustomobject]@{Output=$outputPath;Clock=[Diagnostics.Stopwatch]::StartNew();TimeoutSeconds=30;LastProgress=0L;LastUi=-1000L;LastTextUi=0L;UiUpdates=0;Stage='Offline GDB';
                ReadBytes=$snapshot.Read;TotalBytes=$snapshot.Planned;Backends=(New-Object 'System.Collections.Generic.List[object]');Gdb=$null;OpenOcd=$null;Connected=$false;NextToken=0;GdbPort=0;TclPort=0}
            $version=Get-HxVersion $context 'GdbVersion' $gdb
            if($version -notmatch '(?m)^GNU gdb[^\r\n]*?\s12\.[0-9]+(?:\s|$)'){throw 'This analyzer requires the qualified vendor GDB 12.x.'}
            $report.Elf.Gdb=$version
            $corePath=Join-Path $outputPath 'snapshot.core';$hasRegisters=Write-HxOfflineCore $snapshot $corePath $image.Flags
            if(-not(Test-Path -LiteralPath $corePath)){throw 'No verified memory or complete register set is available for an offline core.'}
            $context.Gdb=Start-HxManagedProcess $context 'Gdb' $gdb @('-nx','-q','--interpreter=mi2','-iex','set auto-load off')
            foreach($command in @('-gdb-set pagination off','-gdb-set confirm off','-gdb-set auto-load off','-gdb-set print pretty off','-gdb-set print raw-values on','-gdb-set print object off','-gdb-set print elements 64','-gdb-set print repeats 16','-gdb-set print frame-arguments none')){$null=Assert-HxMi $context $command}
            # Symbol-file only: never set an executable-file memory source for holes.
            $null=Assert-HxMi $context ('-file-symbol-file '+(ConvertTo-HxMiQuoted $elfCopy.Replace('\','/')))
            # This vendor's target-select core treats quotes as part of the filename.
            # Managed GDB starts in Output, so use the fixed local basename.
            $null=Assert-HxMi $context '-target-select core snapshot.core'
            if($hasRegisters) {
                $reply=Assert-HxMi $context '-stack-list-frames 0 32';$parsed=ConvertFrom-HxMiPayload $reply.Payload
                $frames=New-Object 'System.Collections.Generic.List[object]'
                foreach($item in $parsed.stack){$frame=$item.frame;if($frame.addr -notmatch '^0x([0-9a-fA-F]+)$'){continue};$entry=Get-HxFunction $image ([Convert]::ToInt64($Matches[1],16));$entry.Level=[int]$frame.level;$entry.Method='GdbUnwind_BestEffort';$frames.Add($entry)}
                $trace=Invoke-HxMi $context '-interpreter-exec console "backtrace 33"';Set-HxProgress $context
                $stop=if($trace.Console -match '(?m)Backtrace stopped: ([^\r\n]+)'){$Matches[1]}elseif($frames.Count -ge 33){'Frame limit reached (33).'}else{'GDB returned no further frames; this does not prove a complete call history.'}
                $report.Stack=[ordered]@{Status='BestEffort';Method='GdbUnwind';Frames=$frames.ToArray();StopReason=$stop}
                Add-HxAnalysisNotices $report $image
                if($frames.Count -le 1){$report.Issues.Add('No caller frame was recovered. Unwind information/frame conditions may be insufficient.')}
                if($stop -match 'Cannot access memory|corrupt|identical|limit reached'){$report.Issues.Add('Stack recovery stopped: '+$stop)}
            } else {$report.Stack.StopReason='Incomplete PC/GPR set; no invented register values were placed in the core.';$report.Issues.Add($report.Stack.StopReason)}
            $variables=New-Object 'System.Collections.Generic.List[object]'
            foreach($name in $Variable){$variables.Add((Get-HxVariableReport $context $snapshot $image $name $VariableFile))}
            $report.Variables=$variables.ToArray()
            foreach($item in $variables){if($item.Status -ne 'Decoded'){$report.Issues.Add('Variable '+$item.Name+': '+$item.Status+'; '+$item.Reason)}}
        }
    } catch {$fatal=$_.Exception.Message}
    finally {
        if($null -ne $context){try{$report.CleanupComplete=Stop-HxBackends $context}catch{$report.CleanupComplete=$false;if(-not $fatal){$fatal=$_.Exception.Message}};if(-not $report.CleanupComplete -and -not $fatal){$fatal='Offline backend cleanup did not complete.'}}
        if($null -ne $report) {
            $report.FinishedUtc=[DateTime]::UtcNow.ToString('o');$report.Error=$fatal
            if($fatal -or -not $report.CleanupComplete){$report.Status='Failed';$report.ExitCode=2}
            elseif($report.Issues.Count -gt 0){$report.Status='Partial';$report.ExitCode=1}else{$report.Status='Complete';$report.ExitCode=0}
            try {Write-HxJson (Join-Path $outputPath 'report.json') $report;Write-HxAnalysisText $report (Join-Path $outputPath 'report.txt')}catch{$fatal='Report write failed: '+$_.Exception.Message;$report.Status='Failed';$report.ExitCode=2}
        }
        Write-Progress -Id 1 -Activity 'HX2000 offline analysis' -Completed
    }
    if($null -eq $report){return [pscustomobject]@{Status='Failed';ExitCode=2;Output=$null;Error=$fatal}}
    Write-HxAnalysisConsole $report
    return [pscustomobject]@{Status=$report.Status;ExitCode=$report.ExitCode;Output=$outputPath;Error=$fatal}
}

function Format-HxAddress($Entry) {
    if([string]::IsNullOrEmpty($Entry.Function)) { return $Entry.Address + ': <unknown>' }
    $label = $Entry.Address + ': ' + $Entry.Function
    if($null -ne $Entry.Offset) { $label += ' + ' + $Entry.Offset }
    if($Entry.Status -eq 'ExecutableSymbol') { $label += ' [code symbol]' }
    return $label
}

function Add-HxAnalysisNotices($Report,$Image) {
    # Presentation only: do not change GDB frames, registers, Issues or exit status.
    $notices=New-Object 'System.Collections.Generic.List[object]'
    $pc=@($Report.Registers | Where-Object {$_.Name -eq 'pc'})
    $vector=@($Report.Csrs | Where-Object {$_.Name -eq 'mtvec'})
    $epc=@($Report.Csrs | Where-Object {$_.Name -eq 'mepc'})
    if($pc.Count -eq 1 -and $pc[0].Status -eq 'Read' -and $vector.Count -eq 1 -and $vector[0].Status -eq 'Read' -and
        $epc.Count -eq 1 -and $epc[0].Status -eq 'Read' -and $null -ne $pc[0].Hex -and $null -ne $vector[0].Fields.Base -and
        $pc[0].Hex -eq $vector[0].Fields.Base -and $pc[0].Hex -ne '0x00000000') {
        $notices.Add([ordered]@{Code='PossibleTrapBoundary';Severity='Warning';FrameLevel=$null;Message='PC matches the mtvec base. This may be an exception entry; ordinary call-stack unwinding may not apply. mepc/mcause are saved values, not proof of the current cause.'})
    }
    if($null -ne $Image) {
        foreach($frame in $Report.Stack.Frames) {
            $address=[Convert]::ToInt64($frame.Address.Substring(2),16)
            if(@($Image.Loads | Where-Object {($_.Flags -band 1) -ne 0 -and $address -ge $_.Start -and $address -lt $_.End}).Count -eq 0) {
                $notices.Add([ordered]@{Code='FrameOutsideElf';Severity='Warning';FrameLevel=$frame.Level;Message=('Frame #{0} ({1}) is outside the supplied ELF executable ranges. This frame and subsequent unwind results are unverified; ROM or other code may be absent from the ELF.' -f $frame.Level,$frame.Address)})
            }
        }
    }
    if($Report.Stack.StopReason -match 'corrupt|inner to this frame|identical') {
        $notices.Add([ordered]@{Code='UnwindLimit';Severity='Warning';FrameLevel=$null;Message='GDB could not reliably continue unwinding. Its stack-corruption hint does not establish that the target stack is damaged.'})
    }
    $Report.Notices=$notices.ToArray()
}

function Get-HxFrameDisplaySuffix($Report,$Frame) {
    if(@($Report.Notices | Where-Object {$_.Code -eq 'FrameOutsideElf' -and $_.FrameLevel -le $Frame.Level}).Count -gt 0) {
        return ' [UNVERIFIED: unwind may be unreliable]'
    }
    return ''
}

function Format-HxCsrLine($Report,$Csr) {
    if($Csr.Status -ne 'Read' -or $null -eq $Csr.Hex) { return ('  {0,-8} <unavailable> [{1}]' -f $Csr.Name,$Csr.Status) }
    $detail=switch($Csr.Name) {
        'mstatus' { 'MIE={0} MPIE={1} MPP={2} FS={3}' -f $Csr.Fields.MIE,$Csr.Fields.MPIE,$Csr.Fields.MPP,$Csr.Fields.FS }
        'mtvec' { 'Base={0} Mode={1}' -f $Csr.Fields.Base,$Csr.Fields.Mode }
        'mcause' { '{0}: {1} (code {2})' -f $(if($Csr.Fields.Interrupt){'Interrupt'}else{'Exception'}),$Csr.Fields.StandardMeaning,$Csr.Fields.Code }
        'mepc' { $symbol=@($Report.Addresses | Where-Object {$_.Register -eq 'mepc'}); if($symbol.Count -eq 1){(Format-HxAddress $symbol[0]).Substring($symbol[0].Address.Length+2)} }
    }
    return ('  {0,-8} {1}  {2}' -f $Csr.Name,$Csr.Hex,$detail).TrimEnd()
}

function Write-HxAnalysisConsole($Report) {
    Write-HxConsoleLine ('Verified RAM: {0}/{1} bytes; call frames: {2}; issues: {3}.' -f $Report.VerifiedRamBytes,$Report.PlannedRamBytes,$Report.Stack.Frames.Count,$Report.Issues.Count)
    Write-HxConsoleLine 'CSR (saved values; ELF not required)' 'Highlight'
    foreach($csr in $Report.Csrs) {
        $tone=if($csr.Status -ne 'Read'){'Warning'}elseif($csr.Name -eq 'mcause' -and $csr.Hex -ne '0x00000000'){'Warning'}elseif($csr.Name -in @('mepc','mcause')){'Highlight'}else{'Normal'}
        Write-HxConsoleLine (Format-HxCsrLine $Report $csr) $tone
    }
    if($Report.Stack.Frames.Count -gt 0){Write-HxConsoleLine 'Call stack (GDB best effort)' 'Highlight'}
    foreach($frame in $Report.Stack.Frames) {
        $suffix=Get-HxFrameDisplaySuffix $Report $frame
        Write-HxConsoleLine ('#{0} ' -f $frame.Level) $(if($suffix){'Warning'}else{'Highlight'}) -NoNewline
        Write-HxConsoleLine (Format-HxAddress $frame) -NoNewline
        Write-HxConsoleLine $suffix $(if($suffix){'Warning'}else{'Normal'})
    }
    foreach($notice in $Report.Notices){Write-HxConsoleLine ('[WARNING] '+$notice.Message) 'Warning'}
    foreach($issue in $Report.Issues){Write-HxConsoleLine ('[WARNING] '+$issue) 'Warning'}
    foreach($item in $Report.Variables){
        Write-HxConsoleLine ($item.Name+': ') 'Highlight' -NoNewline
        Write-HxConsoleLine ('{0} {1}' -f $item.Status,$item.Value) $(if($item.Status -eq 'Decoded'){'Normal'}else{'Warning'})
    }
}

function Write-HxAnalysisText($Report,[string]$Path) {
    $lines=New-Object 'System.Collections.Generic.List[string]'
    foreach($line in @('HX2000 offline analysis',('Status: '+$Report.Status),('Capture: '+$Report.Source.Capture),('Source status: '+$Report.Source.Status),('Verified RAM: {0}/{1} bytes' -f $Report.VerifiedRamBytes,$Report.PlannedRamBytes),('Error: '+$Report.Error),'Missing RAM ranges (end exclusive):')){$lines.Add($line)}
    foreach($range in $Report.MissingRanges){$lines.Add(('{0}: [0x{1:X8}, 0x{2:X8})' -f $range.Region,$range.Start,$range.End))}
    $lines.Add('Registers:')
    foreach($reg in $Report.Registers){$lines.Add(('{0}: {1} [{2}]' -f $reg.Name,$reg.Hex,$reg.Status))}
    $lines.Add('CSR interpretation (saved values, not a diagnosis):')
    foreach($csr in $Report.Csrs){$lines.Add($csr.Name+': '+($csr.Fields|ConvertTo-Json -Compress))}
    if($null -ne $Report.Elf){$lines.Add('ELF identity: '+$Report.Elf.MatchStatus+'; '+$Report.Elf.Compatibility)}
    $lines.Add('Addresses:');foreach($entry in $Report.Addresses){$lines.Add(('{0} {1}' -f $entry.Register,(Format-HxAddress $entry)))}
    $lines.Add('Call stack: '+$Report.Stack.Status)
    foreach($frame in $Report.Stack.Frames){$lines.Add(('#{0} {1} [{2}]{3}' -f $frame.Level,(Format-HxAddress $frame),$frame.Method,(Get-HxFrameDisplaySuffix $Report $frame)))}
    $lines.Add('Unwind stop: '+$Report.Stack.StopReason)
    foreach($notice in $Report.Notices){$lines.Add('[WARNING] '+$notice.Message)}
    $lines.Add('Raw stack (not frames): '+$Report.RawStack.Reason)
    foreach($word in $Report.RawStack.Words){$lines.Add(('{0}: {1} [{2}]' -f $word.Address,$word.Value,$word.Status))}
    $lines.Add('Return-address candidates (heuristics only):')
    foreach($entry in $Report.ReturnAddressCandidates){$lines.Add(('{0}: {1} {2} + {3}' -f $entry.StackAddress,$entry.Address,$entry.Function,$entry.Offset))}
    $lines.Add('Variables:')
    foreach($item in $Report.Variables){
        $lines.Add(('{0}: {1}; {2}; {3}' -f $item.Name,$item.Status,$item.Value,$item.Reason))
        $lines.Add(('  Address: {0}; size: {1}; type: {2}' -f $item.Address,$item.Size,$item.Type))
        if($null -ne $item.RawHex){$lines.Add(('  Raw hex: {0}; preview truncated: {1}' -f $item.RawHex,$item.RawHexTruncated))}
        if($item.Status -eq 'Ambiguous'){foreach($candidate in $item.Candidates){$lines.Add(('  {0} {1}' -f $candidate.File,$candidate.Address))}}
    }
    $lines.Add('Issues:');foreach($issue in $Report.Issues){$lines.Add($issue)}
    [IO.File]::WriteAllLines($Path,$lines.ToArray(),(New-Object Text.UTF8Encoding($false)))
}

Export-ModuleMember -Function Invoke-HxAnalyze
