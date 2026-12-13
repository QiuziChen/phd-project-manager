import SwiftData
import SwiftUI

/// Content of one desktop widget. The window, backdrop and magnetic placement live in DesktopPanelController.
struct DesktopPanelView: View {
    let kind: DesktopWidget
    var onDragChanged: () -> Void = {}
    var onDragEnded: () -> Void = {}
    var onSnap: (PanelCorner) -> Void = { _ in }

    @Environment(AppState.self) private var appState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        // Like system widgets: click anywhere to open the app, drag anywhere to move.
        // Buttons and time blocks inside handle their own clicks first.
        .onTapGesture { openApp() }
        .simultaneousGesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged { _ in onDragChanged() }
                .onEnded { _ in onDragEnded() }
        )
        .contextMenu { menuItems }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(kind.title)
                .font(.system(size: 22, weight: .bold))
            Text(subtitle)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if kind == .today, appState.awaitingCount > 0 {
                Label("\(appState.awaitingCount)", systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                    .help("Blocks awaiting review")
            }
            Menu { menuItems } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 20)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var subtitle: String {
        switch kind {
        case .week: return Fmt.weekRange(starting: appState.calendar.displayCalendar.startOfWeek(for: appState.now))
        case .today: return Fmt.day(appState.now)
        case .projects: return L10n.text("In progress")
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button("Open Main Window") { appState.bringToFront() }
        Menu("Snap to Corner") {
            ForEach(PanelCorner.allCases) { corner in
                Button(corner.title) { onSnap(corner) }
            }
        }
        Button("Widget Settings…") {
            NSApp.activate()
            openSettings()
        }
        Divider()
        Button("Hide \(kind.title)") { UserDefaults.standard.set(false, forKey: kind.visibilityKey) }
    }

    private func openApp() {
        switch kind {
        case .week: appState.selection = .calendar
        case .today: appState.selection = .today
        case .projects: break
        }
        appState.bringToFront()
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .week: WeekWidgetContent()
        case .today: TodayWidgetContent()
        case .projects: ProjectsWidgetContent()
        }
    }
}

// MARK: - Week

struct WeekWidgetContent: View {
    @Environment(AppState.self) private var appState
    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw != "cancelled" }, sort: \TimeBlock.start)
    private var blocks: [TimeBlock]

    var body: some View {
        let weekStart = appState.calendar.displayCalendar.startOfWeek(for: appState.now)
        WeekTimeline(weekStart: weekStart, editable: false,
                     visibleHours: Self.focusedHours(blocks: blocks, weekStart: weekStart))
    }

    /// Hours worth showing: at least 08–20, widened to fit this week's blocks.
    static func focusedHours(blocks: [TimeBlock], weekStart: Date, calendar cal: Calendar = .app) -> Range<Int> {
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return 0..<24 }
        var low = 8, high = 20
        for block in blocks where block.start < weekEnd && block.end > weekStart {
            guard cal.isDate(block.start, inSameDayAs: block.end) else { return 0..<24 }
            low = min(low, cal.component(.hour, from: block.start))
            let end = cal.dateComponents([.hour, .minute], from: block.end)
            high = max(high, (end.hour ?? 0) + ((end.minute ?? 0) > 0 ? 1 : 0))
        }
        return max(0, low)..<min(24, max(high, low + 1))
    }
}

// MARK: - Today

private struct TodayWidgetContent: View {
    @Environment(AppState.self) private var appState
    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw != "cancelled" }, sort: \TimeBlock.start)
    private var blocks: [TimeBlock]

    var body: some View {
        let today = blocks.filter { $0.overlaps(day: appState.now) }
        if today.isEmpty {
            WidgetEmptyState(symbol: "sun.max", text: L10n.text("Nothing scheduled today"))
        } else {
            ViewThatFits(in: .vertical) {
                rows(today).fixedSize(horizontal: false, vertical: true)
                ScrollView { rows(today) }.scrollIndicators(.never)
            }
        }
    }

    private func rows(_ today: [TimeBlock]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(today) { block in
                Button { appState.openBlock(block) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Capsule()
                            .fill(Palette.color(block.colorHex))
                            .frame(width: 4)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(Fmt.range(block.start, block.end))
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                BlockStatusLabel(block: block, now: appState.now)
                            }
                            Text(block.displayTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(block.status == .completed ? .secondary : .primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Review this block")
                if block.uid != today.last?.uid { Divider().opacity(0.6) }
            }
        }
    }
}

// MARK: - Projects

private struct ProjectsWidgetContent: View {
    @Environment(AppState.self) private var appState
    @Query(sort: \Project.sortIndex) private var projects: [Project]

    private var active: [Project] {
        projects.filter { !$0.isArchived && !(!$0.allTasks.isEmpty && $0.progress >= 1) }
    }

    var body: some View {
        let list = active
        if list.isEmpty {
            WidgetEmptyState(symbol: "folder", text: L10n.text("No projects in progress"))
        } else {
            // Richest layout that fits: every task grouped by milestone, then the most urgent open
            // tasks per project, then a scrolling list.
            ViewThatFits(in: .vertical) {
                grid(list, taskLimit: .max, detailed: true)
                grid(list, taskLimit: 6)
                grid(list, taskLimit: 4)
                grid(list, taskLimit: 2)
                ScrollView { grid(list, taskLimit: 4) }.scrollIndicators(.never)
            }
        }
    }

    @ViewBuilder
    private func grid(_ list: [Project], taskLimit: Int, detailed: Bool = false) -> some View {
        if list.count == 1, let only = list.first {
            ProjectCard(project: only, taskLimit: taskLimit == .max ? .max : taskLimit + 4,
                        now: appState.now, detailed: detailed)
        } else {
            twoColumns(list, taskLimit: taskLimit, detailed: detailed)
        }
    }

    private func twoColumns(_ list: [Project], taskLimit: Int, detailed: Bool) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(Array(stride(from: 0, to: list.count, by: 2)), id: \.self) { i in
                GridRow(alignment: .top) {
                    ProjectCard(project: list[i], taskLimit: taskLimit, now: appState.now, detailed: detailed)
                    if i + 1 < list.count {
                        ProjectCard(project: list[i + 1], taskLimit: taskLimit, now: appState.now, detailed: detailed)
                    } else {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
        }
    }
}

struct ProjectCard: View {
    let project: Project
    let taskLimit: Int
    let now: Date
    /// Every task, grouped by milestone (completed ones dimmed at the end of each group).
    var detailed = false

    @Environment(AppState.self) private var appState

    var body: some View {
        let tasks = Self.ordered(project.allTasks.filter { !$0.isCompleted }, now: now)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                appState.selection = .project(project.persistentModelID)
                appState.bringToFront()
            } label: {
                header
            }
            .buttonStyle(.plain)
            .help("Open \(project.title)")

            if detailed {
                milestoneGroups
            } else if tasks.isEmpty {
                Text("No open tasks")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(tasks.prefix(taskLimit)) { task in
                        WidgetTaskRow(task: task, now: now)
                    }
                }
                if tasks.count > taskLimit {
                    Text("+\(tasks.count - taskLimit) more")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 26)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var milestoneGroups: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(project.sortedMilestones.filter { !$0.tasks.isEmpty }) { milestone in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(milestone.title.isEmpty ? L10n.text("Milestone") : milestone.title)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                        if let deadline = milestone.deadline {
                            Text(Fmt.monthDay(deadline))
                                .font(.system(size: 11).monospacedDigit())
                        }
                        Spacer(minLength: 4)
                        Text("\(milestone.completedTaskCount)/\(milestone.tasks.count)")
                            .font(.system(size: 11).monospacedDigit())
                    }
                    .foregroundStyle(.secondary)
                    let open = Self.ordered(milestone.tasks.filter { !$0.isCompleted }, now: now)
                    let done = milestone.sortedTasks.filter(\.isCompleted)
                    ForEach(open + done) { task in
                        WidgetTaskRow(task: task, now: now)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(Palette.color(project.colorHex))
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(project.title.isEmpty ? L10n.text("Untitled project") : project.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                milestoneLine
            }
            Spacer(minLength: 4)
            Text("\(project.completedTaskCount)/\(project.allTasks.count)")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var milestoneLine: some View {
        if let milestone = project.nextMilestone, let deadline = milestone.deadline {
            let days = Calendar.app.daysBetween(now, deadline)
            HStack(spacing: 4) {
                Image(systemName: "flag.fill").font(.system(size: 9))
                Text(milestone.title.isEmpty ? L10n.text("Milestone") : milestone.title).lineLimit(1)
                Text("· \(Self.dueText(days))")
                    .foregroundStyle(days <= 3 ? Color.orange : Color.secondary)
                    .fixedSize()
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        } else if !project.abbreviation.isEmpty {
            Text(project.abbreviation)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    static func dueText(_ days: Int) -> String {
        if days < 0 { return L10n.text("\(-days)d overdue") }
        if days == 0 { return L10n.text("due today") }
        return L10n.text("\(days)d left")
    }

    /// Awaiting review first, then the next scheduled block, then the planned due date, then list order.
    static func ordered(_ tasks: [TaskItem], now: Date) -> [TaskItem] {
        func rank(_ t: TaskItem) -> (Int, Date, Int) {
            if t.state(at: now) == .awaiting { return (0, .distantPast, t.sortIndex) }
            if let next = WidgetTaskRow.nextBlock(of: t, now: now) { return (1, next.start, t.sortIndex) }
            if let due = t.plannedDue { return (2, due, t.sortIndex) }
            return (3, .distantFuture, t.sortIndex)
        }
        return tasks.sorted { rank($0) < rank($1) }
    }
}

struct WidgetTaskRow: View {
    let task: TaskItem
    let now: Date

    @Environment(\.modelContext) private var context

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if task.isCompleted {
                    Scheduler.uncomplete(task)
                } else {
                    Scheduler.complete(task, in: context)
                }
                Scheduler.commit(context)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(task.isCompleted ? Color.green : Color.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(task.isCompleted ? L10n.text("Mark incomplete") : L10n.text("Mark complete"))

            Text(task.displayTitle)
                .font(.system(size: 13))
                .foregroundStyle(task.isCompleted ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            trailing
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if task.isCompleted {
            EmptyView()
        } else if task.state(at: now) == .awaiting {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)
                .help("Awaiting review")
        } else if let next = Self.nextBlock(of: task, now: now) {
            Text(Calendar.app.isDate(next.start, inSameDayAs: now)
                 ? Fmt.time(next.start) : "\(Fmt.weekday(next.start)) \(Fmt.time(next.start))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(next.isRunning(at: now) ? Color.blue : Color.secondary)
        } else if let due = task.plannedDue {
            Text(Fmt.monthDay(due))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(due < now ? Color.orange : Color.secondary)
        }
    }

    static func nextBlock(of task: TaskItem, now: Date) -> TimeBlock? {
        task.blocks
            .filter { $0.status == .planned && $0.end > now }
            .min { $0.start < $1.start }
    }
}

private struct WidgetEmptyState: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(.tertiary)
            Text(text).font(.system(size: 14)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
