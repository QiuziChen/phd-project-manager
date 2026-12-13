# PhD Project Manager

**English** · [简体中文](README.zh-CN.md)

PhD Project Manager is a desktop application for planning doctoral research and tracking time on macOS and Windows 11. Organize projects into milestones and tasks, schedule work on a calendar, and compare planned hours with recorded hours in weekly and monthly reviews.

## macOS screenshots

[![Weekly calendar with a task tray and events color-coded by project](previews/main-calendar-light.png)](previews/main-calendar-light.png)

| Project milestones and tasks | Weekly review |
| --- | --- |
| [![Dissertation milestones with completed, scheduled, and unscheduled tasks](previews/main-project-light.png)](previews/main-project-light.png) | [![On-time completion rate and daily comparison of planned and recorded hours](previews/main-stats-light.png)](previews/main-stats-light.png) |

## Windows 11 screenshots

[![Weekly calendar with a task pane and color-coded events](previews/windows-calendar-zh-CN-light.png)](previews/windows-calendar-zh-CN-light.png)

[Project milestones and tasks](previews/windows-project-zh-CN-light.png) · [Weekly review](previews/windows-stats-zh-CN-light.png)

## Features

- Schedule multiple sessions for a task or create a standalone event. An event can be linked to a task later, before recording work.
- Review events when they end. Record actual hours, add progress notes, mark a linked task complete, or skip the event.
- Use the timeline to review work sessions and task completions. Track hours and on-time completion rates in **Statistics**, and save a review note for each week or month.

| Feature | macOS | Windows 11 |
| --- | --- | --- |
| Calendar | Week and month views, with drag-and-drop scheduling and event resizing in week view | Day, week and month views, agenda lists and click-to-schedule tasks |
| Timeline | Expandable chart grouped by project, milestone, and task | Chronological list of work sessions and task completions |
| Background reminders | Menu bar with a pending event count | System tray with event notifications |

The macOS app also includes desktop widgets, a daily report, and a breakdown of time by project.

## Installation

Open [GitHub Releases](https://github.com/QiuziChen/phd-project-manager/releases), select a version (`vX.Y.Z`), and download the matching file from **Assets**. Prebuilt packages include the required runtime. No development tools are needed.

| System | Processor | Download |
| --- | --- | --- |
| macOS 26 or later | Apple silicon or Intel | `PhDProjectManager-X.Y.Z-macOS-universal.dmg` |
| Windows 11 | Intel or AMD x64 | `PhDProjectManager-X.Y.Z-win-x64.zip` or `PhDProjectManager-X.Y.Z-win-x64-Setup.exe` |
| Windows 11 | ARM64 | `PhDProjectManager-X.Y.Z-win-arm64.zip` or `PhDProjectManager-X.Y.Z-win-arm64-Setup.exe` |

On Windows, check **Settings → System → About → System type**. To verify a download, compare its SHA-256 hash with the matching entry in `SHA256SUMS.txt`. Use `shasum -a 256` on macOS or `Get-FileHash` in PowerShell followed by the file path.

If no release is available, open a successful **Desktop installers** run in [GitHub Actions](https://github.com/QiuziChen/phd-project-manager/actions). Download and extract the `desktop-X.Y.Z` artifact. This requires repository read access. These test builds lack Apple notarization and Windows publisher signatures. The operating system may block them or display a warning.

### macOS

1. Open the `.dmg` file and drag **PhDProjectManager.app** into **Applications**.
2. Eject the disk image. Open the app from **Applications**.
3. Select **PhD → Open Main Window** in the menu bar. Allow notifications for event reminders.

To update, select **PhD → Quit PhD Project Manager**, then replace the app in **Applications** with the new copy. To uninstall, quit the app and move it to the Trash.

### Windows 11

1. If you downloaded the ZIP, extract it first. It contains the same installer and a Chinese `README.txt`. Double-click the file ending in `-Setup.exe` and follow the prompts. The installer includes .NET and installs for the current user without administrator privileges.
2. Open **PhD Project Manager** from the Start menu.

To update, right-click the system tray icon, select **Quit**, and run the new installer. To uninstall, quit the app and use **Settings → Apps → Installed apps**. For unattended installation, pass `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-` to the installer.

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

**Project order.** Drag a project up or down in the sidebar. On macOS, you can also right-click a project and choose **Move Project Up** or **Move Project Down**. On Windows, focus the project and press **Alt+↑** or **Alt+↓**. The calendar task pane and event editor follow the sidebar order. Project colors stay the same.

**Month view.** In **Calendar**, select **Month**. Click a date number or the count of additional events to see the day's schedule. Double-click an empty area in a date cell or click its **+** button to create an event. The task pane starts collapsed in month view. Use the toolbar to open it.

Windows opens to the weekly calendar. Select a day header to focus on that day, or select the month heading to jump to a date. Click a task to schedule it or an event to see its details and actions.

Choose the first day of the week and the initial visible hours in **Settings → General → Calendar** on macOS or **Settings** on Windows. Calendars and date pickers use the selected week start, which defaults to Monday. Weekly reviews always start on Monday. Use the calendar toolbar on macOS to jump to a date or zoom the week view. On Windows, adjust zoom in Settings. When a month is too short for the selected date, the calendar uses its last day and restores the preferred day when possible.

Closing the main window keeps the app running. Use the menu bar on macOS or the system tray on Windows to reopen or quit the app.

### Time tracking and completion

- You can record or skip an event once it starts. Actual work must end at or before the current time. If an open task has both a past event awaiting review and an upcoming event, the project page shows **Awaiting review**.
- Completing a task while recording work sets its completion time to the actual end of that session. Completing it directly uses the current time.
- Completing a task cancels its future events. Reopening it restores those that have yet to start. Previously recorded work is retained.
- Daily totals count only the time that falls within each day. Sessions crossing midnight are split between days. Skipped events contribute zero actual hours.
- The on-time rate includes only completed tasks with a due date. A task counts as on time if it was completed on or before that date.
- On macOS, the overall estimate deviation is total recorded time divided by total estimated time, minus one. It includes only tasks completed during the selected period with recorded work.

## Local data

Each platform stores data locally for the current user. The two apps use separate databases and do not sync automatically.

| Platform | Default database path |
| --- | --- |
| macOS | `~/Library/Application Support/PhDProjectManager/data.store` |
| Windows 11 | `%LOCALAPPDATA%\PhDProjectManager\data.db` |

In **Settings → Storage** on macOS or **Settings → Data location** on Windows, you can open the current folder, choose a new one or return to the default location.

- If the folder has no database for your platform, confirm to copy the current data there. The original database stays in place. Future changes go only to the new copy.
- If the folder already contains a database for your platform, you can confirm to open it. The app keeps the two databases separate and preserves both. This also applies when returning to the default location.
- If the database is unavailable at startup, reconnect the drive and retry or locate an existing database folder.

Uninstalling the Windows app preserves the database. A separately distributed portable build uses the same database. To run a portable build, extract the entire `-portable.zip` archive and open `PhDProjectManager.exe`.

## Development

Run commands from the repository root.

### macOS build and tests

Install Xcode with the macOS 26 SDK or later and complete its initial setup. Open [the Xcode project](macOS/PhDProjectManager.xcodeproj), select the `PhDProjectManager` scheme, and press ⌘R.

The command `./scripts/install.sh` builds the app, replaces the installed copy in `/Applications`, and launches it. To run the tests without installing the app, use the following command.

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project macOS/PhDProjectManager.xcodeproj -scheme PhDProjectManager -destination 'platform=macOS'
```

Tests use in-memory or temporary databases. Set `TEST_RUNNER_SNAPSHOT_DIR` to an existing output directory to include the optional screenshot tests.

### Windows build and tests

Install the .NET 10 SDK on Windows 11. The first command starts the app. The other two use isolated databases to test core logic, SQLite storage, project order, calendar navigation and agenda selection in WPF.

```
dotnet run --project windows/App/PhDProjectManager.csproj
dotnet run --project windows/Core.Tests/PhDProjectManager.Core.Tests.csproj -c Release
dotnet run --project windows/App.Tests/PhDProjectManager.App.Tests.csproj -c Release
```

### Packaging and releases

The [Desktop installers workflow](.github/workflows/release.yml) builds and tests the macOS disk image and both Windows installers. It verifies that each ZIP contains the matching installer. Branch builds and manual runs produce a `desktop-X.Y.Z` artifact. Pushing a `vX.Y.Z` tag publishes the five downloads and `SHA256SUMS.txt` to one GitHub Release after the checks pass.

For local builds, run the appropriate commands on each platform. The output directory is `artifacts/release/`.

**macOS** requires Xcode as described above.

```
./macOS/scripts/package.sh 0.1.1
```

**Windows** requires PowerShell 7.2 or later, the .NET 10 SDK, and Inno Setup 6.3 or later.

```
./windows/installer/package.ps1 -Version 0.1.1 -RuntimeId win-x64
./windows/installer/package.ps1 -Version 0.1.1 -RuntimeId win-arm64
```

#### Optional release signing

Configure the following GitHub Actions secrets for tagged releases. Local packaging scripts accept the same names as environment variables. Configure all values for each platform to be signed.

| Platform | Credentials |
| --- | --- |
| macOS | Developer ID Application certificate and private key in a Base64-encoded P12 (`MACOS_CERTIFICATE_BASE64`, `MACOS_CERTIFICATE_PASSWORD`) and an App Store Connect team API key for notarization (`APPLE_API_KEY_BASE64` for the encoded P8 file, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID`) |
| Windows | Code-signing certificate and private key in a Base64-encoded PFX (`WINDOWS_CERTIFICATE_BASE64`, `WINDOWS_CERTIFICATE_PASSWORD`). Signing requires Windows SDK SignTool. |

With no credentials for a platform, macOS builds use an ad hoc signature without notarization and Windows packages are unsigned. Incomplete credentials stop the build.
