# PhD Project Manager

[English](README.md) · **简体中文**

PhD Project Manager 是一款面向博士研究的桌面项目管理与工时记录应用，支持 macOS 和 Windows 11。可按项目、里程碑和任务组织研究工作，在日历中安排工作时段，并在每周或每月回顾时比较计划工时与实际工时。

## macOS 界面预览

[![周日历左侧为任务栏，日历事件按项目用不同颜色标示](previews/main-calendar-zh-CN-light.png)](previews/main-calendar-zh-CN-light.png)

| 项目里程碑与任务 | 每周回顾 |
| --- | --- |
| [![博士论文各里程碑下已完成、已排期和未排期的任务](previews/main-project-zh-CN-light.png)](previews/main-project-zh-CN-light.png) | [![本周任务按时完成率及每日计划工时与实际工时对比](previews/main-stats-zh-CN-light.png)](previews/main-stats-zh-CN-light.png) |

## 主要功能

- 为同一任务安排多个工作时段，也可先创建独立事件，在记录工时前再关联任务。
- 事件结束后确认实际工时、填写进展备注、完成关联任务，或将事件标记为“本次未做”。
- 在“时间轴”查看工作记录和任务完成时间，在“统计”查看工时与按时完成率，并按周或月保存回顾笔记。

| 功能 | macOS | Windows 11 |
| --- | --- | --- |
| 日历 | 周视图，支持拖动排期和调整事件时长 | 按日或周查看日程列表 |
| 时间轴 | 按项目、里程碑和任务分组，可逐级展开 | 按时间排列的工作记录和任务完成记录 |
| 后台提醒 | 菜单栏显示待确认事件数量 | 系统托盘提供事件通知 |

macOS 版还提供桌面小组件、每日汇报和分项目工时统计。

## 安装

### macOS

需要 macOS 26 或更高版本，以及包含 macOS 26 或更高版本 SDK 的 Xcode。首次使用 Xcode 时，先打开 Xcode 并完成初始化。

1. 下载或克隆仓库，在终端进入仓库根目录，运行以下命令。

   ```
   ./scripts/install.sh
   ```

2. 脚本会构建发布版，将应用安装到 `/Applications/PhDProjectManager.app` 并启动。点击菜单栏的 **PhD** 图标，选择 **Open Main Window（打开主窗口）**。
3. 允许系统通知，即可在事件结束时收到提醒。

升级时，下载新版源码或拉取最新更改，然后再次运行安装脚本。

### Windows 11

安装包内含 .NET 运行时，仅为当前用户安装应用，无需管理员权限。如果尚无可用的 Windows 发布版，可按[源码运行说明](#windows-构建与测试)启动应用。

1. 在 Windows 的“设置 → 系统 → 系统信息 → 系统类型”中查看处理器架构。
2. 在 [GitHub Releases](https://github.com/QiuziChen/phd-project-manager/releases) 中选择标签格式为 `windows-vX.Y.Z` 的版本。在 **Assets** 下下载与处理器架构匹配的安装包和 `SHA256SUMS.txt`。

   | 处理器 | 安装包 |
   | --- | --- |
   | Intel 或 AMD x64 | `PhDProjectManager-X.Y.Z-win-x64-Setup.exe` |
   | ARM64 | `PhDProjectManager-X.Y.Z-win-arm64-Setup.exe` |

3. 在 PowerShell 中使用 `Get-FileHash` 计算安装包的 SHA-256 校验值，与 `SHA256SUMS.txt` 中对应文件的记录核对。校验值一致后，运行安装包，再从开始菜单打开 **PhD Project Manager**。

升级时，右键点击系统托盘图标，选择“退出”，然后运行新版安装包。如需静默安装，可向安装程序传入参数 `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-`。

使用单独分发的 `-portable.zip` 便携包时，完整解压后运行其中的 `PhDProjectManager.exe`。

## 界面语言

可选择 **English** 或 **简体中文**。切换后立即生效，重启应用后保留所选语言。

| 平台 | 设置入口 | 默认语言 |
| --- | --- | --- |
| macOS | 菜单栏 **PhD → Settings… → General → Language**（设置 → 通用 → 语言） | 英语 |
| Windows 11 | **Settings → Display language**（设置 → 界面语言） | 跟随系统 |

## 快速上手

1. 新建项目，添加里程碑和任务。任务的预估工时、截止日期与日历排期分别设置。
2. 在“日历”中新建事件。选择关联任务，或填写标题创建独立事件。
3. 事件结束后，在“今天”中确认实际起止时间或标记为“本次未做”。待确认事件会保留在“今天”，可稍后处理。
4. 在“时间轴”中查看工作记录。在“统计”中选择周或月，查看汇总数据并撰写回顾笔记。

关闭主窗口后，应用继续在后台运行。可通过 macOS 菜单栏或 Windows 系统托盘重新打开主窗口或退出应用。

### 工时与任务完成规则

- 记录工时并同时完成任务时，以本次工作的实际结束时间为完成时间。直接标记任务完成时，以操作时间为完成时间。
- 完成任务后，系统取消该任务尚未开始的事件。重新打开任务时，系统恢复其中仍未开始的事件。已记录的工时会保留。
- 每日工时仅计入落在当天的工作时长。跨午夜的工作按日拆分。“本次未做”的实际工时为零。
- 按时完成率仅统计设有截止日期的已完成任务。在截止日期当天或之前完成的任务计为按时完成。
- macOS 版的总体估时偏差为实际总工时除以预估总工时再减一。该指标仅统计所选期间内完成且有工时记录的任务。

## 本地数据

两个客户端分别将数据保存在当前用户的本地数据库中，跨平台数据不会自动同步。

| 平台 | 数据库路径 |
| --- | --- |
| macOS | `~/Library/Application Support/PhDProjectManager/data.store` |
| Windows 11 | `%LOCALAPPDATA%\PhDProjectManager\data.db` |

Windows 安装版与便携版共用同一用户数据库。卸载 Windows 应用后，数据库会保留。

## 开发说明

以下命令均在仓库根目录运行。

### macOS 构建与测试

打开 [Xcode 工程](macOS/PhDProjectManager.xcodeproj)，选择 `PhDProjectManager` 方案，按 ⌘R 运行。在终端中使用以下命令运行测试。

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project macOS/PhDProjectManager.xcodeproj -scheme PhDProjectManager -destination 'platform=macOS'
```

测试使用内存数据库或临时数据库。将 `TEST_RUNNER_SNAPSHOT_DIR` 设为已有的输出目录，即可同时运行可选的界面截图测试。

### Windows 构建与测试

在 Windows 11 上安装 .NET 10 SDK。第一条命令启动 WPF 应用，第二条命令运行核心逻辑和 SQLite 测试。

```
dotnet run --project windows/App/PhDProjectManager.csproj
dotnet run --project windows/Core.Tests/PhDProjectManager.Core.Tests.csproj -c Release
```

### Windows 版本发布

[Windows 构建工作流](.github/workflows/windows.yml) 使用 Inno Setup 生成内含运行时的 x64 和 ARM64 安装包。手动运行工作流后，可从该次运行的 Artifacts 下载安装包。推送格式为 `windows-vX.Y.Z` 的标签后，工作流会在检查通过后将两个安装包和 `SHA256SUMS.txt` 发布到 GitHub Releases。
