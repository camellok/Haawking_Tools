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
    . (Join-Path $PSScriptRoot 'internal/console_support.ps1')
    Import-Module (Join-Path $PSScriptRoot 'internal/analyze_support.psm1') -Force
    $result=Invoke-HxAnalyze @PSBoundParameters
    Write-HxConsoleLine ('Analysis status: '+$result.Status) (Get-HxStatusTone $result.Status)
    if($result.Output){Write-Host ('Report: '+(Join-Path $result.Output 'report.txt'))}
    if($result.Error){Write-HxConsoleLine ('Reason: '+$result.Error) 'Error'}
    exit $result.ExitCode
} catch {Write-Error -Message $_.Exception.Message -ErrorAction Continue;exit 2}
