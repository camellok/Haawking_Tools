function Read-HxElf([string]$Path) {
    $path=(Resolve-Path -LiteralPath $Path).ProviderPath
    if ((Get-Item -LiteralPath $path).Length -gt 134217728) { throw 'ELF exceeds the supported 128 MiB size.' }
    $bytes=[IO.File]::ReadAllBytes($path)
    if($bytes.Length -lt 52 -or [Text.Encoding]::ASCII.GetString($bytes,0,4) -cne ([char]127+'ELF') -or
        $bytes[4] -ne 1 -or $bytes[5] -ne 1 -or $bytes[6] -ne 1 -or [BitConverter]::ToUInt16($bytes,16) -ne 2 -or
        [BitConverter]::ToUInt16($bytes,18) -ne 243 -or [BitConverter]::ToUInt32($bytes,20) -ne 1) { throw 'Expected a little-endian RV32 executable ELF.' }
    $phoff=[long][BitConverter]::ToUInt32($bytes,28); $shoff=[long][BitConverter]::ToUInt32($bytes,32)
    $phsize=[BitConverter]::ToUInt16($bytes,42); $phcount=[BitConverter]::ToUInt16($bytes,44)
    $shsize=[BitConverter]::ToUInt16($bytes,46); $shcount=[BitConverter]::ToUInt16($bytes,48)
    if($phsize -ne 32 -or $phcount -gt 1024 -or $phoff+32L*$phcount -gt $bytes.Length -or
        $shsize -ne 40 -or $shcount -eq 0 -or $shcount -gt 16384 -or $shoff+40L*$shcount -gt $bytes.Length){throw 'Unsupported/malformed ELF tables.'}
    $loads=New-Object 'System.Collections.Generic.List[object]'
    for($i=0;$i -lt $phcount;$i++) {
        $p=[int]($phoff+32L*$i)
        if([BitConverter]::ToUInt32($bytes,$p) -ne 1){continue}
        $offset=[long][BitConverter]::ToUInt32($bytes,$p+4);$start=[long][BitConverter]::ToUInt32($bytes,$p+8)
        $size=[long][BitConverter]::ToUInt32($bytes,$p+16);$mem=[long][BitConverter]::ToUInt32($bytes,$p+20)
        if($offset+$size -gt $bytes.Length -or $size -gt $mem -or $start+$mem -gt 0x100000000L){throw 'Malformed ELF load segment.'}
        $loads.Add([pscustomobject]@{Start=$start;End=($start+$mem);Flags=[BitConverter]::ToUInt32($bytes,$p+24)})
    }
    $sections=New-Object 'System.Collections.Generic.List[object]'
    for($i=0;$i -lt $shcount;$i++) {
        $p=[int]($shoff+40L*$i)
        $section=[pscustomobject]@{Type=[BitConverter]::ToUInt32($bytes,$p+4);Flags=[BitConverter]::ToUInt32($bytes,$p+8);
            Address=[long][BitConverter]::ToUInt32($bytes,$p+12);Offset=[long][BitConverter]::ToUInt32($bytes,$p+16);
            Size=[long][BitConverter]::ToUInt32($bytes,$p+20);Link=[BitConverter]::ToUInt32($bytes,$p+24);EntrySize=[BitConverter]::ToUInt32($bytes,$p+36)}
        if(($section.Type -ne 8 -and $section.Offset+$section.Size -gt $bytes.Length) -or $section.Address+$section.Size -gt 0x100000000L){throw 'Malformed ELF section.'}
        $sections.Add($section)
    }
    $symbols=New-Object 'System.Collections.Generic.List[object]'
    foreach($section in $sections) {
        if($section.Type -notin @(2,11)){continue}
        if($section.EntrySize -ne 16 -or ($section.Size%16) -ne 0 -or $section.Link -ge $sections.Count -or $section.Size/16 -gt 262144){throw 'Malformed/oversized ELF symbol table.'}
        $strings=$sections[[int]$section.Link]
        if($strings.Type -ne 3){throw 'Missing ELF string table.'}
        $sourceFile=''
        for($p=$section.Offset;$p -lt $section.Offset+$section.Size;$p+=16) {
            $nameOffset=[long][BitConverter]::ToUInt32($bytes,[int]$p)
            if($nameOffset -ge $strings.Size){throw 'Invalid ELF symbol name offset.'}
            $start=[int]($strings.Offset+$nameOffset);$end=$start
            while($end -lt $strings.Offset+$strings.Size -and $bytes[$end] -ne 0 -and $end-$start -le 4096){$end++}
            if($end -ge $strings.Offset+$strings.Size -or $end-$start -gt 4096){throw 'Invalid ELF symbol name.'}
            $name=[Text.Encoding]::UTF8.GetString($bytes,$start,$end-$start)
            $info=$bytes[[int]$p+12];$kind=$info -band 15
            if($kind -eq 4){$sourceFile=$name;continue}
            $index=[BitConverter]::ToUInt16($bytes,[int]$p+14)
            if($kind -notin @(0,1,2) -or $index -eq 0 -or $index -ge $sections.Count){continue}
            $value=[long][BitConverter]::ToUInt32($bytes,[int]$p+4);$size=[long][BitConverter]::ToUInt32($bytes,[int]$p+8)
            if($value+$size -gt 0x100000000L){throw 'Invalid ELF symbol extent.'}
            if($kind -eq 0) {
                # Vendor assembly can provide a sized global code label without STT_FUNC.
                $codeSection=$sections[[int]$index]
                if($name -eq '' -or $size -eq 0 -or ($info -shr 4) -notin @(1,2) -or
                    ($codeSection.Flags -band 4) -eq 0 -or $value -lt $codeSection.Address -or
                    $value+$size -gt $codeSection.Address+$codeSection.Size){continue}
            }
            $symbols.Add([pscustomobject]@{Name=$name;Address=$value;Size=$size;Kind=$kind;Binding=($info -shr 4);File=$(if(($info -shr 4) -eq 0){$sourceFile}else{''})})
        }
    }
    return [pscustomobject]@{Path=$path;Sha256=(Get-HxSha256 $path);Flags=[BitConverter]::ToUInt32($bytes,36);Loads=$loads;Sections=$sections;Symbols=$symbols}
}

function Get-HxFunction($Elf, [long]$Address) {
    $matches=@($Elf.Symbols | Where-Object { $_.Kind -eq 2 -and $_.Size -gt 0 -and $Address -ge $_.Address -and $Address -lt ($_.Address+$_.Size) } | Sort-Object { $_.Size })
    if($matches.Count -eq 0) {
        $matches=@($Elf.Symbols | Where-Object { $_.Kind -eq 0 -and $Address -ge $_.Address -and $Address -lt ($_.Address+$_.Size) } | Sort-Object { $_.Size })
    }
    if($matches.Count -eq 0){return [ordered]@{Address=('0x{0:X8}' -f $Address);Function=$null;Offset=$null;Status='NoFunctionSymbol'}}
    return [ordered]@{Address=('0x{0:X8}' -f $Address);Function=$matches[0].Name;Offset=($Address-$matches[0].Address);Status=$(if($matches[0].Kind -eq 0){'ExecutableSymbol'}else{'Symbolized'})}
}

function ConvertTo-HxMiQuoted([string]$Text) { return '"'+$Text.Replace('\','\\').Replace('"','\"').Replace("`r",'\r').Replace("`n",'\n')+'"' }

# Parse only the MI value grammar: tuples, lists and escaped strings. Never evaluate tool output as code.
function Read-HxMiValue($State) {
    $text=$State.Text
    if($State.Pos -ge $text.Length){throw 'Truncated MI value.'}
    $ch=$text[$State.Pos];$State.Pos++
    if($ch -eq '"') {
        $start=$State.Pos
        while($State.Pos -lt $text.Length -and $text[$State.Pos] -ne '"') {if($text[$State.Pos] -eq '\'){$State.Pos++};$State.Pos++}
        if($State.Pos -ge $text.Length){throw 'Unterminated MI string.'}
        $value=ConvertFrom-HxCString $text.Substring($start,$State.Pos-$start);$State.Pos++;return $value
    }
    if($ch -notin @('{','[')){throw 'Unsupported MI value.'}
    $close=if($ch -eq '{'){'}'}else{']'}
    $map=@{};$list=New-Object 'System.Collections.Generic.List[object]'
    $State.Depth++;if($State.Depth -gt 32){throw 'MI nesting limit exceeded.'}
    while($State.Pos -lt $text.Length -and $text[$State.Pos] -ne $close) {
        $key=$null
        if($text[$State.Pos] -match '[A-Za-z_]') {
            $start=$State.Pos
            while($State.Pos -lt $text.Length -and $text[$State.Pos] -match '[A-Za-z0-9_-]'){$State.Pos++}
            if($State.Pos -ge $text.Length -or $text[$State.Pos] -ne '='){throw 'Invalid MI key.'}
            $key=$text.Substring($start,$State.Pos-$start);$State.Pos++
        }
        $value=Read-HxMiValue $State
        if($ch -eq '{') {if($null -eq $key -or $map.ContainsKey($key)){throw 'Invalid MI tuple.'};$map[$key]=$value}
        else {if($null -ne $key){$list.Add(@{$key=$value})}else{$list.Add($value)}}
        if($State.Pos -lt $text.Length -and $text[$State.Pos] -eq ','){$State.Pos++}
        elseif($State.Pos -ge $text.Length -or $text[$State.Pos] -ne $close){throw 'Invalid MI separator.'}
    }
    if($State.Pos -ge $text.Length){throw 'Truncated MI container.'};$State.Pos++;$State.Depth--
    if($ch -eq '{'){return ,$map};return ,$list.ToArray()
}

function ConvertFrom-HxMiPayload([string]$Payload) {
    $state=@{Text=('{'+$Payload+'}');Pos=0;Depth=0}
    $value=Read-HxMiValue $state
    if($state.Pos -ne $state.Text.Length){throw 'Trailing MI data.'}
    return ,$value
}
