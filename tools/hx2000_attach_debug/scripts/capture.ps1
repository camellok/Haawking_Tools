[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Config,
    [string]$Output,
    [ValidateRange(1, 3600)][int]$NoProgressTimeoutSeconds = 120,
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
try {
    Import-Module (Join-Path $PSScriptRoot 'internal/capture_support.psm1') -Force
    $result = Invoke-HxCapture @PSBoundParameters
    if ($PrepareOnly -and $result.ExitCode -eq 0) { $result.Plan | ConvertTo-Json -Depth 6 }
    else {
        Write-Host ('Capture status: ' + $result.Status)
        if ($result.Output) { Write-Host ('Files: ' + $result.Output) }
        if ($result.Error) { Write-Host ('Reason: ' + $result.Error) }
        if ($result.Status -eq 'Partial') { Write-Host 'Read summary.txt for missing data or unverified exit-hold qualification.' }
    }
    exit $result.ExitCode
}
catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 2
}
