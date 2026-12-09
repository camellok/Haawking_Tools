#requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ProjectRoot)
. (Join-Path $PSScriptRoot 'internal/common.ps1')
try { Write-HdeJson (Get-HdeProject $ProjectRoot) }
catch { Write-HdeJson (Get-HdeFailure $_); exit 1 }
