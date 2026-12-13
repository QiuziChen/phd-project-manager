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
    let editable: Bool
    let onUnschedule: ((TimeBlock) -> Void)?
    let onEdit: ((TimeBlock) -> Void)?
    @Environment(AppState.self) private var appState
    var onMove: (_ days: Int, _ minutes: Int) -> Void
    var onResize: (_ minutes: Int) -> Void

    @State private var dragOffset: CGSize = .zero
    @State private var resizeDelta: CGFloat = 0
    @State private var isDragging = false
    @State private var showPopover = false
    @State private var cursorPushed = false

    private var block: TimeBlock { segment.block }
    private var color: Color { Palette.color(block.colorHex) }

    var body: some View {
        let awaiting = block.isAwaiting(at: now)
        let done = block.workInterval != nil || block.status == .skipped
        let shownHeight = max(2, height + resizeDelta)

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(color.opacity(done ? 0.12 : 0.24))
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(
                    awaiting ? Color.orange : color.opacity(0.30),
                    style: StrokeStyle(lineWidth: awaiting ? 1.6 : 0.8, dash: block.isExtension ? [4, 3] : [])
                )
            Rectangle()
                .fill(color)
                .frame(width: 3)
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
                .padding(.vertical, 2)

            if shownHeight >= 12 {
                blockLabel(height: shownHeight, awaiting: awaiting, done: done)
            }

            if editable && block.isEditable && segment.isTail {
                resizeHandle(height: shownHeight)
            }
        }
        .frame(width: width, height: shownHeight, alignment: .topLeading)
        .clipped()
        .contentShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: .black.opacity(isDragging ? 0.2 : 0), radius: 6, y: 2)
        .offset(dragOffset)
        .opacity(isDragging ? 0.85 : 1)
        .onTapGesture {
            if editable { showPopover = true } else { appState.openBlock(block) }
        }
        .gesture(moveGesture, including: editable && block.isEditable ? .all : .subviews)
        .contextMenu {
            if block.isEditable, let onEdit {
                Button("Edit Event…", systemImage: "pencil") { onEdit(block) }
            }
            if block.isEditable, let onUnschedule {
                Button(block.isStandalone ? L10n.text("Delete Event") : L10n.text("Unschedule"),
                       systemImage: block.isStandalone ? "trash" : "tray.and.arrow.down",
                       role: block.isStandalone ? .destructive : nil) { onUnschedule(block) }
            }
        }
        .popover(isPresented: $showPopover, arrowEdge: .trailing) {
            BlockPopover(block: block, onUnschedule: onUnschedule, onEdit: onEdit) { showPopover = false }
        }
        .help("\(block.displayTitle) · \(timeText)")
        .accessibilityLabel("\(block.displayTitle), \(timeText)")
    }

    private func blockLabel(height: CGFloat, awaiting: Bool, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                statusIcon(awaiting: awaiting)
                Text(block.displayTitle)
                    .font(.app(size: 13, weight: .semibold))
                    .lineLimit(height > 40 ? 2 : 1)
                    .strikethrough(block.status == .skipped)
            }
            if height > 34 {
                Text(timeText)
                    .font(.app(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 5)
        .padding(.top, height < 18 ? 0 : 2)
        .padding(.trailing, 3)
        .foregroundStyle(done ? .secondary : .primary)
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
                .font(.app(size: 10))
                .foregroundStyle(.orange)
        } else if block.status == .completed {
            Image(systemName: "checkmark.circle.fill")
                .font(.app(size: 10))
                .foregroundStyle(.green)
        } else if block.status == .extended {
            Image(systemName: "arrow.uturn.right.circle")
                .font(.app(size: 10))
                .foregroundStyle(.purple)
        } else if block.status == .skipped {
            Image(systemName: "minus.circle")
                .font(.app(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func resizeHandle(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(height: min(6, height / 3))
                .onHover { inside in
                    // Balance cursor pushes and pops.
                    guard inside != cursorPushed else { return }
                    cursorPushed = inside
                    if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                }
                .onDisappear {
                    if cursorPushed { NSCursor.pop(); cursorPushed = false }
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named(WeekTimeline.gridSpace))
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
        DragGesture(minimumDistance: 4, coordinateSpace: .named(WeekTimeline.gridSpace))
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

// MARK: - Block details

struct BlockPopover: View {
    let block: TimeBlock
    let onUnschedule: ((TimeBlock) -> Void)?
    let onEdit: ((TimeBlock) -> Void)?
    var onClose: () -> Void

    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(block.displayTitle)
                    .font(.appHeadline)
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).font(.appCallout).foregroundStyle(.secondary)
                }
                HStack {
                    Text(Fmt.day(block.start) + " " + Fmt.range(block.start, block.end))
                        .font(.appCallout)
                    if block.isExtension {
                        Text("Extension").font(.appCallout).foregroundStyle(.purple)
                    }
                    Spacer()
                    BlockStatusLabel(block: block, now: appState.now)
                }
            }

            if block.canReview && block.start < appState.now {
                Divider()
                ResponseControls(block: block, onDone: onClose)
            } else if block.workInterval != nil {
                RecordedWorkDetails(block: block)
            }

            Divider()
            HStack {
                if let project = block.task?.project {
                    Button("Show in Project") {
                        onClose()
                        appState.selection = .project(project.persistentModelID)
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                if block.isEditable, let onEdit {
                    Button("Edit Event…") {
                        onClose()
                        onEdit(block)
                    }
                }
                if block.isEditable, let onUnschedule {
                    Button(block.isStandalone ? L10n.text("Delete Event") : L10n.text("Unschedule"), role: block.isStandalone ? .destructive : nil) {
                        onClose()
                        onUnschedule(block)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 395)
    }
}

// MARK: - Unscheduled task tray

struct TaskTrayView: View {
    @Query(filter: #Predicate<TaskItem> { $0.completedAt == nil }, sort: \TaskItem.sortIndex)
    private var openTasks: [TaskItem]
    @Query(sort: \Project.sortIndex) private var projects: [Project]

    @Binding var onlyUnscheduled: Bool
    var onSchedule: ((TaskItem) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Task Tray").font(.appHeadline)
                Spacer()
                Toggle("Unscheduled only", isOn: $onlyUnscheduled)
                    .toggleStyle(.checkbox)
                    .font(.appCallout)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()

            if openTasks.isEmpty {
                ContentUnavailableView("No open tasks", systemImage: "tray")
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(projects.filter { !$0.isArchived }) { project in
                        let projectTasks = trayTasks(for: project)
                        if !projectTasks.isEmpty {
                            Section(project.title.isEmpty ? L10n.text("Untitled project") : project.title) {
                                ForEach(projectTasks) { task in
                                    Group {
                                        if let onSchedule {
                                            Button { onSchedule(task) } label: { TrayTaskRow(task: task) }
                                                .buttonStyle(.plain)
                                        } else {
                                            TrayTaskRow(task: task)
                                        }
                                    }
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

            Group {
                if onSchedule != nil {
                    Text("Click a task or drag it onto a date. Double-click empty space to create an event.")
                } else {
                    Text("Drag across an empty time slot to create an event, or drag a task onto the calendar.")
                }
            }
            .font(.appCallout)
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
                .fill(Palette.color(task.colorHex))
                .frame(width: 4, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.displayTitle).lineLimit(1)
                Text([task.milestone?.title ?? "", L10n.text("Est. \(Fmt.minutes(task.estimatedMinutes))")]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.appCallout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}
