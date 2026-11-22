import SwiftUI
import SwiftData
import AppKit

struct CalendarBlockView: View {
    let segment: BlockSegment
    let width: CGFloat
    let height: CGFloat
    let hourHeight: CGFloat
    let colW: CGFloat
    let now: Date
    var onMove: (_ days: Int, _ minutes: Int) -> Void
    var onResize: (_ minutes: Int) -> Void

    @State private var dragOffset: CGSize = .zero
    @State private var resizeDelta: CGFloat = 0
    @State private var isDragging = false
    @State private var showPopover = false
    @State private var cursorPushed = false

    private var block: TimeBlock { segment.block }
    private var color: Color { Color(hex: block.colorHex) }

    var body: some View {
        let awaiting = block.isAwaiting(at: now)
        let done = block.status == .completed || block.status == .extended
        let shownHeight = max(18, height + resizeDelta)

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(color.opacity(done ? 0.12 : 0.24))
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(
                    awaiting ? Color.orange : color.opacity(0.85),
                    style: StrokeStyle(lineWidth: awaiting ? 1.6 : 0.8, dash: block.isExtension ? [4, 3] : [])
                )
            Rectangle()
                .fill(color)
                .frame(width: 3)
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    statusIcon(awaiting: awaiting)
                    Text(block.task?.displayTitle ?? "（已删除任务）")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(shownHeight > 40 ? 2 : 1)
                        .strikethrough(block.status == .completed)
                }
                if shownHeight > 34 {
                    Text(timeText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 7)
            .padding(.top, 3)
            .padding(.trailing, 3)
            .foregroundStyle(done ? .secondary : .primary)

            if block.isEditable && segment.isTail {
                resizeHandle(height: shownHeight)
            }
        }
        .frame(width: width, height: shownHeight, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: .black.opacity(isDragging ? 0.2 : 0), radius: 6, y: 2)
        .offset(dragOffset)
        .opacity(isDragging ? 0.85 : 1)
        .onTapGesture { showPopover = true }
        .gesture(moveGesture, including: block.isEditable ? .all : .subviews)
        .popover(isPresented: $showPopover, arrowEdge: .trailing) {
            BlockPopover(block: block) { showPopover = false }
        }
        .help(block.task?.pathDescription ?? "")
    }

    private var timeText: String {
        let minutesDelta = snappedMinutes(resizeDelta)
        let end = block.end.addingTimeInterval(Double(minutesDelta) * 60)
        return Fmt.range(block.start, end)
    }

    @ViewBuilder
    private func statusIcon(awaiting: Bool) -> some View {
        if awaiting {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
        } else if block.status == .completed {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.green)
        } else if block.status == .extended {
            Image(systemName: "arrow.uturn.right.circle")
                .font(.system(size: 10))
                .foregroundStyle(.purple)
        }
    }

    private func resizeHandle(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(height: 7)
                .onHover { inside in
                    // 只在状态切换时 push/pop，保证光标栈平衡
                    guard inside != cursorPushed else { return }
                    cursorPushed = inside
                    if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                }
                .onDisappear {
                    if cursorPushed { NSCursor.pop(); cursorPushed = false }
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named(CalendarWeekView.gridSpace))
                        .onChanged { value in
                            resizeDelta = CGFloat(snappedMinutes(value.translation.height)) / 60 * hourHeight
                        }
                        .onEnded { value in
                            let minutes = snappedMinutes(value.translation.height)
                            resizeDelta = 0
                            if minutes != 0 { onResize(minutes) }
                        }
                )
        }
        .frame(width: width, height: height)
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(CalendarWeekView.gridSpace))
            .onChanged { value in
                isDragging = true
                let days = snappedDays(value.translation.width)
                let minutes = snappedMinutes(value.translation.height)
                dragOffset = CGSize(width: CGFloat(days) * colW, height: CGFloat(minutes) / 60 * hourHeight)
            }
            .onEnded { value in
                let days = snappedDays(value.translation.width)
                let minutes = snappedMinutes(value.translation.height)
                dragOffset = .zero
                isDragging = false
                if days != 0 || minutes != 0 { onMove(days, minutes) }
            }
    }

    private func snappedMinutes(_ dy: CGFloat) -> Int {
        Int((dy / hourHeight * 60 / 15).rounded()) * 15
    }

    private func snappedDays(_ dx: CGFloat) -> Int {
        Int((dx / colW).rounded())
    }
}

// MARK: - 点击时间块的弹出面板

struct BlockPopover: View {
    let block: TimeBlock
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(block.task?.displayTitle ?? "（已删除任务）")
                    .font(.headline)
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text(Fmt.day(block.start) + " " + Fmt.range(block.start, block.end))
                        .font(.callout)
                    if block.isExtension {
                        Text("延长").font(.caption).foregroundStyle(.purple)
                    }
                    Spacer()
                    BlockStatusLabel(block: block, now: appState.now)
                }
            }

            if block.isEditable {
                Divider()
                ResponseControls(block: block, onDone: onClose)
            }

            Divider()
            HStack {
                if let project = block.task?.project {
                    Button("在项目中查看") {
                        onClose()
                        appState.selection = .project(project.persistentModelID)
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                if block.isEditable {
                    Button("删除时间块", role: .destructive) {
                        onClose()
                        let target = block
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 200_000_000)
                            Scheduler.delete(target, in: context)
                            Scheduler.commit(context)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}

// MARK: - 左侧待排期任务

struct TaskTrayView: View {
    @Query(filter: #Predicate<TaskItem> { $0.completedAt == nil }, sort: \TaskItem.sortIndex)
    private var openTasks: [TaskItem]
    @Query(sort: \Project.sortIndex) private var projects: [Project]

    @State private var onlyUnscheduled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("待排期任务").font(.headline)
                Spacer()
                Toggle("仅未排期", isOn: $onlyUnscheduled)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()

            if openTasks.isEmpty {
                ContentUnavailableView("没有未完成的任务", systemImage: "tray", description: Text("先在项目里添加任务"))
            } else {
                List {
                    ForEach(projects.filter { !$0.isArchived }) { project in
                        let projectTasks = trayTasks(for: project)
                        if !projectTasks.isEmpty {
                            Section(project.title.isEmpty ? "未命名项目" : project.title) {
                                ForEach(projectTasks) { task in
                                    TrayTaskRow(task: task)
                                        .draggable(TaskDrag.payload(for: task)) {
                                            TrayTaskRow(task: task)
                                                .padding(8)
                                                .frame(width: 220)
                                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                                        }
                                }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }

            Text("把任务拖到右侧时间轴上排期")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(10)
        }
    }

    private func trayTasks(for project: Project) -> [TaskItem] {
        let id = project.persistentModelID
        return openTasks
            .filter { $0.project?.persistentModelID == id }
            .filter { !onlyUnscheduled || $0.state() == .unscheduled }
            .sorted {
                let m0 = $0.milestone?.sortIndex ?? 0, m1 = $1.milestone?.sortIndex ?? 0
                return m0 == m1 ? $0.sortIndex < $1.sortIndex : m0 < m1
            }
    }
}

private struct TrayTaskRow: View {
    let task: TaskItem

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: task.colorHex))
                .frame(width: 4, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.displayTitle).lineLimit(1)
                Text([task.milestone?.title ?? "", Fmt.minutes(task.suggestedBlockMinutes)]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}
