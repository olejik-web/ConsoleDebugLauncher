# ConsoleDebugLauncher
[English](README.md) | [Русский](README.ru.md)
<p>
  <img src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-blue" alt="Platform">
  <img src="https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg" alt="PowerShell">
</p>

Starts native Windows console application with UTF-8 output, automatically attaches Visual Studio 2022 debugger to it and returns exit code.

## Contents

- [ConsoleDebugLauncher](#consoledebuglauncher)
  - [Contents](#contents)
  - [Solved problem](#solved-problem)
  - [Requirements](#requirements)
  - [How install](#how-install)
  - [Fast start](#fast-start)
    - [1. Example building](#1-example-building)
    - [2. Launch Visual Studio 2022](#2-launch-visual-studio-2022)
    - [3. Utility launch](#3-utility-launch)
  - [Repository structure](#repository-structure)
  - [How it works](#how-it-works)
  - [Exit codes](#exit-codes)
  - [Known problems and limitations](#known-problems-and-limitations)
  - [Roadmap](#roadmap)

## Solved problem

Debugging a regular C++ console application on Windows involves two independent inconveniences:

1. **Console encoding.** By default, the Windows console uses an OEM code page (CP866 on Russian-language systems). As a result, Cyrillic text printed by programs using UTF-8 output may appear as garbled characters.
2. **Debugger attachment.** The Start Debugging command in Visual Studio requires a project or solution. To debug an existing .exe file, you have to use Debug → Attach to Process, which is time-consuming and makes it easy to attach to the wrong process.

ConsoleDebuggerLauncher solves both problems with a single command: it switches the console to UTF-8, launches the executable, attaches the Visual Studio debugger using the process ID (PID), waits for the process to exit, and returns its exit code.

## Requirements

- Windows 10 or Windows 11.
- **Visual Studio 2022 installed and already running.** The script connects to
  a running instance via COM (`VisualStudio.DTE.17.0`) and does not launch
  Visual Studio on its own.
- Windows PowerShell 5.1 or newer (included with Windows).
- A native (PE) executable. The file is validated by its `MZ` and `PE\0\0`
  signatures, not by its extension.

## How install

```bat
git clone https://github.com/olejik-web/ConsoleDebugLauncher.git
cd ConsoleDebugLauncher
```

There are no external dependencies: the utility consists of two files —
[`debug_utf8.bat`](debug_utf8.bat) and [`attach_debugger.ps1`](attach_debugger.ps1).
You can copy them into any folder if you don't need the example.

## Fast start

### 1. Example building

```bat
cd examples
cmake -S . -B build
cmake --build build --config Debug
```

With a multi-configuration generator (Visual Studio) the binary ends up in
`examples\build\Debug\ConsoleDebugLauncherExample.exe`; with a
single-configuration one (Ninja, MinGW Makefiles) it ends up in
`examples\build\ConsoleDebugLauncherExample.exe`.

For MSVC the example is built with the `/utf-8` flag, so string literals are
stored in the binary as UTF-8 regardless of the system code page.

### 2. Launch Visual Studio 2022

Launch Visual Studio 2022 and leave it open. It is recommended to open the
`examples` folder or a solution from it.

### 3. Utility launch

From the repository root:

```bat
debug_utf8.bat "examples\build\Debug\ConsoleDebugLauncherExample.exe"
```

The target file path is resolved relative to the current directory, while the
path to `attach_debugger.ps1` is resolved relative to `debug_utf8.bat` itself,
so the utility can be launched from any directory.

Expected output:

```
Visual Studio connected
Process ID: 12345
Attaching debugger...
Debugger attached
<Console for interacting with the application>
Application ExitCode: <return code inside the application>
Returned ExitCode: <script execution code>
```

The example prints a message and then waits for Enter in `std::cin.get()`, so
the script has time to attach to the already running process. To stop **before**
the output, uncomment the first `std::cin.get();` in
[`examples/main.cpp`](examples/main.cpp) — the process will wait before calling
`PrintMessage`, and a breakpoint in `PrintMessage` is guaranteed to hit.

## Repository structure

```
ConsoleDebugLauncher/
├── debug_utf8.bat        # entry point: chcp 65001, PowerShell call, exit code passthrough
├── attach_debugger.ps1   # PE validation, VS 2022 connection via COM, launching and debugging the target
└── examples/
    ├── CMakeLists.txt    # minimal C++17 example
    └── main.cpp          # Cyrillic UTF-8 output
```

## How it works

```
debug_utf8.bat  ->  attach_debugger.ps1  ->  Visual Studio 2022 (DTE COM)
```

```mermaid
flowchart TD
    A["debug_utf8.bat<br/>chcp 65001"] --> B["attach_debugger.ps1"]
    B --> C{"file exists<br/>and is it PE?"}
    C -- no --> E["exit 1"]
    C -- yes --> D{"VS 2022<br/>registered?"}
    D -- no --> E
    D -- yes --> F["COM: VisualStudio.DTE.17.0"]
    F -- error --> E
    F --> G["launch target process"]
    G --> H{"PID found in DTE<br/>within 20 s?"}
    H -- no --> I["exit 2"]
    H -- yes --> J["Attach()"]
    J -- error --> K["terminate process, exit 3"]
    J --> L["WaitForExit -> application exit code"]
```

## Exit codes

| Code | Meaning |
| --- | ------- |
| `0` | Success, the application exited normally |
| `1` | Validation error: target not found, file is not a PE, Visual Studio is not installed, or there is no COM connection to it |
| `2` | The launched process was not found in `LocalProcesses` within 20 seconds |
| `3` | `Attach()` failed; the target process was terminated |
| other | The application's own exit code |

`debug_utf8.bat` prints `Returned ExitCode: <code>` and returns the same value.

## Known problems and limitations

- **Multiple Visual Studio instances.** `GetActiveObject('VisualStudio.DTE.17.0')`
  returns a single DTE object from the Running Object Table, meaning that with
  several open windows it returns effectively an arbitrary instance. The script
  may connect to the wrong Visual Studio window. **Workaround:** keep exactly
  one Visual Studio 2022 instance open while using the utility. This is a known
  issue and is not fixed in the current version.
- **Visual Studio 2022 only.** The DTE ProgID is hardcoded as `17.0`. Visual
  Studio 2019 (`16.0`) is not supported, and the script never launches Visual
  Studio itself.
- **No arguments for the target application.** Only the path to the executable
  is accepted; the target's command-line arguments are not passed. Planned.
- **Fixed wait window.** The wait is hardcoded as 80 attempts of 250 ms
  (20 seconds). Applications that exit immediately will not be found and will
  return code `2`; if you need to attach right at startup, add a pause at
  launch (as done in the example).
- **A connection error terminates the target.** If `Attach()` throws an
  exception, the process is killed via `Stop-Process -Force` before the script
  exits.
- **The debug engine is chosen by DTE defaults.** For native C++ this is usually
  the native engine; managed and mixed targets are out of scope.
- **Windows only.** PE validation and DTE automation via COM are specific to
  Windows.

## Roadmap

None of the following has been implemented yet.

| ID | Item | Status |
| -- | ---- | ------ |
| P-1 | Pass command-line arguments to the target application | Planned |
| P-2 | Automatically select the required Visual Studio instance | Planned |
| P-3 | Attach the debugger before the target application runs user code | Priority task, needs a solution |
