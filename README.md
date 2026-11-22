# PhD Project Manager

轻量的 macOS 博士项目管理工具：项目 → 里程碑 → 子任务，在日历上拖拽排期，时间块结束时提醒你确认「完成 / 延长」，并统计按时完成率与实际用时。

## 运行

1. 用 Xcode 16 或更新版本打开 `PhDProjectManager.xcodeproj`
2. 选择 `PhDProjectManager` scheme，按 ⌘R 运行
3. 首次启动时允许通知权限

系统要求：macOS 14 Sonoma 及以上。数据保存在 `~/Library/Application Support/PhDProjectManager/data.store`。

## 测试

```bash
xcodebuild test -project PhDProjectManager.xcodeproj -scheme PhDProjectManager -destination 'platform=macOS'
```

作为测试宿主运行时，App 使用内存数据库且不登记通知，不会动到真实数据。
统计页和桌面面板截图（目测布局用）：设置 `TEST_RUNNER_SNAPSHOT_DIR=<目录>` 并加 `-only-testing:PhDProjectManagerTests/Snapshots`。

## 当前进度

- [x] 数据模型：项目 / 里程碑 / 子任务 / 时间块（SwiftData）
- [x] 主窗口：项目、里程碑、任务的增删改，任务详情面板
- [x] 周日历：从左侧把任务拖到时间轴生成时间块；拖动移动（可跨天），拖底边调整时长
- [x] 提醒流程：时间块结束 → 通知上直接「完成」或「延长 30 分钟 / 1 小时 / 明天同一时段 / 自定义」
- [x] 未响应的提醒保留为「待确认」，Dock 图标显示待确认数量
- [x] 每日汇报（默认 18:00，可在 设置 中修改；⇧⌘R 随时打开）
- [x] 统计页与每周 / 每月回顾：完成数、按时完成率、计划与实际用时（每日柱状图，悬停查看）、各项目用时、估时准确度、拖延 / 逾期 / 下期到期列表
- [x] 单元测试（Swift Testing）：排期、完成、延长、统计计算
- [x] 桌面面板（今日 / 本周 / 项目）：贴在壁纸层，所有桌面空间可见；可在 设置 中调整内容、位置、层级、宽度、透明度；⇧⌘D 开关
- [x] 登录时自动启动（设置 → 通用）
- [ ] 回顾笔记（每周写几句总结，需新增数据模型）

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
  Services/     NotificationService（提醒、通知按钮响应、Dock 角标）
                DesktopPanelController（桌面面板窗口：层级、位置、显示/隐藏）
  Support/      颜色、日期格式等工具
  Views/        主窗口、项目详情、任务编辑、日历、今日、每日汇报、统计、桌面面板、设置
```
