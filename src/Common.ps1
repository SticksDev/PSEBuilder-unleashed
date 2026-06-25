# Helpers shared by the GUI, the builder, and the CLI.

# Formats a file's size as a human-readable string.
function Get-FileSize {
    param([string]$FilePath)

    if (Test-Path $FilePath) {
        $size = (Get-Item $FilePath).Length
        if ($size -lt 1KB) { return "$size B" }
        elseif ($size -lt 1MB) { return "{0:N1} KB" -f ($size / 1KB) }
        elseif ($size -lt 1GB) { return "{0:N1} MB" -f ($size / 1MB) }
        else { return "{0:N1} GB" -f ($size / 1GB) }
    }
    return "0 B"
}

# Pumps the WPF dispatcher so the window stays responsive during the synchronous
# compile. No-op unless a GUI is being shown (Show-PSEBuilder sets the flag).
function Invoke-UIRefresh {
    if (-not $script:PSEBuilderInteractive) { return }
    try {
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [System.Windows.Threading.DispatcherOperationCallback]{ param($f) $f.Continue = $false; $null },
            $frame
        )
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    } catch {
    }
}
