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
            if ($trimmed -notmatch '^set\s+(ATTACH_TEMPLATE|ATTACH_TRANSPORT|ATTACH_SPEED_KHZ|ATTACH_ADAPTER_SERIAL|ATTACH_PASSWORD_FILE)\s+(?:"([A-Za-z0-9._:-]+)"|([A-Za-z0-9._:-]+))$') {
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
        try {
            $name = $values.ATTACH_PASSWORD_FILE
            if ($name -notmatch '^[A-Za-z0-9_][A-Za-z0-9_-]*\.psd1$') { throw 'Invalid filename.' }
            $secretPath = Join-Path (Split-Path $inputPath -Parent) $name
            $item = Get-Item -LiteralPath $secretPath -ErrorAction Stop
            if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $item.Length -gt 16384) { throw 'Invalid file.' }
            $secret = Import-PowerShellDataFile -LiteralPath $secretPath -ErrorAction Stop
            if ($secret.SchemaVersion -ne 1 -or $secret.Count -lt 2) { throw 'Invalid schema.' }
            foreach ($key in $secret.Keys) {
                if ($key -eq 'SchemaVersion') { continue }
                if ($key -cnotin @('Zone1','Zone2') -or @($secret[$key]).Count -ne 4) { throw 'Invalid zone.' }
                $words = @()
                foreach ($word in $secret[$key]) {
                    if ($word -isnot [string] -or $word -cnotmatch '^[0-9A-Fa-f]{8}$') { throw 'Invalid word.' }
                    $words += $word.ToUpperInvariant()
                }
                $passwords[$key] = $words
            }
        } catch { throw 'Invalid ATTACH_PASSWORD_FILE. Use a local sibling .psd1 with SchemaVersion=1 and Zone1/Zone2 arrays of four quoted 8-digit hex words (KEY0 to KEY3). Details withheld to protect credentials.' }
    }
    return [pscustomobject]@{ Profile=$profile; ConfigPath=$cfg; ProfilePath=$psd; InputPath=$inputPath;
        InputSha256=(Get-HxSha256 $inputPath); ConfigSha256=$selected.ConfigSha256; ProfileSha256=$selected.ProfileSha256;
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
