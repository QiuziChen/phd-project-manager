# PhD Project Manager

[English](README.md) · **简体中文**

PhD Project Manager 是一款面向博士研究的桌面项目管理与工时记录应用，支持 macOS 和 Windows 11。可按项目、里程碑和任务组织研究工作，在日历中安排工作时段，并在每周或每月回顾时比较计划工时与实际工时。

## macOS 界面预览

[![周日历左侧为任务栏，日历事件按项目用不同颜色标示](previews/main-calendar-zh-CN-light.png)](previews/main-calendar-zh-CN-light.png)

| 项目里程碑与任务 | 每周回顾 |
| --- | --- |
| [![博士论文各里程碑下已完成、已排期和未排期的任务](previews/main-project-zh-CN-light.png)](previews/main-project-zh-CN-light.png) | [![本周任务按时完成率及每日计划工时与实际工时对比](previews/main-stats-zh-CN-light.png)](previews/main-stats-zh-CN-light.png) |

## Windows 11 界面预览

[![Windows 周日历、任务栏与按项目着色的时间块](previews/windows-calendar-zh-CN-light.png)](previews/windows-calendar-zh-CN-light.png)

[项目与里程碑](previews/windows-project-zh-CN-light.png) · [每周回顾](previews/windows-stats-zh-CN-light.png)

## 主要功能

- 为同一任务安排多个工作时段，也可先创建独立事件，在记录工时前再关联任务。
- 事件结束后确认实际工时、填写进展备注、完成关联任务，或将事件标记为“本次未做”。
- 在“时间轴”查看工作记录和任务完成时间，在“统计”查看工时与按时完成率，并按周或月保存回顾笔记。

| 功能 | macOS | Windows 11 |
| --- | --- | --- |
| 日历 | 周视图和月视图，支持拖动排期，在周视图中可调整事件时长 | 日、周、月视图与日程列表，支持点击任务排期 |
| 时间轴 | 按项目、里程碑和任务分组，可逐级展开 | 按时间排列的工作记录和任务完成记录 |
| 后台提醒 | 菜单栏显示待确认事件数量 | 系统托盘提供事件通知 |

macOS 版还提供桌面小组件、每日汇报和分项目工时统计。

## 安装

在 [GitHub Releases](https://github.com/QiuziChen/phd-project-manager/releases) 中选择发布版本（`vX.Y.Z`），从 **Assets** 下载适用的安装包。安装包包含所需的运行时，无需安装开发工具。

| 操作系统 | 处理器 | 安装包 |
| --- | --- | --- |
| macOS 26 或更高版本 | Apple 芯片或 Intel | `PhDProjectManager-X.Y.Z-macOS-universal.dmg` |
| Windows 11 | Intel 或 AMD x64 | `PhDProjectManager-X.Y.Z-win-x64.zip` 或 `PhDProjectManager-X.Y.Z-win-x64-Setup.exe` |
| Windows 11 | ARM64 | `PhDProjectManager-X.Y.Z-win-arm64.zip` 或 `PhDProjectManager-X.Y.Z-win-arm64-Setup.exe` |

在 Windows 中，可通过“设置 → 系统 → 系统信息 → 系统类型”查看处理器架构。如需校验下载文件，请在 macOS 终端中使用 `shasum -a 256`，或在 Windows PowerShell 中使用 `Get-FileHash`，命令后接文件路径。将结果与 `SHA256SUMS.txt` 中对应文件的校验值比对。

如暂无发布版，可在 [GitHub Actions](https://github.com/QiuziChen/phd-project-manager/actions) 中打开一次成功的 **Desktop installers** 构建，下载并解压 `desktop-X.Y.Z`。下载构建产物需要仓库读取权限。测试版未经 Apple 公证，也没有 Windows 发布者签名，系统可能阻止运行或显示警告。

### macOS

1. 打开 `.dmg` 文件，将 **PhDProjectManager.app** 拖入“应用程序”文件夹。
2. 推出磁盘映像，从“应用程序”启动应用。
3. 点击菜单栏的 **PhD** 图标，选择 **Open Main Window（打开主窗口）**。允许系统通知后，即可收到事件提醒。

升级时，在菜单栏中选择 **PhD → Quit PhD Project Manager（退出博士项目管理器）**，然后用新版应用替换“应用程序”中的旧版。卸载时，退出应用并将其移至废纸篓。

### Windows 11

1. 如果下载了 ZIP，请先解压，里面有对应的安装程序和中文说明 `README.txt`。双击以 `-Setup.exe` 结尾的文件，按提示完成安装。安装包内含 .NET 运行时，仅为当前用户安装，无需管理员权限。
2. 从开始菜单打开 **PhD Project Manager**。

升级时，右键点击系统托盘图标，选择“退出”，然后运行新版安装包。卸载时，退出应用并前往“设置 → 应用 → 已安装的应用”。如需静默安装，可向安装程序传入参数 `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-`。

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

**项目排序**　在侧边栏中上下拖动项目即可调整顺序。macOS 也支持右键上移或下移项目。Windows 可在项目获得焦点后按 **Alt+↑** 或 **Alt+↓**。日历任务栏和事件编辑器都按侧边栏的项目顺序显示。项目颜色保持不变。

**月视图**　在“日历”中选择“月”。点击日期数字或“另有 N 项”可查看当天的全部事件。双击日期格中的空白处，或点击格内的 **+**，即可新建事件。月视图默认收起任务栏，可通过工具栏展开。

Windows 版启动时打开周日历。点击日期列标题可查看当天安排，点击月份标题可跳转到指定日期。点击任务可为其排期，点击事件可查看详情和可用操作。

在 macOS 的 **设置 → 通用 → 日历** 或 Windows 的 **设置** 中，可调整每周起始日和日历默认显示时段。周视图、月视图和日期选择器使用所选起始日，默认为周一。每周回顾始终从周一开始。macOS 可通过日历工具栏跳转到指定日期和缩放周视图，Windows 可在设置中调整缩放。翻月时，若目标月没有所选日期，会暂时定位到月末。继续翻月时会尽可能恢复原日期。

关闭主窗口后，应用继续在后台运行。可通过 macOS 菜单栏或 Windows 系统托盘重新打开主窗口或退出应用。

### 工时与任务完成规则

- 事件开始后才可记录工时或标记“本次未做”。实际结束时间不能晚于当前时间。未完成的任务若同时有待确认事件和未来排期，项目页优先显示“待确认”。
- 记录工时并同时完成任务时，以本次工作的实际结束时间为完成时间。直接标记任务完成时，以操作时间为完成时间。
- 完成任务后，系统取消该任务尚未开始的事件。重新打开任务时，系统恢复其中仍未开始的事件。已记录的工时会保留。
- 每日工时仅计入落在当天的工作时长。跨午夜的工作按日拆分。“本次未做”的实际工时为零。
- 按时完成率仅统计设有截止日期的已完成任务。在截止日期当天或之前完成的任务计为按时完成。
- macOS 版的总体估时偏差为实际总工时除以预估总工时再减一。该指标仅统计所选期间内完成且有工时记录的任务。

## 本地数据

两个客户端分别将数据保存在当前用户的本地数据库中，跨平台数据不会自动同步。

| 平台 | 默认数据库路径 |
| --- | --- |
| macOS | `~/Library/Application Support/PhDProjectManager/data.store` |
| Windows 11 | `%LOCALAPPDATA%\PhDProjectManager\data.db` |

在 macOS 的 **设置 → 存储** 或 Windows 的 **设置 → 数据存储位置** 中，可以打开当前文件夹、更改位置或恢复默认位置。

- 选择没有本平台数据库的文件夹，确认后应用将复制当前数据并切换到新位置。原数据库保留，之后的更改只写入新位置。
- 如果目标文件夹已有本平台数据库，确认后将直接打开该数据库。两个数据库不会合并或互相覆盖。恢复默认位置时也遵循此规则。
- 启动时如果找不到数据库，可重新连接磁盘后重试，或选择包含已有数据库的文件夹。

卸载 Windows 应用后，数据库会保留。单独分发的 Windows 便携版与安装版共用同一用户数据库。使用便携版时，请完整解压 `-portable.zip` 文件，运行其中的 `PhDProjectManager.exe`。

## 开发说明

以下命令均在仓库根目录运行。

### macOS 构建与测试

安装包含 macOS 26 或更高版本 SDK 的 Xcode，并完成首次初始化。打开 [Xcode 工程](macOS/PhDProjectManager.xcodeproj)，选择 `PhDProjectManager` 方案，按 ⌘R 运行。

运行 `./scripts/install.sh` 可构建应用、替换 `/Applications` 中的已安装版本并启动。如只需运行测试，请使用以下命令。

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project macOS/PhDProjectManager.xcodeproj -scheme PhDProjectManager -destination 'platform=macOS'
```

测试使用内存数据库或临时数据库。将 `TEST_RUNNER_SNAPSHOT_DIR` 设为已有的输出目录，即可同时运行可选的界面截图测试。

### Windows 构建与测试

在 Windows 11 上安装 .NET 10 SDK。第一条命令启动应用，后两条命令使用独立数据库测试核心逻辑、SQLite 存储，以及 WPF 中的项目排序、日历导航和日程列表选择。

```
dotnet run --project windows/App/PhDProjectManager.csproj
dotnet run --project windows/Core.Tests/PhDProjectManager.Core.Tests.csproj -c Release
dotnet run --project windows/App.Tests/PhDProjectManager.App.Tests.csproj -c Release
```

### 打包与发布

[Desktop installers 工作流](.github/workflows/release.yml) 构建并测试 macOS 磁盘映像和两个 Windows 安装程序，再逐一核对 ZIP 中的安装程序。分支构建和手动运行会生成 `desktop-X.Y.Z` 构建产物。推送格式为 `vX.Y.Z` 的标签后，工作流会在检查通过后将这五个文件和 `SHA256SUMS.txt` 发布到同一个 GitHub Release。

在本地打包时，请在对应平台上运行以下命令。默认输出目录为 `artifacts/release/`。

**macOS** 需要上文所述的 Xcode 环境。

```
./macOS/scripts/package.sh 0.1.1
```

**Windows** 需要 PowerShell 7.2 或更高版本、.NET 10 SDK 和 Inno Setup 6.3 或更高版本。

```
./windows/installer/package.ps1 -Version 0.1.1 -RuntimeId win-x64
./windows/installer/package.ps1 -Version 0.1.1 -RuntimeId win-arm64
```

#### 发布签名（可选）

使用标签发布时，可在 GitHub Actions 中配置下列密钥。本地打包脚本接受同名环境变量。需要签名的平台必须配置该平台的全部凭据。

| 平台 | 凭据 |
| --- | --- |
| macOS | 包含 Developer ID Application 证书及私钥的 Base64 编码 P12 文件（`MACOS_CERTIFICATE_BASE64`、`MACOS_CERTIFICATE_PASSWORD`），以及用于公证的 App Store Connect 团队 API 密钥（`APPLE_API_KEY_BASE64` 为 Base64 编码的 P8 文件、`APPLE_API_KEY_ID`、`APPLE_API_ISSUER_ID`） |
| Windows | 包含代码签名证书及私钥的 Base64 编码 PFX 文件（`WINDOWS_CERTIFICATE_BASE64`、`WINDOWS_CERTIFICATE_PASSWORD`）。签名需要 Windows SDK 中的 SignTool。 |

未配置对应平台的凭据时，macOS 应用使用临时签名且不经过 Apple 公证，Windows 安装包不签名。凭据配置不完整时，构建会停止。
