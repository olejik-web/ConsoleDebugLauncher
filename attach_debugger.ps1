$ErrorActionPreference = 'Stop'

# Load external helper scripts and native API declarations required by the launcher.
Add-Type -Path (Join-Path $PSScriptRoot 'src\NativeMethods.cs')
. (Join-Path $PSScriptRoot 'src\VisualStudioUtils.ps1')
. (Join-Path $PSScriptRoot 'src\ProcessUtils.ps1')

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

$p = $null
$completedNormally = $false
try {
    $p = [System.Diagnostics.Process]::GetProcessById($processInfo.dwProcessId)

    # Open the process handle before resuming the primary thread
    # to preserve access to the exit code of short-lived processes.
    $null = $p.Handle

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
        exit 4
    }

    Write-Host 'Debugger attached'

    $resumeResult = [NativeMethods]::ResumeThread($processInfo.hThread)
    $win32Error = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()

    if ($resumeResult -eq [uint32]::MaxValue) {
        Write-Host "Unable to resume thread for process with PID: $($processInfo.dwProcessId)."
        Write-Host "Details: $win32Error"
        exit 5
    }

    if ($resumeResult -ne 1) {
        Write-Host "Warning: ResumeThread returned $resumeResult for process with PID: $($processInfo.dwProcessId)."
        exit 6
    }
    # Wait for application
    $p.WaitForExit()
    $applicationExitCode = $p.ExitCode
    $completedNormally = $true
}
catch {
    Write-Host "Unexpected error while debugging the application."
    Write-Host "Details: $($_.Exception.Message)"
    exit 7
}
finally {
    if (-not $completedNormally) {
        try {
            Stop-Process -Id $processInfo.dwProcessId -Force -ErrorAction Stop
        }
        catch {
            Write-Host "Warning: Unable to terminate process with PID: $($processInfo.dwProcessId)."
            Write-Host "Details: $($_.Exception.Message)"
        }
    }
    Close-Process -ProcessInfo $processInfo
    if ($p -ne $null) {
        $p.Dispose()
    }
}
Write-Host "Application ExitCode: $($applicationExitCode)"  
exit $applicationExitCode