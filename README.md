# PhD Project Manager

轻量的 macOS 博士项目管理工具：项目 → 里程碑 → 子任务，在日历上拖拽排期，时间块结束时提醒你确认「完成 / 延长」，并统计按时完成率与实际用时。

## 运行

1. 用 Xcode 16 或更新版本打开 `PhDProjectManager.xcodeproj`
2. 选择 `PhDProjectManager` scheme，按 ⌘R 运行
3. 首次启动时允许通知权限，从菜单栏日历图标打开主窗口

日常使用：运行 `./scripts/install.sh`，会编译 Release 版并安装到「应用程序」，之后从菜单栏日历图标选择 Open Main Window；改完代码再运行一次就是更新。建议在 Settings → General 中开启 Launch at login。

系统要求：macOS 26 及以上。数据保存在 `~/Library/Application Support/PhDProjectManager/data.store`。

## 测试

```bash
xcodebuild test -project PhDProjectManager.xcodeproj -scheme PhDProjectManager -destination 'platform=macOS'
```

作为测试宿主运行时，App 使用内存数据库且不登记通知，不会动到真实数据。
统计页和桌面面板截图（目测布局用）：设置 `TEST_RUNNER_SNAPSHOT_DIR=<目录>` 并加 `-only-testing:PhDProjectManagerTests/Snapshots`。

## 当前进度

- [x] 数据模型：项目 / 里程碑 / 子任务 / 时间块 / 回顾笔记（SwiftData）
- [x] 主窗口：项目、里程碑、任务的增删改，任务详情面板
- [x] 周日历：全天 24 小时可滚动，每小时 56 pt（窗口较矮时缩小以保证 10:00–20:00 可见，起止时间在 Settings → General 修改），工具栏 ⌘− / ⌘= 缩放；周切换在窗口工具栏（⌘← / ⌘→ / ⌘T）。新建项目时填写名称和缩写，周历和当日安排使用「缩写 · 任务名」。从左侧把任务拖到时间轴生成时间块；拖动移动（可跨天），拖底边调整时长
- [x] 提醒流程：时间块结束 → 通知上直接「完成」或「延长 30 分钟 / 1 小时 / 明天同一时段 / 自定义」
- [x] 未响应的提醒保留为「待确认」，菜单栏图标显示待确认数量
- [x] 每日汇报（默认 18:00，可在 设置 中修改；⇧⌘R 随时打开）
- [x] 统计页与每周 / 每月回顾：完成数、按时完成率、计划与实际用时（每日柱状图，悬停查看）、各项目用时、估时准确度、拖延 / 逾期 / 下期到期列表
- [x] 单元测试（Swift Testing）：排期、完成、延长、统计计算、回顾笔记、旧数据库升级
- [x] 桌面小组件：Week（4×3 格）、Today（2×3 格）、Projects（4×3 格，按里程碑列出子任务，可直接勾选完成）。和系统小组件一样：按住任意位置拖动，拖动时显示落点，松手吸附到小组件网格、屏幕边距或其他小组件旁（间距 12 pt），不会重叠；点击打开主窗口（点时间块进入确认，点项目进入项目页）。Settings → Desktop Widgets 可调单位尺寸、外观（跟随系统 / 浅色 / 深色）、背景不透明度（0–100%）、层级，或重置布局。
- [x] 应用在菜单栏后台运行，不显示 Dock 图标。关闭主窗口后仍会提醒，可通过菜单栏打开主窗口、设置或完全退出。
- [x] 登录时自动启动（Settings → General）
- [x] 界面：默认深色（Settings → General → Appearance 可选 System / Light / Dark，小组件默认跟随）；字号可在 Settings → General → Text size 选 Standard / Large（默认）/ Extra Large（SwiftUI 的动态字体在 macOS 上不生效，App 自带一套字号）；项目色使用通过色盲校验的 6 色色板（橙、红保留给「待确认」「逾期」），旧颜色启动时自动映射；设置分为 General / Reminders / Desktop Widgets 三页
- [x] 回顾笔记：统计页底部每周 / 每月一条，自动保存；可插入模板和本期数据摘要；往期笔记可点击跳转；周五到周日的每日汇报里有「写本周回顾」入口

## 规则说明

- **计划完成时间**：手动设定，或取原计划时间块（非延长块）的最晚结束时间
- **完成**：响应某个时间块时视为按时，完成时间 = 该块结束时间；提前勾选时完成时间 = 勾选时刻
- **延长**：当前块标记为「已延长」，并新增一个时间块（可以跨日）
- **实际用时**：所有已确认时间块的时长之和；**实际完成时间**：最终确认完成的时刻
- **撤销完成**：恢复完成时确认的时间块和被取消的未来时间块
- **统计口径**：时间块按开始时间归入某天；计划用时 = 非延长、未取消的时间块；按时完成率只计有计划完成时间的任务；估时偏差 = Σ实际 / Σ预计 − 1

## 代码结构

```
PhDProjectManager/
  App/          入口、全局状态、数据库
  Models/       SwiftData 模型、Scheduler（完成/延长/排期等业务逻辑）
  Services/     NotificationService（提醒、通知按钮响应、菜单栏待确认数量）
                DesktopPanelController（桌面面板窗口：层级、位置、显示/隐藏）
  Support/      颜色、日期格式等工具
  Views/        主窗口、项目详情、任务编辑、日历、今日、每日汇报、统计、桌面面板、设置
```
