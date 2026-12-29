$ErrorActionPreference = 'Stop'

# Checks the file's MZ and PE signatures to identify a Windows PE file.
function Test-PEFile {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $stream = $null
    $reader = $null

    try {
        $stream = [System.IO.File]::OpenRead($Path)
        $reader = [System.IO.BinaryReader]::new($stream)

        # 1. Check the MZ signature at the beginning of the file
        $mzSignature = $reader.ReadBytes(2)

        if ($mzSignature.Length -ne 2 -or
            $mzSignature[0] -ne 0x4D -or
            $mzSignature[1] -ne 0x5A) {
            return $false
        }

        # 2. Read the PE offset from the e_lfanew field
        $reader.BaseStream.Position = 0x3C

        if ($reader.BaseStream.Length -lt 0x40) {
            return $false
        }

        $peOffset = $reader.ReadUInt32()

        # 3. Check that 4 bytes are available at this offset
        if ($peOffset -gt ($reader.BaseStream.Length - 4)) {
            return $false
        }

        # 4. Check the PE signature (PE\0\0)
        $reader.BaseStream.Position = $peOffset
        $peSignature = $reader.ReadBytes(4)

        return (
            $peSignature.Length -eq 4 -and
            $peSignature[0] -eq 0x50 -and
            $peSignature[1] -eq 0x45 -and
            $peSignature[2] -eq 0x00 -and
            $peSignature[3] -eq 0x00
        )
    }
    catch {
        Write-Host $_.Exception.Message
        Write-Host $_.Exception.GetType().FullName
        return $false
    }
    finally {
        if ($null -ne $reader) {
            $reader.Dispose()
        }
        elseif ($null -ne $stream) {
            $stream.Dispose()
        }
    }
}

# Checks whether Visual Studio is registered and its executable exists.
function Test-VisualStudioInstalled {
    # Path to Visual Studio in Windows Registry
    $registryPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\devenv.exe"

    # Check whether the registry key exists
    if (-not (Test-Path $registryPath)) {
        return $false
    }

    # Get the path to devenv.exe from default registry value
    $key = Get-Item $registryPath
    $exePath = $key.GetValue("")

    # Check that getted path is not empty
    if ([string]::IsNullOrWhiteSpace($exePath)) {
        return $false
    }

    # Delete quotes around path, if present
    $exePath = $exePath.Trim('"')

    return Test-Path -LiteralPath $exePath -PathType Leaf
}

# Releases the process and primary thread handles without terminating the process.
function Close-Process {
    param(
        [PROCESS_INFORMATION]$ProcessInfo
    )
    [NativeMethods]::CloseHandle($ProcessInfo.hProcess) | Out-Null
    [NativeMethods]::CloseHandle($ProcessInfo.hThread) | Out-Null
}

# Resolve executable path
$exePath = [System.IO.Path]::GetFullPath($env:TARGET_EXE)

# Check whether the executable exists at the target path
if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    Write-Host "Executable not found: $exePath"
    exit 1
}

# Check whether the file is executable at the target path
if (-not (Test-PEFile -Path $exePath) ) {
    Write-Host "$exePath is not executable"
    exit 1
}

# Check that Visual Studio is installed and registered
if (-not (Test-VisualStudioInstalled)) {
    Write-Host "Error: Visual Studio is not installed or not registered."
    exit 1
}

# Try connect to Visual Studio
try {
    $dte = [Runtime.InteropServices.Marshal]::GetActiveObject(
        'VisualStudio.DTE.17.0'
    )
}
catch {
    Write-Host "Unable to connect to Visual Studio 2022."
    Write-Host "Details: $($_.Exception.Message)"
    exit 1
}

Write-Host 'Visual Studio connected'

# Start application
$startInfo = New-Object System.Diagnostics.ProcessStartInfo

$startInfo.FileName = $exePath
$startInfo.UseShellExecute = $false
$startInfo.CreateNoWindow = $false

Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public static class NativeMethods {
    // TODO (P-3): Заменить типы C++ на типы C# для P/Invoke, убрать аннотации SAL ([in, optional] и т. п.).
    // Указать CharSet.Unicode, объявить STARTUPINFO и PROCESS_INFORMATION, подключить класс через Add-Type.
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool CreateProcessW(
        string lpApplicationName,
        StringBuilder lpCommandLine,
        IntPtr lpProcessAttributes,
        IntPtr lpThreadAttributes,
        bool bInheritHandles,
        uint dwCreationFlags,
        IntPtr lpEnvironment,
        string lpCurrentDirectory,
        ref STARTUPINFO lpStartupInfo,
        out PROCESS_INFORMATION lpProcessInformation
    );
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint ResumeThread(IntPtr hThread);
}

[StructLayout(LayoutKind.Sequential)]
public struct PROCESS_INFORMATION
{
    public IntPtr hProcess;
    public IntPtr hThread;
    public uint dwProcessId;
    public uint dwThreadId;
}

[StructLayout(LayoutKind.Sequential)]
public struct STARTUPINFO
{
    public uint cb;
    public IntPtr lpReserved;
    public IntPtr lpDesktop;
    public IntPtr lpTitle;
    public uint dwX;
    public uint dwY;
    public uint dwXSize;
    public uint dwYSize;
    public uint dwXCountChars;
    public uint dwYCountChars;
    public uint dwFillAttribute;
    public uint dwFlags;
    public ushort wShowWindow;
    public ushort cbReserved2;
    public IntPtr lpReserved2;
    public IntPtr hStdInput;
    public IntPtr hStdOutput;
    public IntPtr hStdError;
}
'@

$startupInfo = [STARTUPINFO]::new()
$processInfo = [PROCESS_INFORMATION]::new()
$startupInfo.cb = [Runtime.InteropServices.Marshal]::SizeOf([type][STARTUPINFO])
$CREATE_SUSPENDED = [uint32]0x00000004


$created = [NativeMethods]::CreateProcessW(
    $exePath,
    $null,
    [IntPtr]::Zero,
    [IntPtr]::Zero,
    $false,
    $CREATE_SUSPENDED,
    [IntPtr]::Zero,
    [NullString]::Value,
    [ref]$startupInfo,
    [ref]$processInfo
)

if (-not $created) {
    $errorCode = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    Write-Host "Unable to create process for executable: $exePath"
    Write-Host "Error code: $errorCode"
    exit 1
}

$p = [System.Diagnostics.Process]::GetProcessById($processInfo.dwProcessId)

Write-Host "Process ID: $($processInfo.dwProcessId)"

# Find process in Visual Studio
$target = $null

$ProgressParameters = @{
    ID               = 1
    ParentId         = 0
    Activity         = 'ConsoleDebugLauncher'
    Status           = 'Searching for target process'
    CurrentOperation = 'Waiting for process detection'
}

for ($i = 0; $i -lt 80 -and -not $target; $i++) {
    $target = $dte.Debugger.LocalProcesses |
        Where-Object { $_.ProcessID -eq $processInfo.dwProcessId } |
        Select-Object -First 1
    Write-Progress @ProgressParameters -PercentComplete (($i / 80) * 100)
    if (-not $target) {
        Start-Sleep -Milliseconds 250
    }
}

# Check that DTE found application process
if (-not $target) {
    Write-Host "Unable to find process with PID: $($processInfo.dwProcessId) in Visual Studio."
    Stop-Process -Id $processInfo.dwProcessId -Force -ErrorAction SilentlyContinue
    Close-Process -ProcessInfo $processInfo
    exit 2
}

Write-Progress @ProgressParameters -Completed

# Attach debugger
Write-Host 'Attaching debugger...'

try {
    $target.Attach()
}
catch {
    Write-Host "Unable to attach debugger to target process."
    Write-Host "Details: $($_.Exception.Message)"

    Stop-Process -Id $processInfo.dwProcessId -Force -ErrorAction SilentlyContinue
    Close-Process -ProcessInfo $processInfo
    exit 3
}

$debugged = $null
for ($i = 0; $i -lt 80 -and -not $debugged; $i++) {
    $debugged = $dte.Debugger.DebuggedProcesses |
        Where-Object { $_.ProcessID -eq $processInfo.dwProcessId } |
        Select-Object -First 1
    if (-not $debugged) {
        Start-Sleep -Milliseconds 250
    }
}

if (-not $debugged) {
    Write-Host "Unable to find debugged process with PID: $($processInfo.dwProcessId) in Visual Studio."
    Stop-Process -Id $processInfo.dwProcessId -Force -ErrorAction SilentlyContinue
    Close-Process -ProcessInfo $processInfo
    exit 4
}

Write-Host 'Debugger attached'

$resumeResult = [NativeMethods]::ResumeThread($processInfo.hThread)

if ($resumeResult -eq [uint32]::MaxValue) {
    Write-Host "Unable to resume thread for process with PID: $($processInfo.dwProcessId)."
    Stop-Process -Id $processInfo.dwProcessId -Force -ErrorAction SilentlyContinue
    Close-Process -ProcessInfo $processInfo
    exit 5
}

if ($resumeResult -ne 1) {
    Write-Host "Warning: ResumeThread returned $resumeResult for process with PID: $($processInfo.dwProcessId)."
    Stop-Process -Id $processInfo.dwProcessId -Force -ErrorAction SilentlyContinue
    Close-Process -ProcessInfo $processInfo
    exit 6
}

# Wait for application
$p.WaitForExit()
$applicationExitCode = $p.ExitCode
Close-Process -ProcessInfo $processInfo
$p.Dispose()
Write-Host "Application ExitCode: $($applicationExitCode)"  
exit $applicationExitCode