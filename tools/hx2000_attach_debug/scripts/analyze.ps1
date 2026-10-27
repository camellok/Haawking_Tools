[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Capture,
    [string]$Elf,
    [string[]]$Variable=@(),
    [string]$VariableFile,
    [switch]$ElfMatchConfirmed,
    [string]$Output
)
$ErrorActionPreference='Stop'
try {
    Import-Module (Join-Path $PSScriptRoot 'internal/analyze_support.psm1') -Force
    $result=Invoke-HxAnalyze @PSBoundParameters
    Write-Host ('Analysis status: '+$result.Status)
    if($result.Output){Write-Host ('Report: '+(Join-Path $result.Output 'report.txt'))}
    if($result.Error){Write-Host ('Reason: '+$result.Error)}
    exit $result.ExitCode
} catch {Write-Error -Message $_.Exception.Message -ErrorAction Continue;exit 2}
