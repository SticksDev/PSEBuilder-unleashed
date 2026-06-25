# Code-signing helpers: certificate discovery, PFX loading, Authenticode signing.

function Get-CodeSigningCertificates {
    <#
    .SYNOPSIS
        Retrieves code signing certificates from Windows Certificate Store
    #>
    try {
        Write-DebugLog "Retrieving code signing certificates from Windows Store..."
        $certs = @(Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert -ErrorAction SilentlyContinue)

        if ($certs.Count -gt 0) {
            Write-DebugLog "Found $($certs.Count) code signing certificate(s)"
            return ,$certs  # comma keeps a single cert from being unrolled to a scalar
        } else {
            Write-DebugLog "No code signing certificates found in Windows Store" "WARN"
            return @()
        }
    }
    catch {
        Write-DebugLog "Error retrieving certificates: $_" "ERROR"
        return @()
    }
}

function Get-PfxCertificateSecure {
    <#
    .SYNOPSIS
        Loads a PFX certificate file with secure password handling
    #>
    param(
        [Parameter(Mandatory=$true)]
        [string]$PfxFilePath,

        [Parameter(Mandatory=$true)]
        [System.Security.SecureString]$SecurePassword
    )

    try {
        Write-DebugLog "Loading PFX certificate from: $PfxFilePath"

        if (-not (Test-Path $PfxFilePath)) {
            throw "PFX file not found: $PfxFilePath"
        }

        # Convert SecureString to plain text for Get-PfxCertificate
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecurePassword)
        $plainPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

        # Load the PFX certificate
        $cert = Get-PfxCertificate -FilePath $PfxFilePath -Password (ConvertTo-SecureString -String $plainPassword -AsPlainText -Force)

        # Clear plain password from memory
        $plainPassword = $null
        [System.GC]::Collect()

        if ($cert) {
            Write-DebugLog "PFX certificate loaded successfully"
            return $cert
        } else {
            throw "Failed to load PFX certificate"
        }
    }
    catch {
        Write-DebugLog "Error loading PFX certificate: $_" "ERROR"
        return $null
    }
}

function Test-CertificateValidity {
    <#
    .SYNOPSIS
        Validates a code signing certificate
    #>
    param(
        [Parameter(Mandatory=$true)]
        [System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate
    )

    $result = @{
        Valid = $false
        Status = ""
        Message = ""
        WarningLevel = "None"  # None, Warning, Error
    }

    try {
        # Check 1: Has private key
        if (-not $Certificate.HasPrivateKey) {
            $result.Status = "[INVALID]"
            $result.Message = "Certificate does not have a private key"
            $result.WarningLevel = "Error"
            return $result
        }

        # Check 2: Not expired
        $now = Get-Date
        if ($Certificate.NotAfter -lt $now) {
            $result.Status = "[EXPIRED]"
            $result.Message = "Certificate expired on $($Certificate.NotAfter.ToString('yyyy-MM-dd'))"
            $result.WarningLevel = "Error"
            return $result
        }

        # Check 3: Not yet valid
        if ($Certificate.NotBefore -gt $now) {
            $result.Status = "[NOT YET VALID]"
            $result.Message = "Certificate not valid until $($Certificate.NotBefore.ToString('yyyy-MM-dd'))"
            $result.WarningLevel = "Error"
            return $result
        }

        # Check 4: Expiring soon (within 30 days)
        $daysUntilExpiry = ($Certificate.NotAfter - $now).Days
        if ($daysUntilExpiry -le 30) {
            $result.Status = "[EXPIRING SOON]"
            $result.Message = "Certificate expires in $daysUntilExpiry day(s)"
            $result.WarningLevel = "Warning"
            $result.Valid = $true
            return $result
        }

        # Check 5: Self-signed (informational)
        if ($Certificate.Subject -eq $Certificate.Issuer) {
            $result.Status = "[SELF-SIGNED]"
            $result.Message = "Self-signed certificate (not trusted by Windows)"
            $result.WarningLevel = "Warning"
            $result.Valid = $true
            return $result
        }

        # All checks passed
        $result.Status = "[VALID]"
        $result.Message = "Certificate is valid and trusted"
        $result.WarningLevel = "None"
        $result.Valid = $true
        return $result
    }
    catch {
        $result.Status = "[ERROR]"
        $result.Message = "Validation error: $_"
        $result.WarningLevel = "Error"
        return $result
    }
}

function Invoke-ExecutableSigning {
    <#
    .SYNOPSIS
        Signs an executable with Authenticode signature
    #>
    param(
        [Parameter(Mandatory=$true)]
        [string]$FilePath,

        [Parameter(Mandatory=$true)]
        [System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,

        [Parameter(Mandatory=$false)]
        [string]$TimestampServer = "http://timestamp.digicert.com"
    )

    try {
        Write-DebugLog "Signing executable: $FilePath"
        Write-DebugLog "Certificate Subject: $($Certificate.Subject)"
        Write-DebugLog "Timestamp Server: $TimestampServer"

        # Verify file exists
        if (-not (Test-Path $FilePath)) {
            throw "File not found: $FilePath"
        }

        # Validate certificate before signing
        $validation = Test-CertificateValidity -Certificate $Certificate
        if (-not $validation.Valid) {
            throw "Certificate validation failed: $($validation.Message)"
        }

        # Sign the file with SHA256 and timestamping
        $signature = Set-AuthenticodeSignature -FilePath $FilePath `
                                               -Certificate $Certificate `
                                               -TimestampServer $TimestampServer `
                                               -HashAlgorithm SHA256 `
                                               -ErrorAction Stop

        if ($signature.Status -eq 'Valid') {
            Write-DebugLog "Executable signed successfully"
            return @{
                Success = $true
                Status = $signature.Status
                Message = "Executable signed successfully with $($Certificate.Subject)"
            }
        } else {
            throw "Signing failed with status: $($signature.Status)"
        }
    }
    catch {
        Write-DebugLog "Error signing executable: $_" "ERROR"
        return @{
            Success = $false
            Status = "Error"
            Message = "Signing failed: $_"
        }
    }
}

function New-SelfSignedCodeCert {
    <#
    .SYNOPSIS
        Creates a self-signed code signing certificate for testing
    #>
    param(
        [Parameter(Mandatory=$false)]
        [string]$CertificateName = "PSEBuilder Test Certificate",

        [Parameter(Mandatory=$false)]
        [int]$ValidityYears = 2
    )

    try {
        Write-DebugLog "Creating self-signed code signing certificate..."

        # Create the certificate
        $cert = New-SelfSignedCertificate -Type CodeSigningCert `
                                          -Subject "CN=$CertificateName" `
                                          -CertStoreLocation "Cert:\CurrentUser\My" `
                                          -NotAfter (Get-Date).AddYears($ValidityYears) `
                                          -KeySpec Signature `
                                          -KeyLength 2048 `
                                          -KeyAlgorithm RSA `
                                          -HashAlgorithm SHA256 `
                                          -ErrorAction Stop

        if ($cert) {
            Write-DebugLog "Self-signed certificate created successfully"
            Write-DebugLog "Thumbprint: $($cert.Thumbprint)"

            return @{
                Success = $true
                Certificate = $cert
                Message = "Certificate created: $($cert.Subject)"
                Thumbprint = $cert.Thumbprint
            }
        } else {
            throw "Failed to create certificate"
        }
    }
    catch {
        Write-DebugLog "Error creating self-signed certificate: $_" "ERROR"
        return @{
            Success = $false
            Certificate = $null
            Message = "Failed to create certificate: $_"
            Thumbprint = $null
        }
    }
}
