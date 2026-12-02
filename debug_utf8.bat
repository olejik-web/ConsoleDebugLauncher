:: .\debug_utf8.bat "C:\Users\Olegator\Desktop\AI-Diagnostics-Helper\build\x64-debug\AI-Diagnostics-Helper.exe"
@echo off
chcp 65001 >nul
if errorlevel 1 (
    echo ERROR: Failed to switch console code page to UTF-8.
    exit /b 1
)

:: Validate target executable path
if "%~1"=="" (
    echo Error: Target executable path was not specified.
    echo Usage: debug_utf8.bat "path\to\application.exe"
    exit /b 1
)

set "TARGET_EXE=%~1"
echo BAT continued
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0attach_debugger.ps1"

set "RESULT=%ERRORLEVEL%"

echo Returned ExitCode: %RESULT%

echo BAT finished

exit /b %RESULT%