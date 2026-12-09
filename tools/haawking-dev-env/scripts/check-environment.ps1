#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectRoot,
    [string]$RegistryPath, [string]$Toolchain, [string]$Configuration
)
. (Join-Path $PSScriptRoot 'internal/common.ps1')
try {
    $info = Resolve-HdeEnvironment $ProjectRoot $RegistryPath $Toolchain $Configuration
    $null = Get-HdeInputs $info
    Write-HdeJson $info
}
catch { Write-HdeJson (Get-HdeFailure $_); exit 1 }
