function Get-HxSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
}

function Get-HxConfiguration([string]$Config) {
    $catalogPath = Join-Path $script:HxToolRoot 'configs/templates/catalog.json'
    $catalog = Get-Content -LiteralPath $catalogPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($catalog.SchemaVersion -ne 1) { throw 'Unsupported template catalog schema.' }
    $inputPath = (Resolve-Path -LiteralPath $Config -ErrorAction Stop).ProviderPath
    $userRoot = [IO.Path]::GetFullPath((Join-Path $script:HxToolRoot 'configs/user')) + [IO.Path]::DirectorySeparatorChar
    $entries = @($catalog.Templates)
    $selected = $null
    foreach ($entry in $entries) {
        if ($entry.Directory -notmatch '^hx[0-9]+$') { throw 'Invalid published template directory.' }
        $known = [IO.Path]::GetFullPath((Join-Path $script:HxToolRoot ('configs/templates/' + $entry.Directory + '/attach.cfg')))
        if ([string]::Equals($inputPath, $known, [StringComparison]::OrdinalIgnoreCase)) { $selected = $entry }
    }
    $values = @{}
    if ($null -eq $selected) {
        if (-not $inputPath.StartsWith($userRoot, [StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetExtension($inputPath) -ne '.cfg') {
            throw 'Choose a published attach.cfg or a restricted .cfg inside configs/user.'
        }
        foreach ($line in @(Get-Content -LiteralPath $inputPath -Encoding UTF8)) {
            $trimmed = $line.Trim()
            if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }
            if ($trimmed -notmatch '^set\s+(ATTACH_TEMPLATE|ATTACH_TRANSPORT|ATTACH_SPEED_KHZ|ATTACH_ADAPTER_SERIAL|ATTACH_PASSWORD_FILE|ATTACH_ZONE[12]_KEY[0-3])\s+(?:"([A-Za-z0-9._:-]+)"|([A-Za-z0-9._:-]+))$') {
                throw 'User config permits only documented literal set statements; it is never evaluated as Tcl.'
            }
            $key = $Matches[1]
            $value = if ($Matches[2]) { $Matches[2] } else { $Matches[3] }
            if ($values.ContainsKey($key)) { throw "Duplicate user config key: $key" }
            $values[$key] = $value
        }
        if (-not $values.ContainsKey('ATTACH_TEMPLATE')) { throw 'User config is missing ATTACH_TEMPLATE.' }
        $matchesById = @($entries | Where-Object { $_.TemplateId -ceq $values.ATTACH_TEMPLATE })
        if ($matchesById.Count -ne 1) { throw 'User config names an unknown template.' }
        $selected = $matchesById[0]
    }
    $folder = Join-Path $script:HxToolRoot ('configs/templates/' + $selected.Directory)
    $cfg = Join-Path $folder 'attach.cfg'
    $psd = Join-Path $folder 'capture.psd1'
    if ((Get-HxSha256 $cfg) -cne $selected.ConfigSha256 -or (Get-HxSha256 $psd) -cne $selected.ProfileSha256) {
        throw 'Published template was modified. Put supported overrides in configs/user instead.'
    }
    $profile = Import-PowerShellDataFile -LiteralPath $psd
    if ($profile.SchemaVersion -ne 1 -or $profile.Xlen -ne 32 -or $profile.ByteOrder -ne 'little' -or
        $profile.TemplateId -cne $selected.TemplateId -or $profile.OpenOcdConfig -ne 'attach.cfg' -or $profile.GprCount -ne 32) {
        throw 'Unsupported or inconsistent target profile.'
    }
    $names = @{}
    $lastEnd = 0L
    $total = 0L
    foreach ($region in $profile.RamRegions) {
        if ($region.Name -notmatch '^[a-z0-9_]+$' -or $names.ContainsKey($region.Name) -or
            $region.Start -lt $lastEnd -or $region.End -le $region.Start -or $region.End -gt 0x100000000L -or
            ($region.Start % 4) -ne 0 -or ($region.End % 4) -ne 0) { throw 'Invalid/overlapping SRAM metadata.' }
        $names[$region.Name] = $true
        $lastEnd = [long]$region.End
        $total += [long]$region.End - [long]$region.Start
    }
    if ($total -le 0 -or $total -gt 0x1000000) { throw 'Invalid total SRAM size.' }
    $csrNames = @{}
    foreach ($csr in $profile.Csrs) {
        if ($csr.Name -notmatch '^[a-z][a-z0-9_]*$' -or $csr.Number -lt 0 -or $csr.Number -gt 4095 -or $csrNames.ContainsKey($csr.Name)) {
            throw 'Invalid CSR metadata.'
        }
        $csrNames[$csr.Name] = $true
    }
    $transport = $profile.DefaultTransport
    $speed = [int]$profile.DefaultSpeedKHz
    $serial = ''
    if ($values.ContainsKey('ATTACH_TRANSPORT')) { $transport = $values.ATTACH_TRANSPORT }
    if ($profile.CandidateTransports -cnotcontains $transport) { throw 'Transport is not declared by this template.' }
    if ($values.ContainsKey('ATTACH_SPEED_KHZ')) {
        if ($values.ATTACH_SPEED_KHZ -notmatch '^[0-9]{1,5}$') { throw 'Speed must be a decimal integer.' }
        $speed = [int]$values.ATTACH_SPEED_KHZ
    }
    if ($speed -lt 1 -or $speed -gt 5000) { throw 'Speed must be between 1 and 5000 kHz.' }
    if ($values.ContainsKey('ATTACH_ADAPTER_SERIAL')) { $serial = $values.ATTACH_ADAPTER_SERIAL }
    $passwords = @{}
    if ($values.ContainsKey('ATTACH_PASSWORD_FILE')) {
        throw 'ATTACH_PASSWORD_FILE is no longer supported. Put ATTACH_ZONE1_KEY0..3 / ATTACH_ZONE2_KEY0..3 directly in the user cfg.'
    }
    foreach ($zone in 1..2) {
        $words = @()
        foreach ($word in 0..3) {
            $key = 'ATTACH_ZONE{0}_KEY{1}' -f $zone,$word
            if (-not $values.ContainsKey($key)) { continue }
            if ($values[$key] -notmatch '^(?:0[xX])?([0-9A-Fa-f]{8})$') {
                throw ('Invalid ' + $key + ': use exactly eight hexadecimal digits, optionally prefixed with 0x. Value withheld.')
            }
            $words += $Matches[1].ToUpperInvariant()
        }
        if ($words.Count -notin @(0,4)) { throw ('Zone' + $zone + ' requires all four KEY0..3 fields, or none.') }
        if ($words.Count -eq 4) { $passwords['Zone' + $zone] = $words }
    }
    # Reconstruct only validated public fields. Never archive the source file,
    # its comments, or a hash of password-bearing bytes.
    $publicLines = @('# Sanitized configuration. Passwords and source comments omitted.',
        ('set ATTACH_TEMPLATE ' + $profile.TemplateId), ('set ATTACH_TRANSPORT ' + $transport), ('set ATTACH_SPEED_KHZ ' + $speed))
    if ($serial -ne '') { $publicLines += 'set ATTACH_ADAPTER_SERIAL ' + $serial }
    $sanitizedInput = ($publicLines -join "`n") + "`n"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $publicHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($sanitizedInput)))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    return [pscustomobject]@{ Profile=$profile; ConfigPath=$cfg; ProfilePath=$psd; InputPath=$inputPath;
        InputSha256=$publicHash; SanitizedInput=$sanitizedInput; InputFingerprintScope='SanitizedConfiguration'; ConfigSha256=$selected.ConfigSha256; ProfileSha256=$selected.ProfileSha256;
        Transport=$transport; SpeedKHz=$speed; Serial=$serial; TotalBytes=$total; Passwords=$passwords }
}

function Get-HxTools {
    $root = [Environment]::GetEnvironmentVariable('HAAWKING_IDE_ROOT')
    if ([string]::IsNullOrWhiteSpace($root)) { throw 'Set HAAWKING_IDE_ROOT to your IDE installation before capture.' }
    $root = (Resolve-Path -LiteralPath $root -ErrorAction Stop).ProviderPath
    $openocd = Join-Path $root 'haawking-tools/openocd/bin/openocd.exe'
    $gdb = Join-Path $root 'haawking-tools/compiler/haawking-elf-gcc/bin/haawking-elf-gdb.exe'
    foreach ($path in @($openocd, $gdb)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required vendor tool is missing: $path" }
    }
    return [pscustomobject]@{ IdeRoot=$root; OpenOcd=$openocd; Gdb=$gdb }
}

function Get-HxPorts {
    $listeners = @()
    try {
        foreach ($i in 1..2) {
            $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
            $listener.Start()
            $listeners += $listener
        }
        return @($listeners | ForEach-Object { $_.LocalEndpoint.Port })
    }
    finally { foreach ($listener in $listeners) { $listener.Stop() } }
}

function Write-HxJson([string]$Path, $Value) {
    $temp = $Path + '.tmp'
    $json = $Value | ConvertTo-Json -Depth 16
    [IO.File]::WriteAllText($temp, $json + "`n", (New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
    else { [IO.File]::Move($temp, $Path) }
}
