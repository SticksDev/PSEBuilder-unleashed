<#
.SYNOPSIS
    PSEBuilder-Unleashed launcher - build a standalone Windows executable from a
    PowerShell script, via GUI or command line.

.DESCRIPTION
    Thin wrapper around the PSEBuilderUnleashed module. With no arguments it opens
    the graphical builder (Show-PSEBuilder). Pass -MainScript to build headlessly
    (Invoke-PSEBuild) and exit with a process code: 0 = success, non-zero = failure.

    To script against the builder directly instead of this launcher:
        Import-Module .\PSEBuilderUnleashed.psd1
        Invoke-PSEBuild -MainScript .\app.ps1 -Output .\app.exe
        Show-PSEBuilder

.EXAMPLE
    .\PSEBuilder-Unleashed.ps1
    Launches the graphical builder.

.EXAMPLE
    powershell.exe -STA -File .\PSEBuilder-Unleashed.ps1 -MainScript .\app.ps1 -Output .\app.exe
    Builds app.exe headlessly. Exit code 0 = success.

.NOTES
    The GUI requires an STA thread (Windows PowerShell is STA by default). Headless
    builds work on any thread / from any host that can import the module.
#>
[CmdletBinding()]
param(
    [string]$MainScript,
    [string]$Output,
    [string[]]$Asset,
    [switch]$ShowWindow,
    [switch]$RequireAdmin,
    [switch]$EnforceAdmin,
    [string]$EnforceMessage,
    [string]$EnforceTitle,
    [ValidateSet('Bypass', 'Unrestricted', 'RemoteSigned', 'AllSigned')]
    [string]$ExecutionPolicy = 'Bypass',
    [ValidateRange(1, 1440)][int]$Timeout = 5,
    [string]$Name,
    [string]$Description,
    [string]$Company,
    [string]$Copyright,
    [string]$ProductVersion = '1.0.0.0',
    [string]$Icon,
    [string]$SignThumbprint,
    [string]$SignPfx,
    [string]$SignPfxPassword,
    [string]$TimestampServer = 'http://timestamp.digicert.com'
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'PSEBuilderUnleashed.psd1') -Force

if ([string]::IsNullOrWhiteSpace($MainScript)) {
    # No script supplied -> open the GUI.
    Show-PSEBuilder
    return
}

# Headless build. Forward the bound parameters straight to Invoke-PSEBuild
# (the launcher's parameters are a superset with identical names).
if ([string]::IsNullOrWhiteSpace($Output)) {
    Write-Host "ERROR: -Output is required when building from the command line." -ForegroundColor Red
    exit 2
}

try {
    $result = Invoke-PSEBuild @PSBoundParameters
    Write-Host "Build succeeded: $($result.Path) ($($result.Size))" -ForegroundColor Green
    exit 0
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
