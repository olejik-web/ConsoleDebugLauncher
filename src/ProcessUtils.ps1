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

# Releases the process and primary thread handles without terminating the process.
function Close-Process {
    param(
        [PROCESS_INFORMATION]$ProcessInfo
    )
    $closeCode = $null
    $closeCode = [NativeMethods]::CloseHandle($ProcessInfo.hProcess)
    $win32Error = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    if ($closeCode -eq $false) {
        Write-Host "Warning: Unable to close process handle for PID: $($ProcessInfo.dwProcessId)."
        Write-Host "Details: $win32Error"
    }
    $closeCode = [NativeMethods]::CloseHandle($ProcessInfo.hThread)
    $win32Error = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    if ($closeCode -eq $false) {
        Write-Host "Warning: Unable to close thread handle for PID: $($ProcessInfo.dwProcessId)."
        Write-Host "Details: $win32Error"
    }
}