# Compiles the script + assets into a standalone .exe. Parameter-driven (no GUI
# dependency) so the GUI, the CLI, and importing scripts all share this one path.
function Build-Executable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MainScriptPath,
        [Parameter(Mandatory)][string]$OutputPath,
        [object[]]$Assets = @(),
        [bool]$ShowWindow = $false,
        [bool]$RequireAdmin = $false,
        [bool]$EnforceAdmin = $false,
        [string]$EnforceMessage = '',
        [string]$EnforceTitle = '',
        [string]$ExecutionPolicy = 'Bypass',
        [int]$TimeoutMinutes = 5,
        [string]$Title = '',
        [string]$Description = '',
        [string]$Company = '',
        [string]$Copyright = '',
        [string]$ProductVersion = '1.0.0.0',
        [string]$IconPath = '',
        [System.Security.Cryptography.X509Certificates.X509Certificate2]$SigningCertificate,
        [string]$TimestampServer = 'http://timestamp.digicert.com'
    )

    Write-DebugLog "Building '$OutputPath' from '$MainScriptPath'"

    try {
        if (-not (Test-Path $MainScriptPath)) {
            throw "Main script not found: $MainScriptPath"
        }

        # Resources are embedded via csc.exe /resource: (not as C# string literals).
        # String literals live in the assembly's user-string heap, hard-capped at ~16 MB:
        # a large script overflows it (CS0013) and no line-chunking can fix that. Manifest
        # resources have no such cap and avoid base64's 33% bloat (raw bytes, read verbatim).
        Write-DebugLog "Embedding resources..."
        $resourceFiles = @()

        $tempResourceDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "PSEBuilder_res_$([Guid]::NewGuid().ToString('N').Substring(0,8))")
        [void][System.IO.Directory]::CreateDirectory($tempResourceDir)

        # Embed main script (written as UTF-8 bytes, no BOM - matches runtime read)
        $mainScriptContent = Get-Content -Path $MainScriptPath -Raw -Encoding UTF8
        $mainScriptBytes = [System.Text.Encoding]::UTF8.GetBytes($mainScriptContent)
        $mainScriptFile = [System.IO.Path]::Combine($tempResourceDir, "script_main.bin")
        [System.IO.File]::WriteAllBytes($mainScriptFile, $mainScriptBytes)
        $resourceFiles += @{ LogicalName = "script_main"; Path = $mainScriptFile }
        Write-DebugLog "  Embedded main script ($($mainScriptBytes.Length) bytes)"

        foreach ($asset in $Assets) {
            if (Test-Path $asset.FilePath) {
                $logicalName = "asset_$($asset.Name)"

                if ($logicalName -notmatch '^[a-zA-Z0-9_\.\-]+$') {
                    Write-DebugLog "WARNING: Skipping asset with unsafe name: $($asset.Name)" "WARN"
                    continue
                }

                # Copy to a comma/space-free staging path so the /resource: argument is simple
                $assetTempFile = [System.IO.Path]::Combine($tempResourceDir, "asset_$([Guid]::NewGuid().ToString('N').Substring(0,8)).bin")
                [System.IO.File]::Copy($asset.FilePath, $assetTempFile, $true)
                $resourceFiles += @{ LogicalName = $logicalName; Path = $assetTempFile }
                Write-DebugLog "  Embedded asset: $($asset.Name) ($((Get-Item $asset.FilePath).Length) bytes)"
            }
        }

        Write-DebugLog "Total resources embedded: $($resourceFiles.Count)"

        # Escapes a string for safe embedding inside a C# string literal.
        function Escape-CSharpString {
            param([string]$String)

            if (-not $String) { return "" }

            $sb = New-Object System.Text.StringBuilder
            foreach ($char in $String.ToCharArray()) {
                switch ($char) {
                    '\' { [void]$sb.Append('\\') }
                    '"' { [void]$sb.Append('\"') }
                    "`n" { [void]$sb.Append('\n') }
                    "`r" { [void]$sb.Append('\r') }
                    "`t" { [void]$sb.Append('\t') }
                    "`0" { [void]$sb.Append('\0') }
                    default {
                        if ([int]$char -lt 32 -or [int]$char -gt 126) {
                            # Escape non-printable and non-ASCII as unicode
                            [void]$sb.AppendFormat('\u{0:x4}', [int]$char)
                        } else {
                            [void]$sb.Append($char)
                        }
                    }
                }
            }
            return $sb.ToString()
        }

        # Runtime loader (C#): read each manifest resource into a byte[] keyed by name.
        $resourcesCode = @'
var resources = new Dictionary<string, byte[]>();
                Assembly __asm = Assembly.GetExecutingAssembly();
                foreach (string __rn in __asm.GetManifestResourceNames())
                {
                    using (Stream __rs = __asm.GetManifestResourceStream(__rn))
                    {
                        if (__rs == null) { continue; }
                        using (MemoryStream __ms = new MemoryStream())
                        {
                            __rs.CopyTo(__ms);
                            resources[__rn] = __ms.ToArray();
                        }
                    }
                }
'@

        if ([string]::IsNullOrWhiteSpace($ProductVersion)) { $ProductVersion = '1.0.0.0' }

        # Soft elevation (runtime RunAs) only applies when EnforceAdmin is off. With
        # EnforceAdmin the embedded manifest forces elevation before the process starts,
        # so no runtime RunAs is needed (and a declined prompt means it never launches).
        $useRunAs = $RequireAdmin -and -not $EnforceAdmin

        $windowStyle     = if ($ShowWindow) { "Normal" } else { "Hidden" }
        $executionPolicy = if ([string]::IsNullOrWhiteSpace($ExecutionPolicy)) { "Bypass" } else { $ExecutionPolicy }
        $requireAdminCs   = $useRunAs.ToString().ToLower()
        $showWindowCs     = $ShowWindow.ToString().ToLower()
        $timeoutMinutes   = $TimeoutMinutes
        $enforceMessageCs = Escape-CSharpString $EnforceMessage
        $enforceTitleCs   = Escape-CSharpString $EnforceTitle

        # Unique namespace per build to avoid type conflicts across rebuilds
        $namespace = "PSExecutor_$([Guid]::NewGuid().ToString('N').Substring(0,8))"

        # Escape metadata for embedding into the C# source
        $escapedTitle       = Escape-CSharpString $Title
        $escapedDescription = Escape-CSharpString $Description
        $escapedCompany     = Escape-CSharpString $Company
        $escapedCopyright   = Escape-CSharpString $Copyright
        $escapedVersion     = Escape-CSharpString $ProductVersion

        $csharpCode = @"
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Diagnostics;
using System.Security.Principal;
using System.Reflection;
using System.Linq;
using System.Windows.Forms;
using System.Drawing;

[assembly: AssemblyTitle("$escapedTitle")]
[assembly: AssemblyDescription("$escapedDescription")]
[assembly: AssemblyCompany("$escapedCompany")]
[assembly: AssemblyProduct("$escapedTitle")]
[assembly: AssemblyCopyright("Copyright Â© $escapedCopyright")]
[assembly: AssemblyVersion("$escapedVersion")]
[assembly: AssemblyFileVersion("$escapedVersion")]

namespace $namespace
{
    /// <summary>
    /// Hidden form that hosts PowerShell child process and displays custom icon in taskbar
    /// </summary>
    class PowerShellHostForm : Form
    {
        private Process _process;
        private Timer _monitorTimer;
        private int _exitCode = 0;
        private int _timeoutMinutes = 0;
        private DateTime _startTime;

        public int ExitCode { get { return _exitCode; } }

        public PowerShellHostForm(int timeoutMinutes)
        {
            _timeoutMinutes = timeoutMinutes;
            _startTime = DateTime.Now;

            // Configure form to be invisible but show in taskbar
            var titleAttr = Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyTitleAttribute>();
            this.Text = titleAttr != null ? titleAttr.Title : "PowerShell Application";
            this.Size = new Size(1, 1);
            this.StartPosition = FormStartPosition.Manual;
            this.Location = new Point(-10000, -10000);
            this.ShowInTaskbar = true;
            this.WindowState = FormWindowState.Minimized;
            this.Opacity = 0.01; // Nearly invisible but still registers in taskbar

            // Extract and set icon
            try
            {
                string exePath = Assembly.GetExecutingAssembly().Location;
                this.Icon = Icon.ExtractAssociatedIcon(exePath);
            }
            catch
            {
                // Fallback to default icon if extraction fails
            }

            // Setup process monitor
            _monitorTimer = new Timer();
            _monitorTimer.Interval = 100; // Check every 100ms
            _monitorTimer.Tick += MonitorProcess;
        }

        public void StartPowerShellProcess(Process process)
        {
            _process = process;
            _monitorTimer.Start();
        }

        private void MonitorProcess(object sender, EventArgs e)
        {
            if (_process != null)
            {
                // Check for timeout
                if (_timeoutMinutes > 0)
                {
                    TimeSpan elapsed = DateTime.Now - _startTime;
                    if (elapsed.TotalMinutes >= _timeoutMinutes)
                    {
                        try
                        {
                            if (!_process.HasExited)
                            {
                                _process.Kill();
                                _exitCode = -1;
                            }
                        }
                        catch { }
                        _monitorTimer.Stop();
                        this.Close();
                        return;
                    }
                }

                // Check if process exited
                if (_process.HasExited)
                {
                    _exitCode = _process.ExitCode;
                    _monitorTimer.Stop();
                    this.Close();
                }
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_monitorTimer != null)
                {
                    _monitorTimer.Dispose();
                }
            }
            base.Dispose(disposing);
        }
    }

    class Program
    {
        static void Main(string[] args)
        {
            try
            {
                bool requireAdmin = $requireAdminCs;
                if (requireAdmin && !IsRunningAsAdmin())
                {
                    if (RestartAsAdmin())
                    {
                        return;  // elevated instance launched; this one steps aside
                    }

                    // UAC was declined (or elevation failed). If a message was configured,
                    // show it and stop; otherwise carry on as the normal (non-elevated) user.
                    string enforceMessage = "$enforceMessageCs";
                    string enforceTitle = "$enforceTitleCs";
                    if (enforceMessage.Length > 0)
                    {
                        MessageBox.Show(enforceMessage, enforceTitle.Length > 0 ? enforceTitle : "Administrator privileges required");
                        return;
                    }
                }

                $resourcesCode

                string scriptName = "main";
                string resourceKey = "script_" + scriptName;

                if (!resources.ContainsKey(resourceKey))
                {
                    Console.WriteLine("Error: Default script not found in embedded resources.");
                    Environment.Exit(1);
                    return;
                }

                byte[] scriptBytes = resources[resourceKey];
                string scriptContent = Encoding.UTF8.GetString(scriptBytes);

                string tempDir = Path.Combine(Path.GetTempPath(), "PSExecutor_" + Guid.NewGuid().ToString());
                Directory.CreateDirectory(tempDir);

                string scriptPath = Path.Combine(tempDir, scriptName + ".ps1");
                File.WriteAllText(scriptPath, scriptContent, Encoding.UTF8);

                foreach (var resource in resources)
                {
                    if (resource.Key != resourceKey)
                    {
                        string resourceName = resource.Key
                            .Replace("cert_", "")
                            .Replace("asset_", "")
                            .Replace("script_", "");

                        string extension = "";
                        if (resource.Key.StartsWith("script_"))
                        {
                            extension = ".ps1";
                        }
                        else if (resource.Key.StartsWith("cert_"))
                        {
                            extension = ".pfx";
                        }
                        else if (resource.Key.StartsWith("asset_"))
                        {
                            // Asset filenames already include their extension (e.g., "test.txt", "image.png")
                            // Only add .dat if the filename truly has no extension
                            string fileExt = Path.GetExtension(resourceName);
                            if (string.IsNullOrEmpty(fileExt))
                            {
                                extension = ".dat";
                            }
                            // Otherwise extension is empty string because resourceName already has it
                        }

                        string resourcePath = Path.Combine(tempDir, resourceName + extension);
                        File.WriteAllBytes(resourcePath, resource.Value);
                    }
                }

                // Set environment variable so PowerShell script can find resources
                Environment.SetEnvironmentVariable("PS_RESOURCE_DIR", tempDir, EnvironmentVariableTarget.Process);

                // Automatic PowerShell 7+ detection with fallback to 5.1
                string psExecutable = FindPowerShellExecutable();
                string psVersion = psExecutable.Contains("pwsh") ? "PowerShell 7+" : "Windows PowerShell 5.1";

                if ($showWindowCs)
                {
                    Console.WriteLine("Using: " + psVersion + " (" + psExecutable + ")");
                }

                string psCommand = string.Format("-ExecutionPolicy $executionPolicy -File \`"{0}\`"", scriptPath);

                if (args.Length > 0)
                {
                    psCommand += " " + string.Join(" ", args);
                }

                var psi = new ProcessStartInfo
                {
                    FileName = psExecutable,
                    Arguments = psCommand,
                    UseShellExecute = false,
                    CreateNoWindow = !$showWindowCs,
                    WindowStyle = ProcessWindowStyle.$windowStyle,
                    WorkingDirectory = tempDir
                };

                Process process;

                if ($showWindowCs)
                {
                    // Show window - no output redirection
                    process = Process.Start(psi);
                }
                else
                {
                    // Hide window - redirect output
                    psi.RedirectStandardOutput = true;
                    psi.RedirectStandardError = true;
                    process = Process.Start(psi);

                    string output = process.StandardOutput.ReadToEnd();
                    string errors = process.StandardError.ReadToEnd();
                    if (!string.IsNullOrEmpty(output)) Console.WriteLine(output);
                    if (!string.IsNullOrEmpty(errors)) Console.Error.WriteLine(errors);
                }

                int timeoutMinutes = $timeoutMinutes;
                int exitCode = 0;

                // Check if icon was embedded to decide on GUI vs console mode
                bool hasIcon = false;
                try
                {
                    Icon testIcon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
                    hasIcon = (testIcon != null && testIcon.Handle != IntPtr.Zero);
                }
                catch { }

                // Use GUI wrapper for taskbar icon display when:
                // 1. Icon is embedded
                // 2. ShowWindow is false (don't show PowerShell console)
                if (hasIcon && !$showWindowCs)
                {
                    // Use Windows Forms for proper taskbar icon display
                    Application.EnableVisualStyles();
                    Application.SetCompatibleTextRenderingDefault(false);

                    var form = new PowerShellHostForm(timeoutMinutes);
                    form.StartPowerShellProcess(process);
                    Application.Run(form);

                    exitCode = form.ExitCode;
                }
                else
                {
                    // Original console-based waiting (for ShowWindow=true or no icon)
                    bool exited = false;
                    if (timeoutMinutes > 0)
                    {
                        exited = process.WaitForExit(timeoutMinutes * 60 * 1000);
                        if (!exited)
                        {
                            Console.WriteLine("Process timed out after {0} minutes. Terminating...", timeoutMinutes);
                            process.Kill();
                        }
                    }
                    else
                    {
                        process.WaitForExit();
                        exited = true;
                    }

                    exitCode = exited ? process.ExitCode : -1;
                }

                try
                {
                    Directory.Delete(tempDir, true);
                }
                catch { }

                Environment.Exit(exitCode);
            }
            catch (Exception ex)
            {
                Console.WriteLine("Fatal error: " + ex.Message);
                Environment.Exit(1);
            }
        }

        static bool IsRunningAsAdmin()
        {
            try
            {
                WindowsIdentity identity = WindowsIdentity.GetCurrent();
                WindowsPrincipal principal = new WindowsPrincipal(identity);
                return principal.IsInRole(WindowsBuiltInRole.Administrator);
            }
            catch
            {
                return false;
            }
        }

        // Relaunches this exe elevated. Returns true if the elevated process started,
        // false if the user declined the UAC prompt (or elevation otherwise failed).
        static bool RestartAsAdmin()
        {
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = System.Reflection.Assembly.GetExecutingAssembly().Location,
                    UseShellExecute = true,
                    Verb = "runas"
                };
                Process.Start(psi);
                return true;
            }
            catch
            {
                return false;
            }
        }

        /// <summary>
        /// Finds PowerShell executable with preference for PowerShell 7+ (pwsh.exe)
        /// Falls back to Windows PowerShell 5.1 (powershell.exe) if pwsh not found
        /// </summary>
        static string FindPowerShellExecutable()
        {
            // First try PowerShell 7+ (pwsh.exe)
            string pwsh = FindExecutableInPath("pwsh.exe");
            if (!string.IsNullOrEmpty(pwsh))
            {
                return pwsh;
            }

            // Fallback to Windows PowerShell 5.1 (powershell.exe)
            string ps5 = FindExecutableInPath("powershell.exe");
            if (!string.IsNullOrEmpty(ps5))
            {
                return ps5;
            }

            // Last resort: return powershell.exe and let OS handle the error
            return "powershell.exe";
        }

        /// <summary>
        /// Searches for executable in PATH environment variable
        /// </summary>
        static string FindExecutableInPath(string executableName)
        {
            try
            {
                string pathEnv = Environment.GetEnvironmentVariable("PATH");
                if (string.IsNullOrEmpty(pathEnv))
                {
                    return null;
                }

                var paths = pathEnv.Split(';').Where(p => !string.IsNullOrWhiteSpace(p));

                foreach (string dir in paths)
                {
                    try
                    {
                        string fullPath = Path.Combine(dir.Trim(), executableName);
                        if (File.Exists(fullPath))
                        {
                            return fullPath;
                        }
                    }
                    catch
                    {
                        // Skip invalid paths
                        continue;
                    }
                }
            }
            catch
            {
                // PATH parsing failed
            }

            return null;
        }
    }
}
"@

        # Locate csc.exe (.NET Framework C# compiler)
        $cscPath = $null
        $frameworkPaths = @(
            "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
            "C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe"
        )

        foreach ($path in $frameworkPaths) {
            if (Test-Path $path) {
                $cscPath = $path
                break
            }
        }

        if (-not $cscPath) {
            throw "C# compiler (csc.exe) not found. Please ensure .NET Framework 4.0+ is installed."
        }

        $iconPath = $null
        $tempIcoPath = $null
        $tempManifest = $null

        if (-not [string]::IsNullOrWhiteSpace($IconPath) -and (Test-Path $IconPath)) {

            $iconPath = $IconPath
            $iconExtension = [System.IO.Path]::GetExtension($iconPath).ToLower()

            # A non-.ico image must be rebuilt into a multi-size .ico for /win32icon
            if ($iconExtension -ne ".ico") {
                Write-DebugLog "Converting $iconExtension to ICO format..."

                $sourceImage = $null
                $iconStream = $null
                $writer = $null

                try {
                    Add-Type -AssemblyName System.Drawing
                    $sourceImage = [System.Drawing.Image]::FromFile($iconPath)
                    $tempIcoPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "temp_icon_$([Guid]::NewGuid().ToString()).ico")

                    $sizes = @(16, 32, 48, 256)
                    $iconStream = New-Object System.IO.MemoryStream
                    $writer = New-Object System.IO.BinaryWriter($iconStream)

                    # ICONDIR header
                    $writer.Write([UInt16]0)  # Reserved
                    $writer.Write([UInt16]1)  # Type (ICO)
                    $writer.Write([UInt16]$sizes.Count)  # Number of images

                    $directoryOffset = $iconStream.Position
                    $imageDataOffset = $directoryOffset + (16 * $sizes.Count)

                    # Render the source into a PNG for each icon size
                    $imageData = @()
                    foreach ($size in $sizes) {
                        $bitmap = $null
                        $graphics = $null
                        $pngStream = $null

                        try {
                            $bitmap = New-Object System.Drawing.Bitmap($size, $size)
                            $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
                            $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                            $graphics.DrawImage($sourceImage, 0, 0, $size, $size)

                            $pngStream = New-Object System.IO.MemoryStream
                            $bitmap.Save($pngStream, [System.Drawing.Imaging.ImageFormat]::Png)
                            $pngBytes = $pngStream.ToArray()

                            $imageData += @{
                                Size = $size
                                Data = $pngBytes
                                Offset = $imageDataOffset
                                Length = $pngBytes.Length
                            }
                            $imageDataOffset += $pngBytes.Length

                        } finally {
                            if ($graphics) { $graphics.Dispose() }
                            if ($pngStream) { $pngStream.Dispose() }
                            if ($bitmap) { $bitmap.Dispose() }
                        }
                    }

                    # ICONDIRENTRY table
                    foreach ($imgData in $imageData) {
                        $size = $imgData.Size
                        $width = if ($size -eq 256) { 0 } else { $size }
                        $height = if ($size -eq 256) { 0 } else { $size }

                        $writer.Write([Byte]$width)
                        $writer.Write([Byte]$height)
                        $writer.Write([Byte]0)
                        $writer.Write([Byte]0)
                        $writer.Write([UInt16]1)
                        $writer.Write([UInt16]32)
                        $writer.Write([UInt32]$imgData.Length)
                        $writer.Write([UInt32]$imgData.Offset)
                    }

                    # Image bitmaps
                    foreach ($imgData in $imageData) {
                        $writer.Write($imgData.Data)
                    }

                    $writer.Flush()
                    [System.IO.File]::WriteAllBytes($tempIcoPath, $iconStream.ToArray())

                    $iconPath = $tempIcoPath
                    Write-DebugLog "Converted to ICO: $iconPath"

                } catch {
                    Write-DebugLog "WARNING: Image to ICO conversion failed: $($_.Exception.Message)" "WARN"
                    Write-DebugLog "Please use a .ico file instead of $iconExtension" "WARN"
                    $iconPath = $null
                } finally {
                    if ($writer) { $writer.Dispose() }
                    if ($iconStream) { $iconStream.Dispose() }
                    if ($sourceImage) { $sourceImage.Dispose() }
                }
            }
        }

        $tempCS = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "PSEBuilder_$([Guid]::NewGuid().ToString('N').Substring(0,8)).cs")
        [System.IO.File]::WriteAllText($tempCS, $csharpCode, [System.Text.Encoding]::UTF8)

        $compilerArgs = @(
            "/target:winexe",
            "/platform:anycpu",
            "/out:`"$OutputPath`"",
            "/reference:System.dll",
            "/reference:System.Core.dll",
            "/reference:System.Windows.Forms.dll",
            "/reference:System.Drawing.dll",
            "/optimize+",
            "/nologo"
        )

        if ($iconPath) {
            $compilerArgs += "/win32icon:`"$iconPath`""
        } elseif (-not [string]::IsNullOrWhiteSpace($IconPath)) {
            Write-DebugLog "Icon file not found, using default: $IconPath" "WARN"
        }

        # EnforceAdmin: embed a requireAdministrator manifest so Windows elevates the exe
        # before it starts. This is OS-enforced; a declined UAC prompt blocks launch
        # entirely (no message / fallback is possible in this mode, unlike RunAs).
        if ($EnforceAdmin) {
            $tempManifest = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "PSEBuilder_$([Guid]::NewGuid().ToString('N').Substring(0,8)).manifest")
            $manifestXml = @'
<?xml version="1.0" encoding="utf-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security>
      <requestedPrivileges>
        <requestedExecutionLevel level="requireAdministrator" uiAccess="false" />
      </requestedPrivileges>
    </security>
  </trustInfo>
</assembly>
'@
            [System.IO.File]::WriteAllText($tempManifest, $manifestXml, (New-Object System.Text.UTF8Encoding($false)))
            $compilerArgs += "/win32manifest:`"$tempManifest`""
            Write-DebugLog "EnforceAdmin: embedding requireAdministrator manifest"
            if (-not [string]::IsNullOrWhiteSpace($EnforceMessage)) {
                Write-DebugLog "EnforceMessage/EnforceTitle are ignored when EnforceAdmin is set (a declined manifest prompt blocks launch)." "WARN"
            }
        }

        foreach ($r in $resourceFiles) {
            $compilerArgs += "/resource:`"$($r.Path)`",$($r.LogicalName)"
        }

        $compilerArgs += "`"$tempCS`""

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $cscPath
        $psi.Arguments = $compilerArgs -join ' '
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true

        $process = [System.Diagnostics.Process]::Start($psi)

        # Read both output streams asynchronously to avoid a redirected-pipe deadlock,
        # then wait in short slices while pumping the UI dispatcher so the window does
        # not freeze during compilation of large executables.
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()

        while (-not $process.WaitForExit(50)) {
            Invoke-UIRefresh
        }
        # Final wait ensures async stream readers have fully drained.
        $process.WaitForExit()

        $stdout = $stdoutTask.Result
        $stderr = $stderrTask.Result
        $exitCode = $process.ExitCode

        Write-DebugLog "Compiler exit code: $exitCode"
        if ($stdout) { Write-DebugLog "Compiler output: $stdout" }
        if ($stderr) { Write-DebugLog "Compiler errors: $stderr" }

        # Cleanup temporary files (best effort)
        if (Test-Path $tempCS) { Remove-Item -Path $tempCS -Force -ErrorAction SilentlyContinue }
        if ($tempIcoPath -and (Test-Path $tempIcoPath)) { Remove-Item -Path $tempIcoPath -Force -ErrorAction SilentlyContinue }
        if ($tempManifest -and (Test-Path $tempManifest)) { Remove-Item -Path $tempManifest -Force -ErrorAction SilentlyContinue }
        if ($tempResourceDir -and (Test-Path $tempResourceDir)) { Remove-Item -Path $tempResourceDir -Recurse -Force -ErrorAction SilentlyContinue }

        if ($exitCode -ne 0) {
            throw "Compilation failed with exit code $exitCode. Error: $stderr"
        }

        # Release lingering file handles before signing / returning
        [System.GC]::Collect()
        [System.GC]::WaitForPendingFinalizers()
        [System.GC]::Collect()

        if (-not (Test-Path $OutputPath)) {
            throw "Build completed but output file was not created."
        }

        Write-DebugLog "Build succeeded: $OutputPath ($([Math]::Round((Get-Item $OutputPath).Length / 1KB, 2)) KB)"

        # Optional code signing
        if ($SigningCertificate) {
            try {
                $ts = if ([string]::IsNullOrWhiteSpace($TimestampServer)) { "http://timestamp.digicert.com" } else { $TimestampServer }
                Write-DebugLog "Signing executable (timestamp: $ts)..."
                $signResult = Invoke-ExecutableSigning -FilePath $OutputPath -Certificate $SigningCertificate -TimestampServer $ts
                if ($signResult.Success) {
                    Write-DebugLog "Executable signed successfully"
                } else {
                    Write-DebugLog "Signing failed: $($signResult.Message)" "WARN"
                }
            } catch {
                Write-DebugLog "Error during code signing: $($_.Exception.Message)" "WARN"
            }
        }

        return $true

    } catch {
        Write-DebugLog "Build failed: $($_.Exception.Message)" "ERROR"
        throw
    }
}
