function Write-HxConsoleLine {
    param([string]$Text, [ValidateSet('Normal','Highlight','Success','Warning','Error')][string]$Tone='Normal', [switch]$NoNewline)
    # Use host colors rather than embedding escape codes in reports or redirected output.
    $color = switch ($Tone) { 'Highlight' {'Cyan'} 'Success' {'Green'} 'Warning' {'Yellow'} 'Error' {'Red'} }
    if ($color -and -not [Console]::IsOutputRedirected -and
        [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('NO_COLOR'))) {
        Write-Host $Text -ForegroundColor $color -NoNewline:$NoNewline
    } else { Write-Host $Text -NoNewline:$NoNewline }
}

function Get-HxStatusTone([string]$Status) {
    switch ($Status) { 'Complete' {'Success'} 'Partial' {'Warning'} 'Failed' {'Error'} default {'Normal'} }
}
