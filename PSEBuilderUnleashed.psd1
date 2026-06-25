@{
    RootModule        = 'PSEBuilderUnleashed.psm1'
    ModuleVersion     = '2.0.0'
    GUID              = 'b3f1c2a4-5d6e-47f8-9a0b-1c2d3e4f5a6b'
    Author            = 'sticksdev'
    CompanyName       = 'sticksdev'
    Copyright         = '(c) 2026 sticksdev. All rights reserved.'
    Description       = 'Build standalone Windows executables from PowerShell scripts. Embeds the script plus assets as managed assembly resources (so large scripts compile cleanly) and produces a self-contained .exe. Provides both a WPF GUI and a headless command-line / scriptable API.'
    PowerShellVersion = '5.1'

    FunctionsToExport = @('Invoke-PSEBuild', 'Show-PSEBuilder', 'Get-PSEBuilderLog')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()

    PrivateData = @{
        PSData = @{
            Tags         = @('PowerShell', 'Executable', 'Compiler', 'EXE', 'GUI', 'Packaging')
            ProjectUri   = 'https://github.com/sticksdev/PSEBuilder-unleashed'
            LicenseUri   = 'https://github.com/sticksdev/PSEBuilder-unleashed/blob/main/LICENSE'
            ReleaseNotes = 'Modularised into an importable module; resources embedded as managed assembly resources; quiet leveled logging; headless Invoke-PSEBuild API.'
        }
    }
}
