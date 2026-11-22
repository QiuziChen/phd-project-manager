import SwiftUI
import SwiftData

/// 桌面面板内容：今日安排、本周用时、项目进度
struct DesktopPanelView: View {
    /// 内容尺寸变化时回调，用于让窗口贴合内容
    var onSizeChange: (CGSize) -> Void = { _ in }
    /// 拖动面板（由窗口控制器移动窗口）
    var onDragChanged: () -> Void = {}
    var onDragEnded: () -> Void = {}

    @Environment(AppState.self) private var appState

    @Query(sort: \Project.sortIndex) private var projects: [Project]
    @Query private var tasks: [TaskItem]
    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw != "cancelled" }, sort: \TimeBlock.start)
    private var blocks: [TimeBlock]

    @AppStorage(Keys.panelShowToday) private var showToday = true
    @AppStorage(Keys.panelShowWeek) private var showWeek = true
    @AppStorage(Keys.panelShowProjects) private var showProjects = true
    @AppStorage(Keys.panelLayer) private var layerRaw = PanelLayer.aboveIcons.rawValue
    @AppStorage(Keys.panelWidth) private var width = 340.0

    private let cal = Calendar.app
    private var now: Date { appState.now }
    private var interactive: Bool { (PanelLayer(rawValue: layerRaw) ?? .aboveIcons).isInteractive }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if showToday { todaySection }
            if showWeek { weekSection }
            if showProjects { projectsSection }
        }
        .padding(18)
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        // 按住面板任意位置拖动（与点击时间块不冲突：移动超过 3pt 才算拖动）
        .simultaneousGesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in onDragChanged() }
                .onEnded { _ in onDragEnded() }
        )
        .contextMenu { panelMenu }
        .background(GeometryReader { geo in
            Color.clear.preference(key: PanelSizeKey.self, value: geo.size)
        })
        .onPreferenceChange(PanelSizeKey.self) { onSizeChange($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - 右键菜单

    @ViewBuilder
    private var panelMenu: some View {
        Button("打开主窗口") { appState.bringToFront() }
        Menu("贴靠到") {
            ForEach(PanelCorner.allCases) { corner in
                Button(corner.title) { DesktopPanelController.shared.snap(to: corner) }
            }
        }
        Divider()
        Button("桌面面板设置…") { DesktopPanelController.shared.openSettings() }
        Button("隐藏桌面面板") { DesktopPanelController.shared.hide() }
    }

    // MARK: - 头部

    private var awaitingCount: Int {
        blocks.filter { $0.isAwaiting(at: now) }.count
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.monthDay(now) + " " + Fmt.weekday(now))
                    .font(.title2.weight(.semibold))
                Text("PhD 项目管理")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if awaitingCount > 0 {
                Label("\(awaitingCount) 待确认", systemImage: "exclamationmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
            if interactive {
                Button { appState.bringToFront() } label: {
                    Image(systemName: "arrow.up.forward.app")
                }
                .buttonStyle(.borderless)
                .help("打开主窗口")
            }
        }
    }

    // MARK: - 今日

    private var todayBlocks: [TimeBlock] {
        blocks.filter { cal.isDate($0.start, inSameDayAs: now) }
    }

    private var todaySection: some View {
        PanelSection(title: "今日") {
            let list = todayBlocks
            if list.isEmpty {
                Text("今天还没有安排").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(list.prefix(8)) { block in
                    PanelBlockRow(block: block, now: now)
                        .contentShape(Rectangle())
                        .onTapGesture { confirm(block) }
                        .allowsHitTesting(interactive)
                }
                if list.count > 8 {
                    Text("还有 \(list.count - 8) 个时间块").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func confirm(_ block: TimeBlock) {
        guard interactive, block.isEditable else {
            appState.bringToFront()
            return
        }
        appState.selection = .today
        appState.confirmingBlock = block
        appState.bringToFront()
    }

    // MARK: - 本周

    private var weekStats: PeriodStats {
        let week = StatsPeriod.week.interval(containing: now)
        let next = StatsPeriod.week.interval(containing: StatsPeriod.week.shift(now, by: 1))
        return PeriodStats(tasks: tasks, blocks: blocks, interval: week, next: next, now: now)
    }

    private var weekSection: some View {
        let stats = weekStats
        let maxHours = max(1, stats.days.map { max($0.planned, $0.actual) }.max() ?? 0)
        return PanelSection(title: "本周") {
            HStack(spacing: 12) {
                Text("完成 \(stats.completed.count) 项")
                if let rate = stats.onTimeRate {
                    Text("按时 \(Int((rate * 100).rounded()))%")
                }
                Spacer()
                LegendDot(color: ChartPalette.planned, title: "计划")
                LegendDot(color: ChartPalette.actual, title: "实际")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            VStack(spacing: 5) {
                ForEach(stats.days) { day in
                    WeekDayRow(day: day, maxValue: maxHours, isToday: cal.isDate(day.day, inSameDayAs: now))
                }
            }
        }
    }

    // MARK: - 项目

    private var activeProjects: [Project] {
        projects.filter { !$0.isArchived && !($0.progress >= 1 && !$0.allTasks.isEmpty) }
    }

    private var projectsSection: some View {
        PanelSection(title: "项目") {
            let list = activeProjects
            if list.isEmpty {
                Text("还没有进行中的项目").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(list.prefix(6)) { project in
                    PanelProjectRow(project: project, now: now)
                }
            }
        }
    }
}

// MARK: - 组件

private struct PanelSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

private struct PanelSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content
        }
    }
}

private struct LegendDot: View {
    let color: Color
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title)
        }
    }
}

private struct PanelBlockRow: View {
    let block: TimeBlock
    let now: Date

    var body: some View {
        let running = block.isRunning(at: now)
        HStack(spacing: 8) {
            Text(Fmt.time(block.start))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .leading)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(hex: block.colorHex))
                .frame(width: 3, height: 18)
            Text(block.task?.displayTitle ?? "（已删除任务）")
                .font(.callout.weight(running ? .semibold : .regular))
                .strikethrough(block.status == .completed)
                .foregroundStyle(block.status == .planned ? .primary : .secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            statusIcon(running: running)
        }
    }

    @ViewBuilder
    private func statusIcon(running: Bool) -> some View {
        if block.isAwaiting(at: now) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).help("待确认")
        } else if block.status == .completed {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("已完成")
        } else if block.status == .extended {
            Image(systemName: "arrow.uturn.right.circle").foregroundStyle(.purple).help("已延长")
        } else if running {
            Text("进行中").font(.caption2.weight(.medium)).foregroundStyle(.blue)
        }
    }
}

private struct WeekDayRow: View {
    let day: DayHours
    let maxValue: TimeInterval
    let isToday: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(Fmt.weekday(day.day))
                .font(.caption.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? .primary : .secondary)
                .frame(width: 28, alignment: .leading)
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: 2) {
                    bar(day.planned, ChartPalette.planned, geo.size.width)
                    bar(day.actual, ChartPalette.actual, geo.size.width)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 12)
            // 与图例、条形顺序一致：计划 / 实际
            Text(day.planned + day.actual > 0 ? "\(hours(day.planned)) / \(hours(day.actual))" : "")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
        }
    }

    private func bar(_ value: TimeInterval, _ color: Color, _ total: CGFloat) -> some View {
        Capsule()
            .fill(color)
            .frame(width: value > 0 ? max(4, total * value / maxValue) : 0, height: 5)
    }

    private func hours(_ t: TimeInterval) -> String {
        let h = t / 3600
        return h == h.rounded() ? "\(Int(h))h" : String(format: "%.1fh", h)
    }
}

private struct PanelProjectRow: View {
    let project: Project
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: project.colorHex)).frame(width: 8, height: 8)
                Text(project.title.isEmpty ? "未命名项目" : project.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Text("\(project.completedTaskCount)/\(project.allTasks.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(Color(hex: project.colorHex))
                        .frame(width: project.progress > 0 ? max(5, geo.size.width * project.progress) : 0)
                }
            }
            .frame(height: 5)
            if let milestone = project.nextMilestone, let deadline = milestone.deadline {
                let days = Calendar.app.daysBetween(now, deadline)
                HStack(spacing: 4) {
                    Image(systemName: "flag.fill")
                    Text(milestone.title.isEmpty ? "未命名里程碑" : milestone.title).lineLimit(1)
                    Text("· \(Fmt.monthDay(deadline))")
                    Spacer()
                    Text(dueText(days))
                        .foregroundStyle(days <= 3 ? Color.orange : Color.secondary)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func dueText(_ days: Int) -> String {
        if days < 0 { return "逾期 \(-days) 天" }
        if days == 0 { return "今天截止" }
        return "还剩 \(days) 天"
    }
}
