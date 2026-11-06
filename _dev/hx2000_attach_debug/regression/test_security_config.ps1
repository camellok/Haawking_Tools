param([Parameter(Mandatory)][string]$OutputRoot)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
if (Test-Path $OutputRoot) { throw 'Use a new output directory.' }
$null = New-Item -ItemType Directory -Path $OutputRoot
$OutputRoot = (Resolve-Path $OutputRoot).Path
$tool = Join-Path $OutputRoot 'tool'
$null = New-Item -ItemType Directory -Path $tool
# Copy maintained inputs only; never duplicate the user's real credentials into fixtures.
Copy-Item -LiteralPath (Join-Path $repo 'tools/hx2000_attach_debug/scripts') -Destination $tool -Recurse
$null=New-Item -ItemType Directory -Path (Join-Path $tool 'configs/user') -Force
Copy-Item -LiteralPath (Join-Path $repo 'tools/hx2000_attach_debug/configs/templates') -Destination (Join-Path $tool 'configs') -Recurse
$module = Import-Module (Join-Path $tool 'scripts/internal/capture_support.psm1') -Force -PassThru
$old = $env:HAAWKING_IDE_ROOT
$env:HAAWKING_IDE_ROOT = 'D:\Haawking-IDE-2.3.17'
$cfg = Join-Path $tool 'configs/user/board.cfg'
$good = "set ATTACH_ZONE1_KEY0 DEADBEEF`nset ATTACH_ZONE1_KEY1 10203040`nset ATTACH_ZONE1_KEY2 50607080`nset ATTACH_ZONE1_KEY3 ABCDEF12`n"
$cases = @(
    @{Name='valid'; Data=$good; Pass=$true}
    @{Name='valid_prefixed'; Data=$good.Replace(' DEADBEEF',' 0xDEADBEEF'); Pass=$true}
    @{Name='valid_quoted'; Data=$good.Replace(' DEADBEEF',' "DEADBEEF"'); Pass=$true}
    @{Name='valid_zone2'; Data=$good.Replace('ZONE1','ZONE2'); Pass=$true}
    @{Name='valid_both_zones'; Data=($good+$good.Replace('ZONE1','ZONE2')); Pass=$true}
    @{Name='no_password'; Data=''; Pass=$true}
    @{Name='placeholder'; Data=$good.Replace('DEADBEEF','KEY0_HERE'); Pass=$false}
    @{Name='non_hex'; Data=$good.Replace('DEADBEEF','DEADBEEX'); Pass=$false}
    @{Name='too_long'; Data=$good.Replace('DEADBEEF','DEADBEEF0'); Pass=$false}
    @{Name='too_short'; Data=$good.Replace('DEADBEEF','DEADBEE'); Pass=$false}
    @{Name='negative'; Data=$good.Replace('DEADBEEF','-0000001'); Pass=$false}
    @{Name='partial'; Data=$good.Replace("set ATTACH_ZONE1_KEY3 ABCDEF12`n",''); Pass=$false}
    @{Name='duplicate'; Data=($good+"set ATTACH_ZONE1_KEY0 DEADBEEF`n"); Pass=$false}
    @{Name='unknown_zone'; Data=$good.Replace('ZONE1','ZONE3'); Pass=$false}
    @{Name='unknown_word'; Data=$good.Replace('KEY3','KEY4'); Pass=$false}
    @{Name='executable'; Data='set ATTACH_ZONE1_KEY0 [expr 1+1]'; Pass=$false}
    @{Name='old_file_reference'; Data='set ATTACH_PASSWORD_FILE password.psd1'; Pass=$false}
)
$results = @()
try {
    # Independent SDK constants: do not merely mirror the host implementation in a mock.
    foreach ($chip in @('hx280025','hx2800137')) {
        $profile = Import-PowerShellDataFile (Join-Path $tool ('configs/templates/' + $chip + '/capture.psd1'))
        $driver = if ($chip -eq 'hx280025') {'haawking-dsc280025_edd-board'} else {'haawking-dsc2800137_ede-board'}
        $sdkRoot = Join-Path $repo ('tools/hx2000_attach_debug/demos/' + $chip + '_attach_demo/haawking-drivers/' + $driver)
        $header = [IO.File]::ReadAllText((Join-Path $sdkRoot 'dcsm.h'))
        $registerHeader = [IO.File]::ReadAllText((Join-Path $sdkRoot 'inc/hw_dcsm.h'))
        for ($i=0; $i -lt 4; $i++) {
            $match = [regex]::Match($header, ('#define\s+DCSM_O_Z1_CSMPSWD' + $i + '\s+0x([0-9a-fA-F]+)U'))
            if (-not $match.Success -or $profile.Security.ZsbPasswordOffsets[$i] -ne [Convert]::ToInt32($match.Groups[1].Value,16)) { throw ('SDK password offset mismatch: ' + $chip) }
        }
        for ($i=1; $i -le 3; $i++) {
            $match = [regex]::Match($registerHeader, ('#define\s+DCSM_O_(?:B0_)?Z1OTP_LINKPOINTER' + $i + '\s+0x([0-9a-fA-F]+)U'))
            if (-not $match.Success -or $profile.Security.OtpLinkOffsets[$i-1] -ne [Convert]::ToInt32($match.Groups[1].Value,16)) { throw ('SDK OTP link offset mismatch: ' + $chip) }
        }
        if($chip -eq 'hx2800137') {
            # The native host sequence loads different config fields per zone.
            # This table is independent of the profile under test.
            $expectedZone1=@(0x10,0x14,0x18,0x1c,0x28,0x2c,0x30,0x38,0x3c)
            $expectedZone2=@(0x10,0x14,0x18,0x1c,0x28,0x2c,0x30)
            if(($profile.Security.Zones[0].ZsbConfigOffsets -join ',') -ne ($expectedZone1 -join ',') -or
               ($profile.Security.Zones[1].ZsbConfigOffsets -join ',') -ne ($expectedZone2 -join ',') -or
               -not $profile.Security.ReloadOtpLinkPointersBeforePassword){throw 'HX2800137 native host initialization metadata mismatch.'}
        }
        $results += @{Name=($chip + '_sdk_constants'); Pass=$true}
    }
    & $module { $script:HxProcessFactory = { throw 'PrepareOnly started a backend.' } }
    foreach ($case in $cases) {
        [IO.File]::WriteAllText($cfg, "set ATTACH_TEMPLATE hx280025_edd`n"+$case.Data+"# DEADBEEF comment must be omitted`n")
        $result = Invoke-HxCapture -Config $cfg -PrepareOnly
        if (($result.ExitCode -eq 0) -ne $case.Pass) { throw ('Unexpected config result: ' + $case.Name) }
        if (($result | ConvertTo-Json -Depth 10) -match 'DEADBEEF|10203040|50607080|ABCDEF12') { throw 'Credential leaked into preflight result.' }
        if($case.Pass) {
            $public = & $module {param($Path) $c=Get-HxConfiguration $Path; return @{Text=$c.SanitizedInput;Hash=$c.InputSha256;Scope=$c.InputFingerprintScope}} $cfg
            if($public.Text -match 'DEADBEEF|10203040|50607080|ABCDEF12|ATTACH_ZONE[12]_KEY|comment must' -or $public.Scope -ne 'SanitizedConfiguration'){throw 'Source credentials or comments leaked into public configuration.'}
        }
        $results += @{Name=$case.Name; Pass=$true}
    }
    [IO.File]::WriteAllText($cfg,"set ATTACH_TEMPLATE hx280025_edd`n"+$good)
    $first=& $module {param($Path) $c=Get-HxConfiguration $Path; return @{Hash=$c.InputSha256;Text=$c.SanitizedInput}} $cfg
    $rawFirst=(Get-FileHash -LiteralPath $cfg).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText($cfg,"set ATTACH_TEMPLATE hx280025_edd`n"+$good.Replace('DEADBEEF','89ABCDEF'))
    $second=& $module {param($Path) $c=Get-HxConfiguration $Path; return @{Hash=$c.InputSha256;Text=$c.SanitizedInput}} $cfg
    $rawSecond=(Get-FileHash -LiteralPath $cfg).Hash.ToLowerInvariant()
    if($first.Hash -cne $second.Hash -or $first.Text -cne $second.Text -or $first.Hash -eq $rawFirst -or $second.Hash -eq $rawSecond -or $rawFirst -eq $rawSecond){throw 'Configuration fingerprint depends on password bytes.'}
    [IO.File]::AppendAllText($cfg,"set ATTACH_SPEED_KHZ 500`n")
    $third=& $module {param($Path) (Get-HxConfiguration $Path).InputSha256} $cfg
    if($third -eq $second.Hash){throw 'Configuration fingerprint ignores public connection parameters.'}
    $results += @{Name='public_fingerprint_excludes_passwords';Pass=$true}
} finally { $env:HAAWKING_IDE_ROOT = $old; Remove-Module $module }
@{Pass=$true; PowerShell=$PSVersionTable.PSVersion.ToString(); Cases=$results} | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $OutputRoot 'result.json') -Encoding UTF8
Write-Host ('PASS: {0} credential input cases, no hardware access.' -f $results.Count)
