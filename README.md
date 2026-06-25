# PSEBuilder-Unleashed

PSEBuilder-Unleashed wraps a PowerShell script and optional assets into a single Windows executable.

It is built for simple internal tools, small GUI apps, and scripts that are easier to distribute as an `.exe` than as a folder of PowerShell files. The app includes a WPF interface, but the builder can also be used from the command line or as a module.

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1+-blue.svg)](https://github.com/PowerShell/PowerShell)
[![.NET Framework](https://img.shields.io/badge/.NET%20Framework-4.0+-green.svg)](https://dotnet.microsoft.com/)
[![License](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

---

## Features

- WPF GUI for configuring and building executables
- PowerShell 7 detection, with fallback to Windows PowerShell 5.1
- Works with built-in Windows components: PowerShell and .NET Framework
- Embeds additional files such as images, configs, certificates, and data files
- Converts common image formats to `.ico` for executable icons
- Supports executable metadata such as name, version, company, and description
- Optional admin elevation, execution policy, timeout, and window visibility settings
- Uses `csc.exe` directly instead of `Add-Type`, which avoids common file-locking issues
- Includes basic validation for file names, resource sizes, version strings, and timeouts

---

## Screenshot

![PSEBuilder-Unleashed GUI](docs/screenshot.png)

---

## Requirements

PSEBuilder-Unleashed is Windows-only.

You need:

- Windows 7 or newer
- PowerShell 3.0 or newer
- .NET Framework 4.0 or newer

No Visual Studio installation is required.

---

## Quick start

### Launch the GUI

```powershell
.\PSEBuilder-Unleashed.ps1
```

From the GUI, choose your main `.ps1` file, set the output path, add any assets, and click **Build Executable**.

### Build from the command line

```powershell
powershell.exe -STA -File .\PSEBuilder-Unleashed.ps1 `
  -MainScript .\app.ps1 `
  -Output .\app.exe
```

Run this for the full parameter list:

```powershell
Get-Help .\PSEBuilder-Unleashed.ps1 -Detailed
```

### Use it as a module

```powershell
Import-Module .\PSEBuilderUnleashed.psd1

Invoke-PSEBuild -MainScript .\app.ps1 -Output .\app.exe -Asset .\logo.png

Show-PSEBuilder
```

`Invoke-PSEBuild` is quiet by default. Add `-Verbose` to see build steps, or run `Get-PSEBuilderLog` afterward.

---

## Basic workflow

1. Choose the main PowerShell script.
2. Set the executable name, version, description, company, and output path.
3. Add an icon if needed.
4. Add any extra files on the Assets tab.
5. Build the executable.
6. Test the generated `.exe` on a clean system.

---

## How it works

PSEBuilder-Unleashed creates a small C# wrapper around your script and resources.

The build process is:

1. Read the main script and selected assets.
2. Encode embedded files into the generated C# source.
3. Compile the wrapper with `csc.exe`.
4. At runtime, extract resources into a temporary directory.
5. Find `pwsh.exe` first, then fall back to `powershell.exe`.
6. Run the extracted script.
7. Clean up temporary files after the process exits.

This means the generated executable still runs PowerShell. It is a packaging method, not a native PowerShell compiler.

---

## Accessing embedded resources

PSEBuilder-Unleashed adds a helper function named `Get-ResourcePath` to your script.

Example:

```powershell
$imagePath = Get-ResourcePath "logo.png"
$configPath = Get-ResourcePath "config.json"

$config = Get-Content $configPath | ConvertFrom-Json
$image = [System.Drawing.Image]::FromFile($imagePath)
```

See [`RESOURCE-ACCESS-GUIDE.md`](docs/RESOURCE-ACCESS-GUIDE.md) for more details.

---

## Example

Create a basic PowerShell GUI script:

```powershell
Add-Type -AssemblyName PresentationFramework

$logoPath = Get-ResourcePath "logo.png"
$configPath = Get-ResourcePath "config.json"

$window = New-Object System.Windows.Window
$window.Title = "My App"

$window.ShowDialog()
```

Then build it:

```powershell
.\PSEBuilder-Unleashed.ps1
```

In the GUI:

- Select `my-app.ps1` as the main script
- Set the name to `My Application`
- Set the version to `1.0.0`
- Add `logo.ico`, or select an image file and let PSEBuilder-Unleashed convert it
- Add `logo.png` and `config.json` on the Assets tab
- Set the output path to `MyApp.exe`
- Click **Build Executable**

The result is a single executable with the selected resources embedded.

A complete example is available in [`examples/test-gui-app.ps1`](examples/test-gui-app.ps1).

---

## Configuration

### Basic settings

| Setting | Description | Example |
|---|---|---|
| Main Script | Primary PowerShell script to run | `scripts/main.ps1` |
| Name | Application name | `My PowerShell Tool` |
| Version | File version | `1.0.0` |
| Description | Executable description | `Internal support tool` |
| Company | Company or author name | `Example Company` |
| Copyright | Copyright text | `2026 Example Company` |
| Icon File | Icon for the executable | `icon.ico`, `icon.png`, `icon.jpg` |

### Execution options

| Option | Description | Default |
|---|---|---|
| Require Administrator | Requests UAC elevation | Off |
| Show PowerShell Window | Shows the PowerShell console | Off |
| Timeout | Maximum script runtime in minutes | `5` |
| Execution Policy | Policy used for the launched script | `Bypass` |
| Working Directory | Script working directory | `%TEMP%` |

### Assets

You can embed most file types, including:

- Images: PNG, JPG, GIF, BMP
- Config files: JSON, XML, INI, CFG
- Certificates: PFX, CER, CRT
- Data files: TXT, CSV, and other formats

The current per-file size limit is 100 MB.

---

## Notes on security

PSEBuilder-Unleashed includes validation to prevent common packaging issues, but it does not make unsafe scripts safe.

Current checks include:

- Resource size limits
- Filename validation
- Timeout range validation
- Version format validation
- Resource key validation
- Escaping for generated C# strings

At runtime, resources are extracted to a temporary directory and removed when the process exits. If your script handles secrets or sensitive files, review the extraction behavior before distributing the executable.

PSEBuilder-Unleashed does not digitally sign the generated executable. Sign the file separately if your environment requires code signing.

---

## Limitations

- Windows only
- The generated executable launches PowerShell internally
- Embedded resources are extracted to a temporary directory at runtime
- The taskbar may show the PowerShell icon because PowerShell is the running process
- Digital signing is not built in
- Large embedded assets increase executable size and startup time

For the taskbar icon limitation, a shortcut with a custom icon is the simplest workaround.

---

## Comparison

| Feature | PSEBuilder-Unleashed | PS2EXE | PowerChell | Other GUI Tools |
|---|---:|---:|---:|---:|
| GUI | Yes | No | No | Varies |
| PowerShell 7 support | Auto-detect | Limited | No | Varies |
| Multiple embedded files | Yes | No | Limited | Varies |
| Image-to-icon conversion | Yes | No | No | Varies |
| Assembly metadata | Yes | Basic | Basic | Varies |
| Avoids `Add-Type` file locks | Yes | No | No | Varies |
| External dependencies | No | No | No | Varies |

---

## Project structure

```text
psebuilder-unleashed/
├── PSEBuilderUnleashed.psd1    # Module manifest
├── PSEBuilderUnleashed.psm1    # Root module
├── PSEBuilder-Unleashed.ps1    # Launcher for GUI or CLI use
├── Resources/
│   └── MainWindow.xaml         # WPF layout
├── src/
│   ├── Logging.ps1             # Logging helpers
│   ├── Common.ps1              # Shared helpers
│   ├── CodeSigning.ps1         # Certificate and Authenticode helpers
│   ├── Build.ps1               # Internal build logic
│   ├── Cli.ps1                 # Invoke-PSEBuild
│   └── Ui.ps1                  # Show-PSEBuilder
├── LICENSE
└── README.md
```

Public commands:

- `Invoke-PSEBuild`
- `Show-PSEBuilder`
- `Get-PSEBuilderLog`

---

## Troubleshooting

### `C# compiler (csc.exe) not found`

Install or enable .NET Framework 4.0 or newer.

The compiler is usually located here:

```text
C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe
```

### `Compilation failed with exit code 1`

Try the following:

- Run the PowerShell script by itself first
- Rebuild with `-Verbose`, or call `Get-PSEBuilderLog`, to see the build log
- Make sure the script does not depend on hardcoded local paths

### `File is locked`

PSEBuilder-Unleashed compiles with `csc.exe` directly, which avoids the file-locking issues caused by in-process compilation.

If you still see a lock error, make sure the output file is not already running and is not open in another tool.

### Resources are not found

Embedded resources are extracted to the path stored in:

```powershell
$env:PS_RESOURCE_DIR
```

Use the helper function instead of hardcoding paths:

```powershell
$configPath = Get-ResourcePath "config.json"
```

### PowerShell icon appears in the taskbar

This can happen because the executable launches PowerShell as the running process.

The file icon should still apply to the generated `.exe`. For a cleaner taskbar icon, create a Windows shortcut and set the shortcut icon.

---

## Documentation

- [`RESOURCE-ACCESS-GUIDE.md`](docs/RESOURCE-ACCESS-GUIDE.md) — accessing embedded files from your scripts
- [`USAGE-GUIDE.md`](docs/USAGE-GUIDE.md) — detailed usage notes
- [`COMPREHENSIVE-DOCUMENTATION.md`](docs/COMPREHENSIVE-DOCUMENTATION.md) — technical reference
- [`PowerShell-GUI-Dark-Theme-Reference.md`](docs/PowerShell-GUI-Dark-Theme-Reference.md) — WPF theme notes
- [`POWERSHELL7-RESEARCH.md`](docs/POWERSHELL7-RESEARCH.md) — PowerShell 7 support notes

---

## Credits

PSEBuilder-Unleashed was inspired by existing PowerShell packaging tools and related research, including:

- [`PS2EXE`](https://github.com/MScholtes/PS2EXE) by MScholtes
- [`PowerChell`](https://github.com/scrt/PowerChell) by scrt
- [`Reinventing PowerShell`](https://itm4n.github.io/reinventing-powershell/) by itm4n
- [`PrivescCheck`](https://github.com/itm4n/PrivescCheck) by itm4n

Thanks to the PowerShell community for the tools, research, and examples that made this project easier to build.

---

## Contributing

Pull requests are welcome.

A few useful areas to work on:

- Configuration save/load
- Recent files menu
- Build history
- Drag-and-drop support
- Linux or .NET Core support
- Built-in signing workflow
- CI/CD examples

General flow:

1. Fork the repository.
2. Create a branch.
3. Make your changes.
4. Test the GUI and CLI paths.
5. Open a pull request.

---

## License

MIT License. See [`LICENSE`](LICENSE) for details.

Use this tool responsibly:

- Package scripts you own or are allowed to distribute
- Test generated executables before sharing them
- Do not use the tool to bypass security controls
- Do not use it to package malicious scripts
- Respect software licenses for anything you embed

---

## Support

- [GitHub Issues](https://github.com/sticksdev/PSEBuilder-unleashed/issues)
- [GitHub Discussions](https://github.com/sticksdev/PSEBuilder-unleashed/discussions)
- Project docs in the [`docs`](docs/) folder

---

## Roadmap

### 1.2

- Configuration save/load with JSON presets
- Recent files menu
- Build history
- Drag-and-drop file support

### Later

- Linux/.NET Core support
- Scriptable build templates
- Plugin architecture
- Built-in signing workflow

---

PSEBuilder-Unleashed keeps PowerShell packaging simple: choose a script, add the files it needs, and build an executable.