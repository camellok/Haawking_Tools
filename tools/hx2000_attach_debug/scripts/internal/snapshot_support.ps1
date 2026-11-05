function Assert-HxPlainPath([string]$Path) {
    $cursor=[IO.Path]::GetFullPath($Path)
    while(-not [string]::IsNullOrWhiteSpace($cursor)) {
        if(Test-Path -LiteralPath $cursor){if(((Get-Item -LiteralPath $cursor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Links/reparse points in input/output paths are not supported.'}}
        $parent=Split-Path $cursor -Parent
        if($parent -eq $cursor){break};$cursor=$parent
    }
}

function Get-HxLocalFile([string]$Root, [string]$Relative) {
    if ([IO.Path]::IsPathRooted($Relative) -or $Relative -match '(^|[\\/])\.\.?([\\/]|$)' -or $Relative -match ':') { throw 'Unsafe capture file path.' }
    $prefix = [IO.Path]::GetFullPath($Root).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    $path = [IO.Path]::GetFullPath((Join-Path $Root $Relative))
    if (-not $path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Capture file escapes its directory.' }
    $cursor = $path
    while ($cursor.Length -ge $Root.Length) {
        if (Test-Path -LiteralPath $cursor) {
            if (((Get-Item -LiteralPath $cursor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Capture links/reparse points are not supported.' }
        }
        if ($cursor -eq $Root) { break }
        $cursor = Split-Path $cursor -Parent
    }
    return $path
}

function Read-HxSmallJson([string]$Path, [long]$Limit) {
    if ((Get-Item -LiteralPath $Path).Length -gt $Limit) { throw 'JSON input exceeds its supported size.' }
    return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function ConvertTo-HxInteger($Value, [long]$Maximum = 0x100000000L) {
    if ($null -eq $Value -or $Value -is [string] -or $Value -is [bool]) { throw 'Expected a numeric integer.' }
    $number = [decimal]$Value
    if ($number -lt 0 -or $number -gt $Maximum -or [decimal]::Truncate($number) -ne $number) { throw 'Integer is outside its supported range.' }
    return [long]$number
}

function Read-HxSnapshot([string]$Capture) {
    $root = (Resolve-Path -LiteralPath $Capture).ProviderPath.TrimEnd('\','/')
    Assert-HxPlainPath $root
    $manifest = Read-HxSmallJson (Get-HxLocalFile $root 'manifest.json') 16777216
    if ($manifest.SchemaVersion -ne 1 -or $manifest.Target.Xlen -ne 32 -or $manifest.Target.ByteOrder -ne 'little' -or
        $manifest.Status -notin @('Complete','Partial','Failed','InProgress') -or $manifest.RegistersFile -ne 'registers.json') { throw 'Unsupported capture schema/architecture.' }
    $issues = New-Object 'System.Collections.Generic.List[string]'
    if ($null -ne $manifest.PSObject.Properties['ReadbackWarnings']) { foreach ($warning in $manifest.ReadbackWarnings) { $issues.Add('Capture readback warning: ' + [string]$warning) } }
    if ($manifest.Status -ne 'Complete') { $issues.Add('Source capture status is ' + $manifest.Status + '; this analysis does not certify target state.') }
    if (-not $manifest.Target.ExitHoldVerified) { $issues.Add('Source exit hold was not board-verified.') }
    $regions = @($manifest.MemoryRegions)
    if ($regions.Count -lt 1 -or $regions.Count -gt 64) { throw 'Invalid memory region count.' }
    $regionMap = @{}; $lastEnd = 0L; $planned = 0L
    foreach ($region in $regions) {
        $start = ConvertTo-HxInteger $region.Start; $end = ConvertTo-HxInteger $region.End
        if ($region.Name -cnotmatch '^[a-z0-9_]+$' -or $regionMap.ContainsKey($region.Name) -or $start -lt $lastEnd -or $end -le $start) { throw 'Invalid/overlapping memory regions.' }
        $regionMap[$region.Name] = $region; $lastEnd = $end; $planned += $end - $start
    }
    if ($planned -gt 16777216 -or $manifest.PlannedRamBytes -ne $planned) { throw 'Invalid planned RAM size.' }
    $blocks = @($manifest.MemoryBlocks)
    if ($blocks.Count -gt 16384) { throw 'Too many memory blocks.' }
    $verified = New-Object 'System.Collections.Generic.List[object]'
    $lastEnd = 0L; $read = 0L
    $index=0;$displayClock=[Diagnostics.Stopwatch]::StartNew();$lastUi=-1000L
    foreach ($block in @($blocks | Sort-Object { [long]$_.Start })) {
        $index++
        if($displayClock.ElapsedMilliseconds-$lastUi -ge 1000){Write-Progress -Id 1 -Activity 'HX2000 offline analysis' -Status ('Checking block {0}/{1}' -f $index,$blocks.Count);$lastUi=$displayClock.ElapsedMilliseconds}
        $start = ConvertTo-HxInteger $block.Start; $end = ConvertTo-HxInteger $block.End
        $length = ConvertTo-HxInteger $block.Length 1024
        if (-not $regionMap.ContainsKey($block.Region) -or $end -le $start -or $end - $start -ne $length -or $start -lt $lastEnd -or
            $start -lt $regionMap[$block.Region].Start -or $end -gt $regionMap[$block.Region].End -or $block.Status -notin @('Read','Missing')) { throw 'Invalid/overlapping memory blocks.' }
        $lastEnd = $end
        if ($block.Status -ne 'Read') { continue }
        try {
            if ($block.File -notmatch '^memory[/\\][A-Za-z0-9_]+\.bin$' -or $block.Sha256 -notmatch '^[a-fA-F0-9]{64}$') { throw 'Invalid block filename/hash.' }
            $path = Get-HxLocalFile $root $block.File
            if ((Get-Item -LiteralPath $path).Length -ne $length -or (Get-HxSha256 $path) -cne $block.Sha256.ToLowerInvariant()) { throw 'Length/SHA256 mismatch.' }
            $bytes = [IO.File]::ReadAllBytes($path)
            # Hash the bytes actually consumed as well, guarding a file change during input reads.
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $digest = ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
            if ($digest -cne $block.Sha256.ToLowerInvariant()) { throw 'Block changed while reading.' }
            $verified.Add([pscustomobject]@{Region=$block.Region;Start=$start;End=$end;Bytes=$bytes}); $read += $length
        } catch { $issues.Add(('Block 0x{0:X8} excluded: {1}' -f $start, $_.Exception.Message)) }
    }
    $missing = New-Object 'System.Collections.Generic.List[object]'
    foreach ($region in $regions) {
        $cursor = [long]$region.Start
        foreach ($block in @($verified | Where-Object { $_.Region -eq $region.Name })) {
            if ($block.Start -gt $cursor) { $missing.Add([ordered]@{Region=$region.Name;Start=$cursor;End=$block.Start}) }
            $cursor = $block.End
        }
        if ($cursor -lt $region.End) { $missing.Add([ordered]@{Region=$region.Name;Start=$cursor;End=$region.End}) }
    }
    if ($read -ne $planned) { $issues.Add(('Verified RAM is incomplete: {0}/{1} bytes.' -f $read,$planned)) }
    if ($manifest.ReadRamBytes -ne $read) { $issues.Add('Manifest byte count differs from the verified files.') }
    $raw = Read-HxSmallJson (Get-HxLocalFile $root 'registers.json') 1048576
    if ($raw.SchemaVersion -ne 1) { throw 'Unsupported register schema.' }
    $map = @{}
    foreach ($item in @($raw.Pc) + @($raw.Gpr) + @($raw.Csrs)) {
        if ($null -eq $item) { continue }
        if ($map.ContainsKey($item.Name) -or $item.Name -notmatch '^(pc|x(?:[0-9]|[12][0-9]|3[01])|mstatus|mie|mtvec|mepc|mcause|mtval|mip)$' -or
            $item.Status -notin @('Read','Missing','NotAttempted')) { throw 'Invalid/duplicate register record.' }
        $value = $null
        if ($item.Status -eq 'Read') {
            try {
                $value = ConvertTo-HxInteger $item.Value 4294967295L
                if ($item.Hex -cnotmatch '^0x[0-9a-fA-F]{8}$' -or [Convert]::ToInt64($item.Hex.Substring(2),16) -ne $value -or ($item.Name -eq 'x0' -and $value -ne 0)) { throw 'Invalid register value.' }
            } catch { $issues.Add('Register ' + $item.Name + ' excluded: ' + $_.Exception.Message); $value = $null }
        }
        $map[$item.Name] = [pscustomobject]@{Name=$item.Name;Status=$(if ($null -ne $value) {'Read'} else {$item.Status});Value=$value;Hex=$(if ($null -ne $value) {'0x{0:X8}' -f $value} else {$null})}
        if ($null -eq $value -and $item.Status -eq 'Read') { $map[$item.Name].Status='Invalid' }
    }
    $expected = @('pc') + @(0..31 | ForEach-Object { 'x' + $_ }) + @('mstatus','mie','mtvec','mepc','mcause','mtval','mip')
    foreach ($name in $expected) {
        if (-not $map.ContainsKey($name)) { $map[$name]=[pscustomobject]@{Name=$name;Status='NotAttempted';Value=$null;Hex=$null} }
    }
    $missingRegisters = @($expected | Where-Object { $null -eq $map[$_].Value }).Count
    if ($missingRegisters -gt 0) { $issues.Add("Unavailable registers: $missingRegisters.") }
    return [pscustomobject]@{Root=$root;Manifest=$manifest;ManifestSha256=(Get-HxSha256 (Join-Path $root 'manifest.json'));
        Regions=$regions;Blocks=$verified;Missing=$missing;Planned=$planned;Read=$read;Registers=$map;RegisterOrder=$expected;Issues=$issues}
}

function Read-HxSnapshotBytes($Snapshot, [long]$Address, [int]$Length) {
    $bytes = New-Object 'System.Collections.Generic.List[byte]'
    $cursor = $Address; $end = $Address + $Length
    foreach ($block in $Snapshot.Blocks) {
        if ($block.End -le $cursor) { continue }
        if ($block.Start -gt $cursor -or $cursor -ge $end) { break }
        $take = [int][Math]::Min($end - $cursor, $block.End - $cursor)
        for ($i=0; $i -lt $take; $i++) { $bytes.Add($block.Bytes[[int]($cursor - $block.Start) + $i]) }
        $cursor += $take
    }
    if ($cursor -ne $end) { return $null }
    return ,$bytes.ToArray()
}

function Write-HxOfflineCore($Snapshot, [string]$Path, [uint32]$Flags = 3) {
    $hasRegisters = @(@('pc') + @(1..31 | ForEach-Object { 'x' + $_ }) | Where-Object { $null -eq $Snapshot.Registers[$_].Value }).Count -eq 0
    $segments = New-Object 'System.Collections.Generic.List[object]'
    foreach ($block in $Snapshot.Blocks) {
        if ($segments.Count -gt 0 -and $segments[$segments.Count-1].End -eq $block.Start) {
            $segment=$segments[$segments.Count-1]; $segment.Stream.Write($block.Bytes,0,$block.Bytes.Length); $segment.End=$block.End
        } else {
            $stream=New-Object IO.MemoryStream; $stream.Write($block.Bytes,0,$block.Bytes.Length)
            $segments.Add([pscustomobject]@{Start=$block.Start;End=$block.End;Stream=$stream})
        }
    }
    $file=$null; $writer=$null
    try {
        $count=$segments.Count + [int]$hasRegisters
        if ($count -eq 0) { return $false }
        $offset=52 + 32*$count
        $file=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
        $writer=New-Object IO.BinaryWriter($file)
        $writer.Write([byte[]]@(127,69,76,70,1,1,1,3,0,0,0,0,0,0,0,0))
        $writer.Write([uint16]4); $writer.Write([uint16]243); $writer.Write([uint32]1)
        $writer.Write([uint32]0); $writer.Write([uint32]52); $writer.Write([uint32]0); $writer.Write($Flags)
        $writer.Write([uint16]52); $writer.Write([uint16]32); $writer.Write([uint16]$count)
        $writer.Write([uint16]0); $writer.Write([uint16]0); $writer.Write([uint16]0)
        if ($hasRegisters) {
            foreach ($word in @(4,$offset,0,0,224,224,0,4)) { $writer.Write([uint32]$word) }; $offset+=224
        }
        foreach ($segment in $segments) {
            $size=$segment.End-$segment.Start
            foreach ($word in @(1,$offset,$segment.Start,$segment.Start,$size,$size,6,1)) { $writer.Write([uint32]$word) }; $offset+=$size
        }
        if ($hasRegisters) {
            $writer.Write([uint32]5); $writer.Write([uint32]204); $writer.Write([uint32]1)
            $writer.Write([byte[]]@(67,79,82,69,0,0,0,0))
            $note=New-Object byte[] 204
            # No OS signal is asserted by this container; it is not evidence of a trap.
            [Array]::Copy([BitConverter]::GetBytes([uint32]1),0,$note,24,4)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$Snapshot.Registers.pc.Value),0,$note,72,4)
            for($i=1;$i -lt 32;$i++){[Array]::Copy([BitConverter]::GetBytes([uint32]$Snapshot.Registers['x'+$i].Value),0,$note,(72+4*$i),4)}
            $writer.Write($note)
        }
        foreach ($segment in $segments) { $writer.Write($segment.Stream.ToArray()) }
        return $hasRegisters
    } finally {
        if($null -ne $writer){$writer.Dispose()} elseif($null -ne $file){$file.Dispose()}
        foreach($segment in $segments){$segment.Stream.Dispose()}
    }
}
