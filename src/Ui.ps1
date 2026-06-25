# ============================================================================
#  Show-PSEBuilder (public) - builds the WPF window from Resources\MainWindow.xaml,
#  wires up all event handlers, and shows it modally. The control variables are
#  function locals captured by the handler closures; shared mutable state (the
#  selected certificate and the asset list) lives in module ($script:) scope so
#  every handler sees the same instance.
# ============================================================================

function Show-PSEBuilder {
    <#
    .SYNOPSIS
        Launch the PSEBuilder-Unleashed graphical builder.
    .NOTES
        WPF requires an STA thread. Windows PowerShell is STA by default;
        for headless builds use Invoke-PSEBuild instead.
    #>
    [CmdletBinding()]
    param()

    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        throw "Show-PSEBuilder requires an STA thread. Launch Windows PowerShell with -STA, or use Invoke-PSEBuild for headless builds."
    }

    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName Microsoft.VisualBasic

    $script:PSEBuilderInteractive = $true
    $script:AssetItems = New-Object System.Collections.ObjectModel.ObservableCollection[PSObject]
    $script:SelectedCertificate = $null

    try {
        # Build the WPF window from the external XAML definition.
        $xamlPath = Join-Path $script:ModuleRoot 'Resources\MainWindow.xaml'
        $xaml = Get-Content -LiteralPath $xamlPath -Raw
        $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]$xaml)
        $window = [Windows.Markup.XamlReader]::Load($reader)
        $reader.Close()
        Write-DebugLog "Window loaded - Title: $($window.Title)"

$txtMainScript = $window.FindName("txtMainScript")
$btnBrowseMainScript = $window.FindName("btnBrowseMainScript")
$btnClearMainScript = $window.FindName("btnClearMainScript")
$txtName = $window.FindName("txtName")
$txtVersion = $window.FindName("txtVersion")
$txtDescription = $window.FindName("txtDescription")
$txtCompany = $window.FindName("txtCompany")
$txtCopyright = $window.FindName("txtCopyright")
$txtIcon = $window.FindName("txtIcon")
$btnBrowseIcon = $window.FindName("btnBrowseIcon")
$chkRequireAdmin = $window.FindName("chkRequireAdmin")
$chkShowWindow = $window.FindName("chkShowWindow")
$txtTimeout = $window.FindName("txtTimeout")
$cmbExecutionPolicy = $window.FindName("cmbExecutionPolicy")
$txtWorkingDir = $window.FindName("txtWorkingDir")
$txtOutputFile = $window.FindName("txtOutputFile")
$btnBrowseOutput = $window.FindName("btnBrowseOutput")
$dgAssets = $window.FindName("dgAssets")
$btnAddAsset = $window.FindName("btnAddAsset")
$btnRemoveAsset = $window.FindName("btnRemoveAsset")
$btnBuild = $window.FindName("btnBuild")
$lblBuildStatus = $window.FindName("lblBuildStatus")
$progressBar = $window.FindName("progressBar")

# Code Signing tab controls
$chkEnableSigning = $window.FindName("chkEnableSigning")
$rbWindowsStore = $window.FindName("rbWindowsStore")
$rbPfxFile = $window.FindName("rbPfxFile")
$grpCertSource = $window.FindName("grpCertSource")
$pnlWindowsStore = $window.FindName("pnlWindowsStore")
$pnlPfxFile = $window.FindName("pnlPfxFile")
$cmbCertificates = $window.FindName("cmbCertificates")
$btnRefreshCerts = $window.FindName("btnRefreshCerts")
$txtPfxPath = $window.FindName("txtPfxPath")
$btnBrowsePfx = $window.FindName("btnBrowsePfx")
$txtPfxPassword = $window.FindName("txtPfxPassword")
$grpCertDetails = $window.FindName("grpCertDetails")
$lblCertSubject = $window.FindName("lblCertSubject")
$lblCertIssuer = $window.FindName("lblCertIssuer")
$lblCertValidFrom = $window.FindName("lblCertValidFrom")
$lblCertValidUntil = $window.FindName("lblCertValidUntil")
$lblCertThumbprint = $window.FindName("lblCertThumbprint")
$lblCertStatus = $window.FindName("lblCertStatus")
$grpTimestamp = $window.FindName("grpTimestamp")
$cmbTimestampServer = $window.FindName("cmbTimestampServer")
$lblCustomTimestamp = $window.FindName("lblCustomTimestamp")
$txtCustomTimestamp = $window.FindName("txtCustomTimestamp")
$btnCreateSelfSigned = $window.FindName("btnCreateSelfSigned")

# Event handlers. Shared state ($script:AssetItems, $script:SelectedCertificate)
# was initialised above so every handler closure sees the same instance.

$btnBrowseMainScript.Add_Click({
    Write-DebugLog "btnBrowseMainScript clicked"
    $openFileDialog = New-Object Microsoft.Win32.OpenFileDialog
    $openFileDialog.Filter = "PowerShell Scripts (*.ps1)|*.ps1|All Files (*.*)|*.*"
    $openFileDialog.Title = "Select Main PowerShell Script"
    $openFileDialog.InitialDirectory = [System.Environment]::GetFolderPath('MyDocuments')

    if ($openFileDialog.ShowDialog() -eq $true) {
        $txtMainScript.Text = $openFileDialog.FileName
        Write-DebugLog "Main script selected: $($openFileDialog.FileName)"
    }
})

$btnBrowseIcon.Add_Click({
    Write-DebugLog "btnBrowseIcon clicked"
    $openFileDialog = New-Object Microsoft.Win32.OpenFileDialog
    $openFileDialog.Filter = "Icon Files (*.ico)|*.ico|Image Files (*.png;*.jpg;*.bmp)|*.png;*.jpg;*.bmp|All Files (*.*)|*.*"
    $openFileDialog.Title = "Select Icon File"
    $openFileDialog.InitialDirectory = [System.Environment]::GetFolderPath('MyDocuments')

    if ($openFileDialog.ShowDialog() -eq $true) {
        $txtIcon.Text = $openFileDialog.FileName
        Write-DebugLog "Icon selected: $($openFileDialog.FileName)"
    }
})

$btnBrowseOutput.Add_Click({
    Write-DebugLog "btnBrowseOutput clicked"
    $saveFileDialog = New-Object Microsoft.Win32.SaveFileDialog
    $saveFileDialog.Filter = "Executable Files (*.exe)|*.exe|All Files (*.*)|*.*"
    $saveFileDialog.Title = "Save Executable As"
    $saveFileDialog.InitialDirectory = [System.Environment]::GetFolderPath('Desktop')
    $saveFileDialog.DefaultExt = "exe"

    if ($saveFileDialog.ShowDialog() -eq $true) {
        $txtOutputFile.Text = $saveFileDialog.FileName
        Write-DebugLog "Output file selected: $($saveFileDialog.FileName)"
    }
})


$btnClearMainScript.Add_Click({
    $txtMainScript.Text = "Select your main PowerShell script file (.ps1)"
})

$btnAddAsset.Add_Click({
    Write-DebugLog "btnAddAsset clicked"
    $openFileDialog = New-Object Microsoft.Win32.OpenFileDialog
    $openFileDialog.Filter = "All Files (*.*)|*.*|Images (*.png;*.jpg;*.gif;*.bmp)|*.png;*.jpg;*.gif;*.bmp|Config Files (*.json;*.xml;*.cfg)|*.json;*.xml;*.cfg|Certificates (*.pfx;*.cer;*.crt)|*.pfx;*.cer;*.crt"
    $openFileDialog.Title = "Select Resource Files"
    $openFileDialog.Multiselect = $true

    if ($openFileDialog.ShowDialog() -eq $true) {
        # Set ItemsSource on first add
        if (-not $dgAssets.ItemsSource) {
            $dgAssets.ItemsSource = $script:AssetItems
            Write-DebugLog "  dgAssets ItemsSource set to AssetItems collection"
        }

        foreach ($file in $openFileDialog.FileNames) {
            $assetName = [System.IO.Path]::GetFileName($file)
            $assetObj = New-Object PSObject -Property @{
                Name = $assetName
                FilePath = $file
                FileType = [System.IO.Path]::GetExtension($file).ToUpper()
                FileSize = Get-FileSize $file
            }
            $script:AssetItems.Add($assetObj)
            Write-DebugLog "  Added asset: $assetName"
        }
    }
})

$btnRemoveAsset.Add_Click({
    Write-DebugLog "btnRemoveAsset clicked"
    $selected = $dgAssets.SelectedItem
    if ($selected) {
        $script:AssetItems.Remove($selected)
        Write-DebugLog "  Asset removed: $($selected.Name)"
    } else {
        [System.Windows.MessageBox]::Show("Please select an asset to remove.", "No Selection", "OK", "Warning")
    }
})

#region Code Signing Event Handlers

$chkEnableSigning.Add_Checked({
    Write-DebugLog "Code signing enabled"
    $grpCertSource.IsEnabled = $true
    $grpCertDetails.IsEnabled = $true
    $grpTimestamp.IsEnabled = $true
})

$chkEnableSigning.Add_Unchecked({
    Write-DebugLog "Code signing disabled"
    $grpCertSource.IsEnabled = $false
    $grpCertDetails.IsEnabled = $false
    $grpTimestamp.IsEnabled = $false
})

# Toggle between Windows Store and PFX File
$rbWindowsStore.Add_Checked({
    Write-DebugLog "Windows Store certificate source selected"
    $pnlWindowsStore.Visibility = "Visible"
    $pnlPfxFile.Visibility = "Collapsed"

    # Refresh certificates
    $certs = Get-CodeSigningCertificates
    $cmbCertificates.ItemsSource = $certs
    if ($certs.Count -gt 0) {
        $cmbCertificates.SelectedIndex = 0
    }
})

$rbPfxFile.Add_Checked({
    Write-DebugLog "PFX file certificate source selected"
    $pnlWindowsStore.Visibility = "Collapsed"
    $pnlPfxFile.Visibility = "Visible"
})

$btnRefreshCerts.Add_Click({
    Write-DebugLog "Refreshing certificates"
    $certs = Get-CodeSigningCertificates
    $cmbCertificates.ItemsSource = $certs

    if ($certs.Count -eq 0) {
        [System.Windows.MessageBox]::Show("No code signing certificates found in Windows Certificate Store.`n`nYou can create a self-signed certificate for testing using the button at the bottom.", "No Certificates", "OK", "Information")
    } else {
        $cmbCertificates.SelectedIndex = 0
    }
})

$cmbCertificates.Add_SelectionChanged({
    $cert = $cmbCertificates.SelectedItem
    if ($cert) {
        Write-DebugLog "Certificate selected: $($cert.Subject)"
        $script:SelectedCertificate = $cert

        # Update certificate details
        $lblCertSubject.Text = $cert.Subject
        $lblCertIssuer.Text = $cert.Issuer
        $lblCertValidFrom.Text = $cert.NotBefore.ToString("yyyy-MM-dd HH:mm:ss")
        $lblCertValidUntil.Text = $cert.NotAfter.ToString("yyyy-MM-dd HH:mm:ss")
        $lblCertThumbprint.Text = $cert.Thumbprint

        # Validate certificate and update status
        $validation = Test-CertificateValidity -Certificate $cert
        $lblCertStatus.Text = $validation.Status + " - " + $validation.Message

        # Color-code status
        switch ($validation.WarningLevel) {
            "Error" { $lblCertStatus.Foreground = "#FF4444" }
            "Warning" { $lblCertStatus.Foreground = "#FFA500" }
            default { $lblCertStatus.Foreground = "#00FF00" }
        }
    }
})

$btnBrowsePfx.Add_Click({
    Write-DebugLog "Browsing for PFX file"
    $openFileDialog = New-Object Microsoft.Win32.OpenFileDialog
    $openFileDialog.Filter = "Certificate Files (*.pfx;*.p12)|*.pfx;*.p12|All Files (*.*)|*.*"
    $openFileDialog.Title = "Select PFX Certificate File"

    if ($openFileDialog.ShowDialog() -eq $true) {
        $txtPfxPath.Text = $openFileDialog.FileName
        Write-DebugLog "PFX file selected: $($openFileDialog.FileName)"

        # Prompt for password and load certificate
        if ($txtPfxPassword.SecurePassword.Length -gt 0) {
            $cert = Get-PfxCertificateSecure -PfxFilePath $openFileDialog.FileName -SecurePassword $txtPfxPassword.SecurePassword

            if ($cert) {
                $script:SelectedCertificate = $cert

                # Update certificate details
                $lblCertSubject.Text = $cert.Subject
                $lblCertIssuer.Text = $cert.Issuer
                $lblCertValidFrom.Text = $cert.NotBefore.ToString("yyyy-MM-dd HH:mm:ss")
                $lblCertValidUntil.Text = $cert.NotAfter.ToString("yyyy-MM-dd HH:mm:ss")
                $lblCertThumbprint.Text = $cert.Thumbprint

                # Validate certificate
                $validation = Test-CertificateValidity -Certificate $cert
                $lblCertStatus.Text = $validation.Status + " - " + $validation.Message

                switch ($validation.WarningLevel) {
                    "Error" { $lblCertStatus.Foreground = "#FF4444" }
                    "Warning" { $lblCertStatus.Foreground = "#FFA500" }
                    default { $lblCertStatus.Foreground = "#00FF00" }
                }
            } else {
                [System.Windows.MessageBox]::Show("Failed to load PFX certificate. Please check the password.", "Error", "OK", "Error")
            }
        } else {
            [System.Windows.MessageBox]::Show("Please enter the PFX password first.", "Password Required", "OK", "Warning")
        }
    }
})

# PFX Password Changed - Auto-load certificate when password is entered
$txtPfxPassword.Add_PasswordChanged({
    if ($txtPfxPath.Text -ne "Select a PFX or P12 certificate file" -and (Test-Path $txtPfxPath.Text)) {
        if ($txtPfxPassword.SecurePassword.Length -gt 0) {
            Write-DebugLog "PFX password entered, loading certificate..."
            $cert = Get-PfxCertificateSecure -PfxFilePath $txtPfxPath.Text -SecurePassword $txtPfxPassword.SecurePassword

            if ($cert) {
                $script:SelectedCertificate = $cert

                # Update certificate details
                $lblCertSubject.Text = $cert.Subject
                $lblCertIssuer.Text = $cert.Issuer
                $lblCertValidFrom.Text = $cert.NotBefore.ToString("yyyy-MM-dd HH:mm:ss")
                $lblCertValidUntil.Text = $cert.NotAfter.ToString("yyyy-MM-dd HH:mm:ss")
                $lblCertThumbprint.Text = $cert.Thumbprint

                # Validate certificate
                $validation = Test-CertificateValidity -Certificate $cert
                $lblCertStatus.Text = $validation.Status + " - " + $validation.Message

                switch ($validation.WarningLevel) {
                    "Error" { $lblCertStatus.Foreground = "#FF4444" }
                    "Warning" { $lblCertStatus.Foreground = "#FFA500" }
                    default { $lblCertStatus.Foreground = "#00FF00" }
                }
            }
        }
    }
})

# Custom timestamp URL field is only shown when "Custom" is selected.
$cmbTimestampServer.Add_SelectionChanged({
    $selected = $cmbTimestampServer.SelectedItem
    if ($selected.Content -eq "Custom") {
        Write-DebugLog "Custom timestamp server selected"
        $lblCustomTimestamp.Visibility = "Visible"
        $txtCustomTimestamp.Visibility = "Visible"
    } else {
        Write-DebugLog "Timestamp server selected: $($selected.Content)"
        $lblCustomTimestamp.Visibility = "Collapsed"
        $txtCustomTimestamp.Visibility = "Collapsed"
    }
})

$btnCreateSelfSigned.Add_Click({
    $certName = [Microsoft.VisualBasic.Interaction]::InputBox(
        "Enter a name for the self-signed certificate:",
        "Create Self-Signed Certificate",
        "PSEBuilder Test Certificate"
    )

    if ($certName) {
        $result = New-SelfSignedCodeCert -CertificateName $certName -ValidityYears 2

        if ($result.Success) {
            [System.Windows.MessageBox]::Show(
                "Self-signed certificate created successfully!`n`n$($result.Message)`nThumbprint: $($result.Thumbprint)`n`nWARNING: This certificate is self-signed and will NOT be trusted by Windows. It should only be used for testing.",
                "Success",
                "OK",
                "Information"
            )

            $certs = Get-CodeSigningCertificates
            $cmbCertificates.ItemsSource = $certs
            $newCert = $certs | Where-Object { $_.Thumbprint -eq $result.Thumbprint }
            if ($newCert) {
                $cmbCertificates.SelectedItem = $newCert
            }
        } else {
            [System.Windows.MessageBox]::Show(
                "Failed to create self-signed certificate.`n`n$($result.Message)",
                "Error",
                "OK",
                "Error"
            )
        }
    }
})

# Initialize Code Signing tab (disable controls by default)
$grpCertSource.IsEnabled = $false
$grpCertDetails.IsEnabled = $false
$grpTimestamp.IsEnabled = $false

# Load initial certificates
$certs = Get-CodeSigningCertificates
$cmbCertificates.ItemsSource = $certs
if ($certs.Count -gt 0) {
    $cmbCertificates.SelectedIndex = 0
}

#endregion Code Signing Event Handlers

$btnBuild.Add_Click({
    try {
        if ($txtMainScript.Text -eq "Select your main PowerShell script file (.ps1)" -or -not (Test-Path $txtMainScript.Text)) {
            [System.Windows.MessageBox]::Show("Please select a valid main PowerShell script.", "Validation Error", "OK", "Warning")
            return
        }

        if ($txtOutputFile.Text -eq "Choose where to save your executable") {
            [System.Windows.MessageBox]::Show("Please specify an output file path.", "Validation Error", "OK", "Warning")
            return
        }

        # Validate all resource files with security checks
        $maxFileSizeBytes = 100MB
        foreach ($asset in $script:AssetItems) {
            if (-not (Test-Path $asset.FilePath)) {
                [System.Windows.MessageBox]::Show("Asset file not found: $($asset.FilePath)", "Validation Error", "OK", "Warning")
                return
            }

            $fileInfo = Get-Item $asset.FilePath
            if ($fileInfo.Length -gt $maxFileSizeBytes) {
                $sizeMB = [Math]::Round($fileInfo.Length / 1MB, 2)
                [System.Windows.MessageBox]::Show("Asset file too large: $($asset.Name)`n`nSize: ${sizeMB}MB`nMaximum allowed: 100MB`n`nLarge files will cause memory issues during compilation.", "Validation Error", "OK", "Warning")
                return
            }

            # Validate filename doesn't contain path traversal or dangerous characters
            $filename = [System.IO.Path]::GetFileName($asset.FilePath)
            if ($filename -match '\.\.' -or $filename -match '[/\\]' -or $filename -match '[\x00-\x1F]') {
                [System.Windows.MessageBox]::Show("Asset filename contains unsafe characters: $filename`n`nFilenames cannot contain: path separators, '..' sequences, or control characters.", "Validation Error", "OK", "Warning")
                return
            }
        }

        # Validate timeout is positive integer
        if ($txtTimeout.Text -match '^\d+$') {
            $timeout = [int]$txtTimeout.Text
            if ($timeout -lt 1 -or $timeout -gt 1440) {
                [System.Windows.MessageBox]::Show("Timeout must be between 1 and 1440 minutes (24 hours).", "Validation Error", "OK", "Warning")
                return
            }
        } else {
            [System.Windows.MessageBox]::Show("Timeout must be a positive number.", "Validation Error", "OK", "Warning")
            return
        }

        Write-DebugLog "All validations passed (including security checks)"

        # Check if output file exists and delete with retry logic
        if (Test-Path $txtOutputFile.Text) {
            Write-DebugLog "Output file exists, attempting to delete..."

            $deleted = $false
            $maxRetries = 3
            $retryDelays = @(200, 500, 1000)  # Exponential backoff in milliseconds

            for ($retry = 0; $retry -lt $maxRetries; $retry++) {
                try {
                    # Try to check if file is locked
                    $fileStream = $null
                    try {
                        $fileStream = [System.IO.File]::Open($txtOutputFile.Text, 'Open', 'Write')
                        $fileStream.Close()
                        $fileStream.Dispose()
                        $fileStream = $null
                    } finally {
                        if ($fileStream) {
                            $fileStream.Close()
                            $fileStream.Dispose()
                        }
                    }

                    # File not locked, delete it
                    Remove-Item $txtOutputFile.Text -Force -ErrorAction Stop
                    Write-DebugLog "Old output file deleted successfully"
                    $deleted = $true
                    break

                } catch {
                    Write-DebugLog "Delete attempt $($retry + 1) failed: $($_.Exception.Message)" "WARN"

                    if ($retry -lt $maxRetries - 1) {
                        $delay = $retryDelays[$retry]
                        Write-DebugLog "Waiting ${delay}ms before retry..." "WARN"
                        Start-Sleep -Milliseconds $delay
                    }
                }
            }

            if (-not $deleted) {
                Write-DebugLog "Output file is LOCKED after $maxRetries attempts" "ERROR"
                $result = [System.Windows.MessageBox]::Show(
                    "The output file is currently in use by another process.`n`nFile: $($txtOutputFile.Text)`n`nPlease close any running instances of this executable and try again.",
                    "File Locked",
                    "OK",
                    "Warning"
                )
                return
            }
        }

        $btnBuild.IsEnabled = $false
        $progressBar.Visibility = "Visible"
        $progressBar.IsIndeterminate = $true
        $lblBuildStatus.Text = "Building executable..."

        # Resolve the timestamp server from the combo selection
        $ts = 'http://timestamp.digicert.com'
        $tsSel = $cmbTimestampServer.SelectedItem
        if ($tsSel) {
            if ($tsSel.Content -eq 'Custom') {
                if (-not [string]::IsNullOrWhiteSpace($txtCustomTimestamp.Text) -and $txtCustomTimestamp.Text -ne 'http://') {
                    $ts = $txtCustomTimestamp.Text
                }
            } elseif ($tsSel.Content -like '*Sectigo*')    { $ts = 'http://timestamp.sectigo.com' }
            elseif   ($tsSel.Content -like '*GlobalSign*') { $ts = 'http://timestamp.globalsign.com/tsa/r6advanced1' }
        }

        $iconArg = ''
        if ($txtIcon.Text -and $txtIcon.Text -ne 'Optional: Select .ico file' -and (Test-Path $txtIcon.Text)) {
            $iconArg = $txtIcon.Text
        }

        $buildArgs = @{
            MainScriptPath  = $txtMainScript.Text
            OutputPath      = $txtOutputFile.Text
            Assets          = @($script:AssetItems)
            ShowWindow      = [bool]$chkShowWindow.IsChecked
            RequireAdmin    = [bool]$chkRequireAdmin.IsChecked
            ExecutionPolicy = if ($cmbExecutionPolicy.SelectedItem) { $cmbExecutionPolicy.SelectedItem.Content } else { 'Bypass' }
            TimeoutMinutes  = [int]$txtTimeout.Text
            Title           = $txtName.Text
            Description     = $txtDescription.Text
            Company         = $txtCompany.Text
            Copyright       = $txtCopyright.Text
            ProductVersion  = $txtVersion.Text
            IconPath        = $iconArg
            TimestampServer = $ts
        }
        if ($chkEnableSigning.IsChecked -eq $true -and $script:SelectedCertificate) {
            $buildArgs.SigningCertificate = $script:SelectedCertificate
        }

        $buildSuccess = Build-Executable @buildArgs

        $btnBuild.IsEnabled = $true
        $progressBar.Visibility = "Collapsed"

        if ($buildSuccess) {
            # Check if executable was signed
            if ($chkEnableSigning.IsChecked -eq $true -and $script:SelectedCertificate) {
                # Verify signature
                $signature = Get-AuthenticodeSignature -FilePath $txtOutputFile.Text
                if ($signature.Status -eq 'Valid') {
                    $lblBuildStatus.Text = "Build completed successfully! (Signed)"
                } else {
                    $lblBuildStatus.Text = "Build completed successfully! (Signing failed)"
                }
            } else {
                $lblBuildStatus.Text = "Build completed successfully!"
            }

            $fileInfo = Get-Item $txtOutputFile.Text
            $size = Get-FileSize $txtOutputFile.Text

            $message = "Executable created successfully!`n`n"
            $message += "Path: $($txtOutputFile.Text)`n"
            $message += "Size: $size`n`n"

            # Add signature status
            if ($chkEnableSigning.IsChecked -eq $true) {
                if ($script:SelectedCertificate) {
                    $signature = Get-AuthenticodeSignature -FilePath $txtOutputFile.Text
                    if ($signature.Status -eq 'Valid') {
                        $message += "Code Signature: [VALID]`n"
                        $message += "Signer: $($signature.SignerCertificate.Subject)`n"
                        $message += "Timestamp: $($signature.TimeStamperCertificate.Subject)`n`n"
                    } else {
                        $message += "Code Signature: [WARNING] $($signature.Status)`n`n"
                    }
                } else {
                    $message += "Code Signature: [ERROR] No certificate selected`n`n"
                }
            }

            $message += "Included Resources:`n"
            $message += "Main Script: $([System.IO.Path]::GetFileName($txtMainScript.Text))`n"
            $message += "Assets: $($script:AssetItems.Count)"

            [System.Windows.MessageBox]::Show($message, "Build Complete", "OK", "Information")
        }

    } catch {
        Write-DebugLog "ERROR during build: $($_.Exception.Message)" "ERROR"
        $btnBuild.IsEnabled = $true
        $progressBar.Visibility = "Collapsed"
        $lblBuildStatus.Text = "Build failed with error."
        [System.Windows.MessageBox]::Show("Error during build process: $($_.Exception.Message)", "Build Error", "OK", "Error")
    }
})

        Write-DebugLog "Event handlers attached; showing window"
        [void]$window.ShowDialog()
    }
    finally {
        $script:PSEBuilderInteractive = $false
    }
}
