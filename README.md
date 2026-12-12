# PhD Project Manager

**English** · [简体中文](README.zh-CN.md)

PhD Project Manager is a desktop application for planning doctoral research and tracking time on macOS and Windows 11. Organize projects into milestones and tasks, schedule work on a calendar, and compare planned hours with recorded hours in weekly and monthly reviews.

## macOS screenshots

[![Weekly calendar with a task tray and events color-coded by project](previews/main-calendar-light.png)](previews/main-calendar-light.png)

| Project milestones and tasks | Weekly review |
| --- | --- |
| [![Dissertation milestones with completed, scheduled, and unscheduled tasks](previews/main-project-light.png)](previews/main-project-light.png) | [![On-time completion rate and daily comparison of planned and recorded hours](previews/main-stats-light.png)](previews/main-stats-light.png) |

## Features

- Schedule multiple sessions for a task or create a standalone event. An event can be linked to a task later, before recording work.
- Review events when they end. Record actual hours, add progress notes, mark a linked task complete, or skip the event.
- Use the timeline to review work sessions and task completions. Track hours and on-time completion rates in **Statistics**, and save a review note for each week or month.

| Feature | macOS | Windows 11 |
| --- | --- | --- |
| Calendar | Weekly grid with drag-and-drop scheduling and resizing | Daily and weekly agenda lists |
| Timeline | Expandable chart grouped by project, milestone, and task | Chronological list of work sessions and task completions |
| Background reminders | Menu bar with a pending event count | System tray with event notifications |

The macOS app also includes desktop widgets, a daily report, and a breakdown of time by project.

## Installation

### macOS

Requires macOS 26 or later and Xcode with the macOS 26 SDK or later. Open Xcode once to complete its initial setup.

1. Download or clone the repository. In Terminal, run the following command from the repository root.

   ```
   ./scripts/install.sh
   ```

2. The script builds the release configuration, installs `/Applications/PhDProjectManager.app`, and launches it. Select **PhD → Open Main Window** in the menu bar.
3. Allow notifications to receive reminders when events end.

To update, download the new source or pull the latest changes and run the installation script again.

### Windows 11

The installer includes the .NET runtime and installs the app for the current user without administrator privileges. If a Windows release is unavailable, follow the [instructions for running from source](#windows-build-and-tests).

1. Check **Settings → System → About → System type** in Windows.
2. In [GitHub Releases](https://github.com/QiuziChen/phd-project-manager/releases), open a `windows-vX.Y.Z` release. Download the installer for the processor architecture and `SHA256SUMS.txt` from **Assets**.

   | Processor | Installer |
   | --- | --- |
   | Intel or AMD x64 | `PhDProjectManager-X.Y.Z-win-x64-Setup.exe` |
   | ARM64 | `PhDProjectManager-X.Y.Z-win-arm64-Setup.exe` |

3. Use PowerShell’s `Get-FileHash` to compare the installer’s SHA-256 hash with the matching entry in `SHA256SUMS.txt`. Run the installer if the hashes match, then open **PhD Project Manager** from the Start menu.

To update, right-click the system tray icon, select **Quit**, and run the new installer. For unattended installation, pass `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-` to the installer.

If using a separate `-portable.zip` package, extract the entire archive and run `PhDProjectManager.exe` from the extracted folder.

## Interface language

Choose **English** or **简体中文**. Changes take effect immediately and persist across restarts.

| Platform | Setting | Default |
| --- | --- | --- |
| macOS | Menu bar → **PhD → Settings… → General → Language** | English |
| Windows 11 | **Settings → Display language** | System language |

## Getting started

1. Create a project, add a milestone, and create a task. Set the time estimate and due date independently of the calendar schedule.
2. Open **Calendar** and create an event. Select a task or enter a title for a standalone event.
3. When the event ends, open **Today** to confirm the actual start and end times or skip the event. Unconfirmed events stay in **Today** for later review.
4. Open **Timeline** to inspect recorded work. In **Statistics**, select a week or month to review totals and write a note.

Closing the main window keeps the app running. Use the menu bar on macOS or the system tray on Windows to reopen or quit the app.

### Time tracking and completion

- Completing a task while recording work sets its completion time to the actual end of that session. Completing it directly uses the current time.
- Completing a task cancels its future events. Reopening it restores those that have yet to start. Previously recorded work is retained.
- Daily totals count only the time that falls within each day. Sessions crossing midnight are split between days. Skipped events contribute zero actual hours.
- The on-time rate includes only completed tasks with a due date. A task counts as on time if it was completed on or before that date.
- On macOS, the overall estimate deviation is total recorded time divided by total estimated time, minus one. It includes only tasks completed during the selected period with recorded work.

## Local data

Each platform stores data locally for the current user. The two apps use separate databases and do not sync automatically.

| Platform | Database |
| --- | --- |
| macOS | `~/Library/Application Support/PhDProjectManager/data.store` |
| Windows 11 | `%LOCALAPPDATA%\PhDProjectManager\data.db` |

The installed and portable Windows versions share the same database. Uninstalling the Windows app preserves the database.

## Development

Run commands from the repository root.

### macOS build and tests

Open [the Xcode project](macOS/PhDProjectManager.xcodeproj), select the `PhDProjectManager` scheme, and press ⌘R. To run the test suite from Terminal, use the following command.

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project macOS/PhDProjectManager.xcodeproj -scheme PhDProjectManager -destination 'platform=macOS'
```

Tests use in-memory or temporary databases. Set `TEST_RUNNER_SNAPSHOT_DIR` to an existing output directory to include the optional screenshot tests.

### Windows build and tests

Install the .NET 10 SDK on Windows 11. The first command starts the WPF app. The second runs the core logic and SQLite tests.

```
dotnet run --project windows/App/PhDProjectManager.csproj
dotnet run --project windows/Core.Tests/PhDProjectManager.Core.Tests.csproj -c Release
```

### Windows releases

The [Windows build workflow](.github/workflows/windows.yml) builds self-contained x64 and ARM64 installers with Inno Setup. A manual run provides the installers as workflow artifacts. Pushing a tag of the form `windows-vX.Y.Z` publishes both installers and `SHA256SUMS.txt` to GitHub Releases after the checks pass.
