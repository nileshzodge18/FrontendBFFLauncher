# BFF Frontend Launcher

A Windows GUI tool for managing GPP Frontend (UI) and BFF (Backend-for-Frontend) services. Built entirely in PowerShell with WinForms, it provides a modern dark-themed interface to start, stop, monitor, and restart both services with a single click.

![Platform](https://img.shields.io/badge/platform-Windows-blue)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue)

## Features

- **Version Selector** – Choose between multiple GPP versions (e.g., 4.7.0, 4.6.24) at launch.
- **Start / Stop / Restart** – Control BFF and Frontend UI services individually or together.
- **Parallel Startup** – "Start Both" launches services concurrently and polls ports simultaneously.
- **Port-Based Health Check** – Automatically detects service readiness by probing configured TCP ports.
- **Managed vs External Detection** – Distinguishes between processes launched by the tool and those started externally.
- **Auto-Monitor** – Optional 30-second polling timer that automatically restarts crashed managed services.
- **Activity Log** – Timestamped event log within the UI for visibility into operations.
- **Clean Shutdown** – Kills managed process trees on application close.
- **Desktop Shortcut & Icon** – Includes a script to generate a custom `.ico` and a pinnable `.lnk` shortcut.

## Files

| File | Description |
|------|-------------|
| `StartBFFandUI.ps1` | Main launcher script – version selector dialog + control panel GUI. |
| `StartBFFandUI.bat` | Convenience batch wrapper – launches the PS1 script hidden (no console window). |
| `CreateBFFShortcut.ps1` | Generates a multi-size `BFF.ico` icon and creates a Windows shortcut (`.lnk`) for taskbar pinning. |
| `BFF.ico` | Generated application icon (dark background with indigo "BFF" text). |
| `BFF Frontend Launcher.lnk` | Windows shortcut created by `CreateBFFShortcut.ps1`. |

## Prerequisites

- **Windows 10/11** with PowerShell 5.1+
- **Node.js & npm** installed and available in `PATH`
- BFF and Frontend UI repositories cloned locally (paths configured inside the script)

## Quick Start

### Option 1 – Double-click the batch file

```
StartBFFandUI.bat
```

### Option 2 – Run from PowerShell

```powershell
powershell -ExecutionPolicy Bypass -File .\StartBFFandUI.ps1
```

### Option 3 – Use the shortcut

1. Run `CreateBFFShortcut.ps1` once to generate the icon and shortcut.
2. Double-click **BFF Frontend Launcher.lnk** (or pin it to the taskbar).

## Configuration

Edit the `$versions` array at the top of `StartBFFandUI.ps1` to add or modify GPP versions:

```powershell
$versions = @(
    @{
        Label   = "GPP 4.7.0"
        BFF     = "C:\path\to\FUSIONPAYMENTS-fgpp-bff"
        UI      = "C:\path\to\UI-fgpp-frontend"
        BFFPort = 3000
        UIPort  = 9001
        Color   = [System.Drawing.Color]::FromArgb(99, 102, 241)
    }
    # Add more versions here...
)
```

| Property | Description |
|----------|-------------|
| `Label` | Display name shown in the version selector and header. |
| `BFF` | Absolute path to the BFF project directory (must contain a `package.json` with a `start` script). |
| `UI` | Absolute path to the Frontend UI project directory. |
| `BFFPort` | TCP port the BFF service listens on. |
| `UIPort` | TCP port the Frontend UI dev server listens on. |
| `Color` | Accent color used in the UI for that version. |

## How It Works

1. On launch, a **version selector dialog** is shown.
2. After selection, the main **control panel** opens showing component status.
3. Services are started via `cmd.exe /k npm start` in separate console windows.
4. The launcher polls the configured TCP ports (up to 60 seconds) to confirm readiness.
5. Status indicators update to **RUNNING** (green), **STOPPED** (red), **STARTING** (amber), or **EXTERNAL** (cyan).
6. On form close, all managed process trees are terminated.

