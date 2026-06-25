# PSEBuilder-Unleashed

Wraps a PowerShell script and optional assets into a single Windows `.exe`. Useful for
internal tools and small apps that are easier to hand out as one file than a folder of
scripts. Ships a WPF GUI, plus a command-line launcher and an importable module.

## Requirements

Windows, PowerShell 5.1+, and .NET Framework 4.0+. No Visual Studio needed.

## Usage

GUI:

```powershell
.\PSEBuilder-Unleashed.ps1
```

Command line:

```powershell
powershell.exe -STA -File .\PSEBuilder-Unleashed.ps1 -MainScript .\app.ps1 -Output .\app.exe
```

As a module:

```powershell
Import-Module .\PSEBuilderUnleashed.psd1
Invoke-PSEBuild -MainScript .\app.ps1 -Output .\app.exe -Asset .\logo.png
Show-PSEBuilder
```

Public commands: `Invoke-PSEBuild`, `Show-PSEBuilder`, `Get-PSEBuilderLog`. `Invoke-PSEBuild`
is quiet by default; add `-Verbose` (or call `Get-PSEBuilderLog`) for build detail. Run
`Get-Help .\PSEBuilder-Unleashed.ps1 -Detailed` for the full parameter list.

## How it works

The script and assets are embedded as managed assembly resources and compiled into a small
C# launcher with `csc.exe`. At runtime the launcher extracts the resources to a temp folder
(path in `$env:PS_RESOURCE_DIR`), runs the script with `pwsh.exe` (falling back to
`powershell.exe`), then cleans up. It is a packaging tool, not a native compiler: the result
still runs PowerShell.

## Notes

- Windows only; the taskbar may show the PowerShell icon since PowerShell is the host process.
- Per-asset size limit is 100 MB. Large assets increase exe size and startup time.
- The generated exe is not signed. Sign it separately if your environment requires it.

## Project structure

```text
PSEBuilderUnleashed.psd1    # Module manifest
PSEBuilderUnleashed.psm1    # Root module
PSEBuilder-Unleashed.ps1    # Launcher (GUI or CLI)
Resources/MainWindow.xaml   # WPF layout
src/                        # Logging, Common, CodeSigning, Build, Cli (Invoke-PSEBuild), Ui (Show-PSEBuilder)
```

## License

MIT. See [LICENSE](LICENSE). Package only scripts you own or are allowed to distribute.
