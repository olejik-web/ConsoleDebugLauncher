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