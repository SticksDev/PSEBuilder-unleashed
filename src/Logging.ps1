# Quiet leveled logging: INFO -> Write-Verbose, WARN/ERROR -> Write-Warning.
# Everything is also kept in an in-memory buffer (Get-PSEBuilderLog). Genuine
# failures are raised as exceptions by callers, not logged-and-swallowed here.

$script:PSEBuilderLog = New-Object System.Collections.Generic.List[string]

function Write-DebugLog {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO'
    )
    [void]$script:PSEBuilderLog.Add(('[{0:HH:mm:ss}] [{1}] {2}' -f (Get-Date), $Level, $Message))
    switch ($Level) {
        'WARN'  { Write-Warning $Message }
        'ERROR' { Write-Warning "ERROR: $Message" }
        default { Write-Verbose $Message }
    }
}

function Get-PSEBuilderLog {
    <#
    .SYNOPSIS
        Returns the in-memory log collected during the current session.
    .PARAMETER Clear
        Empty the buffer after returning it.
    #>
    [CmdletBinding()]
    param([switch]$Clear)

    $script:PSEBuilderLog.ToArray()
    if ($Clear) { $script:PSEBuilderLog.Clear() }
}
