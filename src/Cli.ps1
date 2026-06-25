# Public headless build: resolves/validates inputs, then calls Build-Executable.
function Invoke-PSEBuild {
    <#
    .SYNOPSIS
        Build a standalone Windows executable from a PowerShell script (no GUI).
    .DESCRIPTION
        Embeds the script (and any assets) as managed assembly resources and compiles
        a self-contained .exe with csc.exe. Returns an object describing the result;
        throws on failure.
    .EXAMPLE
        Invoke-PSEBuild -MainScript .\app.ps1 -Output .\app.exe
    .EXAMPLE
        Invoke-PSEBuild -MainScript .\app.ps1 -Output .\app.exe -Asset .\logo.png,.\data.json -RequireAdmin
    .EXAMPLE
        Invoke-PSEBuild -MainScript .\app.ps1 -Output .\app.exe -SignPfx .\cert.pfx -SignPfxPassword $pw -Verbose
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MainScript,
        [Parameter(Mandatory)][string]$Output,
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

    $resolvedMain = (Resolve-Path -LiteralPath $MainScript -ErrorAction SilentlyContinue).Path
    if (-not $resolvedMain) { throw "Main script not found: $MainScript" }

    $outParent = Split-Path -Path $Output -Parent
    if ([string]::IsNullOrWhiteSpace($outParent)) { $outParent = (Get-Location).Path }
    if (-not (Test-Path $outParent)) { throw "Output directory does not exist: $outParent" }
    $resolvedOutput = Join-Path (Resolve-Path -LiteralPath $outParent).Path (Split-Path -Path $Output -Leaf)

    $assetItems = @()
    foreach ($a in $Asset) {
        if ([string]::IsNullOrWhiteSpace($a)) { continue }
        $ra = (Resolve-Path -LiteralPath $a -ErrorAction SilentlyContinue).Path
        if (-not $ra) { throw "Asset file not found: $a" }
        $assetItems += [pscustomobject]@{ Name = [System.IO.Path]::GetFileName($ra); FilePath = $ra }
    }

    $iconPath = ''
    if (-not [string]::IsNullOrWhiteSpace($Icon)) {
        $iconPath = (Resolve-Path -LiteralPath $Icon -ErrorAction SilentlyContinue).Path
        if (-not $iconPath) { throw "Icon file not found: $Icon" }
    }

    # A signing cert may come from the certificate store (thumbprint) or a PFX file.
    $cert = $null
    if ($SignThumbprint) {
        $thumb = ($SignThumbprint -replace '[^0-9A-Fa-f]', '').ToUpper()
        $cert = Get-ChildItem -Path Cert:\CurrentUser\My, Cert:\LocalMachine\My -ErrorAction SilentlyContinue |
                Where-Object { $_.Thumbprint -eq $thumb } | Select-Object -First 1
        if (-not $cert) { throw "Signing certificate with thumbprint '$thumb' not found in CurrentUser\My or LocalMachine\My." }
    } elseif ($SignPfx) {
        $rp = (Resolve-Path -LiteralPath $SignPfx -ErrorAction SilentlyContinue).Path
        if (-not $rp) { throw "PFX file not found: $SignPfx" }
        $sec = ConvertTo-SecureString -String ([string]$SignPfxPassword) -AsPlainText -Force
        $cert = Get-PfxCertificateSecure -PfxFilePath $rp -SecurePassword $sec
    }

    if (Test-Path $resolvedOutput) { Remove-Item -LiteralPath $resolvedOutput -Force -ErrorAction Stop }

    $buildArgs = @{
        MainScriptPath  = $resolvedMain
        OutputPath      = $resolvedOutput
        Assets          = $assetItems
        ShowWindow      = [bool]$ShowWindow
        RequireAdmin    = [bool]$RequireAdmin
        EnforceAdmin    = [bool]$EnforceAdmin
        EnforceMessage  = $EnforceMessage
        EnforceTitle    = $EnforceTitle
        ExecutionPolicy = $ExecutionPolicy
        TimeoutMinutes  = $Timeout
        Title           = $Name
        Description     = $Description
        Company         = $Company
        Copyright       = $Copyright
        ProductVersion  = $ProductVersion
        IconPath        = $iconPath
        TimestampServer = $TimestampServer
    }
    if ($cert) { $buildArgs.SigningCertificate = $cert }

    $ok = Build-Executable @buildArgs
    if (-not ($ok -and (Test-Path $resolvedOutput))) {
        throw "Build completed but output file was not produced."
    }

    [pscustomobject]@{
        Success = $true
        Path    = $resolvedOutput
        Size    = Get-FileSize $resolvedOutput
        Bytes   = (Get-Item $resolvedOutput).Length
    }
}
