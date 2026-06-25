# Root module: load the implementation files (functions only, no side effects on
# import) and export the public API. WPF is loaded lazily by Show-PSEBuilder, so
# headless Invoke-PSEBuild needs neither WPF nor an STA thread.

$script:ModuleRoot = $PSScriptRoot

foreach ($file in 'Logging', 'Common', 'CodeSigning', 'Build', 'Cli', 'Ui') {
    . (Join-Path $PSScriptRoot "src\$file.ps1")
}

Export-ModuleMember -Function Invoke-PSEBuild, Show-PSEBuilder, Get-PSEBuilderLog
