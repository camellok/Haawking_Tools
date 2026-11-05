param([Parameter(Mandatory)][string]$OutputRoot)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
if (Test-Path $OutputRoot) { throw 'Use a new output directory.' }
$null = New-Item -ItemType Directory -Path $OutputRoot
$OutputRoot = (Resolve-Path $OutputRoot).Path
$tool = Join-Path $OutputRoot 'tool'
$null = New-Item -ItemType Directory -Path $tool
foreach ($folder in @('scripts','configs')) { Copy-Item (Join-Path $repo ('tools/hx2000_attach_debug/' + $folder)) $tool -Recurse }
$module = Import-Module (Join-Path $tool 'scripts/internal/capture_support.psm1') -Force -PassThru
$old = $env:HAAWKING_IDE_ROOT
$env:HAAWKING_IDE_ROOT = 'D:\Haawking-IDE-2.3.17'
$cfg = Join-Path $tool 'configs/user/board.cfg'
$secret = Join-Path $tool 'configs/user/password.psd1'
$good = "@{SchemaVersion=1;Zone1=@('DEADBEEF','10203040','50607080','ABCDEF12')}"
$cases = @(
    @{Name='valid'; Data=$good; Pass=$true}
    @{Name='placeholder'; Data="@{SchemaVersion=1;Zone1=@('KEY0_HERE','00000000','00000000','00000000')}"; Pass=$false}
    @{Name='numeric'; Data="@{SchemaVersion=1;Zone1=@(1,2,3,4)}"; Pass=$false}
    @{Name='short'; Data="@{SchemaVersion=1;Zone1=@('DEADBEEF','10203040','50607080')}"; Pass=$false}
    @{Name='unknown_zone'; Data="@{SchemaVersion=1;Zone3=@('DEADBEEF','10203040','50607080','ABCDEF12')}"; Pass=$false}
    @{Name='unknown_schema'; Data=$good.Replace('SchemaVersion=1','SchemaVersion=2'); Pass=$false}
    @{Name='no_zone'; Data='@{SchemaVersion=1}'; Pass=$false}
    @{Name='syntax_error'; Data="@{SchemaVersion=1;Zone1=@('DEADBEEF'"; Pass=$false}
    @{Name='executable'; Data='@{SchemaVersion=1;Zone1=(Get-Process)}'; Pass=$false}
    @{Name='missing_file'; Data=$good; Reference='missing.psd1'; Pass=$false}
    @{Name='traversal'; Data=$good; Reference='../password.psd1'; Pass=$false}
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
            if (-not $match.Success -or $profile.Security.ZsbReadOffsets -notcontains [Convert]::ToInt32($match.Groups[1].Value,16)) { throw ('SDK password offset mismatch: ' + $chip) }
        }
        for ($i=1; $i -le 3; $i++) {
            $match = [regex]::Match($registerHeader, ('#define\s+DCSM_O_(?:B0_)?Z1OTP_LINKPOINTER' + $i + '\s+0x([0-9a-fA-F]+)U'))
            if (-not $match.Success -or $profile.Security.OtpLinkOffsets[$i-1] -ne [Convert]::ToInt32($match.Groups[1].Value,16)) { throw ('SDK OTP link offset mismatch: ' + $chip) }
        }
        $results += @{Name=($chip + '_sdk_constants'); Pass=$true}
    }
    & $module { $script:HxProcessFactory = { throw 'PrepareOnly started a backend.' } }
    foreach ($case in $cases) {
        $reference = if ($case.ContainsKey('Reference')) {$case.Reference} else {'password.psd1'}
        [IO.File]::WriteAllText($cfg, "set ATTACH_TEMPLATE hx280025_edd`nset ATTACH_PASSWORD_FILE $reference`n")
        [IO.File]::WriteAllText($secret, $case.Data)
        $result = Invoke-HxCapture -Config $cfg -PrepareOnly
        if (($result.ExitCode -eq 0) -ne $case.Pass) { throw ('Unexpected config result: ' + $case.Name) }
        if (($result | ConvertTo-Json -Depth 10) -match 'DEADBEEF|10203040|50607080|ABCDEF12') { throw 'Credential leaked into preflight result.' }
        $results += @{Name=$case.Name; Pass=$true}
    }
} finally { $env:HAAWKING_IDE_ROOT = $old; Remove-Module $module }
@{Pass=$true; PowerShell=$PSVersionTable.PSVersion.ToString(); Cases=$results} | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $OutputRoot 'result.json') -Encoding UTF8
Write-Host ('PASS: {0} credential input cases, no hardware access.' -f $results.Count)
