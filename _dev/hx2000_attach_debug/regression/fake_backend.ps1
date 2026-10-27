param([ValidateSet('progress', 'stall', 'flood', 'crash')][string]$Mode)
$ErrorActionPreference = 'Stop'
switch ($Mode) {
    'progress' {
        foreach ($i in 1..7) {
            [Console]::Out.WriteLine('PROGRESS ' + $i)
            [Console]::Out.Flush()
            Start-Sleep -Milliseconds 350
        }
    }
    'stall' {
        while ($true) {
            [Console]::Out.WriteLine('HEARTBEAT')
            [Console]::Error.WriteLine('repeated simulated error')
            [Console]::Out.Flush()
            [Console]::Error.Flush()
            Start-Sleep -Milliseconds 100
        }
    }
    'flood' {
        foreach ($i in 1..1600) {
            [Console]::Out.WriteLine(('out_' + $i + '_' + ('x' * 160)))
            [Console]::Error.WriteLine(('err_' + $i + '_' + ('y' * 160)))
            if (($i % 100) -eq 0) { [Console]::Out.WriteLine('PROGRESS ' + $i) }
        }
    }
    'crash' {
        [Console]::Out.WriteLine('PROGRESS 1')
        [Console]::Error.WriteLine('simulated backend failure')
        exit 23
    }
}
