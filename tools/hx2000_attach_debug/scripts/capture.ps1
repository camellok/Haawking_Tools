[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Config,
    [string]$Output,
    [ValidateRange(1, 3600)][int]$NoProgressTimeoutSeconds = 120,
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
try {
    . (Join-Path $PSScriptRoot 'internal/console_support.ps1')
    Import-Module (Join-Path $PSScriptRoot 'internal/capture_support.psm1') -Force
    $result = Invoke-HxCapture @PSBoundParameters
    if ($PrepareOnly -and $result.ExitCode -eq 0) { $result.Plan | ConvertTo-Json -Depth 6 }
    else {
        Write-HxConsoleLine ('Capture status: ' + $result.Status) (Get-HxStatusTone $result.Status)
        if ($result.Output) { Write-Host ('Files: ' + $result.Output) }
        if ($result.Error) { Write-HxConsoleLine ('Reason: ' + $result.Error) 'Error' }
        if ($result.Status -eq 'Partial') { Write-HxConsoleLine 'Read summary.txt for missing data or readback warnings.' 'Warning' }
    }
    exit $result.ExitCode
}
catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 2
}
