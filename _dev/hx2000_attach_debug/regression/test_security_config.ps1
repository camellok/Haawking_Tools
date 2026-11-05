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
