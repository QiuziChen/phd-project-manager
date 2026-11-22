import SwiftUI
import SwiftData

struct ProjectDetailView: View {
    @Bindable var project: Project
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    @State private var selectedTaskID: PersistentIdentifier?
    @State private var showInspector = false
    @State private var milestonePendingDeletion: Milestone?

    private var selectedTask: TaskItem? {
        guard let selectedTaskID else { return nil }
        return project.allTasks.first { $0.persistentModelID == selectedTaskID }
    }

    var body: some View {
        List(selection: $selectedTaskID) {
            Section {
                ProjectHeader(project: project)
            }

            ForEach(project.sortedMilestones) { milestone in
                Section {
                    ForEach(milestone.sortedTasks) { task in
                        TaskRow(task: task, now: appState.now)
                            .tag(task.persistentModelID)
                    }
                    .onMove { source, destination in
                        moveTasks(in: milestone, from: source, to: destination)
                    }
                    NewTaskField(milestone: milestone)
                } header: {
                    MilestoneHeader(milestone: milestone) {
                        milestonePendingDeletion = milestone
                    }
                }
            }

            Section {
                Button(action: addMilestone) {
                    Label("添加里程碑", systemImage: "flag.badge.ellipsis")
                }
                .buttonStyle(.borderless)
            }
        }
        .listStyle(.inset)
        .navigationTitle(project.title.isEmpty ? "未命名项目" : project.title)
        .inspector(isPresented: $showInspector) {
            Group {
                if let task = selectedTask {
                    TaskEditorView(task: task) { deleteTask(task) }
                        .id(task.persistentModelID)
                } else {
                    ContentUnavailableView("选择一个任务", systemImage: "checklist", description: Text("在左侧点选任务查看和编辑详情"))
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
        }
        .toolbar {
            ToolbarItem {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("任务详情", systemImage: "sidebar.right")
                }
            }
        }
        .onChange(of: selectedTaskID) { _, newValue in
            if newValue != nil { showInspector = true }
        }
        .confirmationDialog(
            "删除里程碑「\(milestonePendingDeletion?.title ?? "")」？",
            isPresented: Binding(
                get: { milestonePendingDeletion != nil },
                set: { if !$0 { milestonePendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let m = milestonePendingDeletion { deleteMilestone(m) }
                milestonePendingDeletion = nil
            }
        } message: {
            Text("其中的任务和时间块也会一并删除。")
        }
    }

    // MARK: - Actions

    private func addMilestone() {
        let index = (project.milestones.map(\.sortIndex).max() ?? -1) + 1
        let milestone = Milestone(title: "里程碑 \(index + 1)", sortIndex: index)
        context.insert(milestone)
        milestone.project = project
        try? context.save()
    }

    private func moveTasks(in milestone: Milestone, from source: IndexSet, to destination: Int) {
        var list = milestone.sortedTasks
        list.move(fromOffsets: source, toOffset: destination)
        for (i, t) in list.enumerated() { t.sortIndex = i }
        try? context.save()
    }

    private func deleteTask(_ task: TaskItem) {
        selectedTaskID = nil
        NotificationService.shared.clearDelivered(for: task)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            context.delete(task)
            Scheduler.commit(context)
        }
    }

    private func deleteMilestone(_ milestone: Milestone) {
        if let selectedTask, selectedTask.milestone == milestone { selectedTaskID = nil }
        for task in milestone.tasks { NotificationService.shared.clearDelivered(for: task) }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            context.delete(milestone)
            Scheduler.commit(context)
        }
    }
}

// MARK: - 项目头部

private struct ProjectHeader: View {
    @Bindable var project: Project

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("项目名称", text: $project.title)
                .font(.title2.bold())
                .textFieldStyle(.plain)

            TextField("项目说明（可选）", text: $project.notes, axis: .vertical)
                .textFieldStyle(.plain)
                .foregroundStyle(.secondary)
                .lineLimit(1...4)

            HStack(spacing: 16) {
                HStack(spacing: 7) {
                    ForEach(Palette.colors, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 13, height: 13)
                            .overlay(
                                Circle()
                                    .stroke(Color.primary.opacity(hex == project.colorHex ? 0.7 : 0), lineWidth: 1.5)
                                    .padding(-3)
                            )
                            .contentShape(Circle())
                            .onTapGesture { project.colorHex = hex }
                    }
                }
                Divider().frame(height: 14)
                OptionalDatePicker(title: "项目截止", date: $project.deadline)
            }

            let total = project.allTasks.count
            ProgressView(value: project.progress) {
                Text(total == 0 ? "还没有任务" : "进度 \(Int((project.progress * 100).rounded()))% · \(project.completedTaskCount)/\(total) 个任务")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .tint(Color(hex: project.colorHex))
        }
        .padding(.vertical, 6)
    }
}

// MARK: - 里程碑头部

private struct MilestoneHeader: View {
    @Bindable var milestone: Milestone
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "flag.fill")
                .font(.caption)
                .foregroundStyle(Color(hex: milestone.project?.colorHex ?? Palette.neutral))
            TextField("里程碑名称", text: $milestone.title)
                .textFieldStyle(.plain)
                .font(.headline)
                .foregroundStyle(.primary)
            Spacer()
            OptionalDatePicker(title: "截止", date: $milestone.deadline)
                .font(.caption)
            if !milestone.tasks.isEmpty {
                Text("\(milestone.completedTaskCount)/\(milestone.tasks.count)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Menu {
                Button("删除里程碑…", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.top, 8)
        .textCase(nil)
    }
}

// MARK: - 任务行

struct TaskRow: View {
    @Bindable var task: TaskItem
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            TaskCheckButton(task: task)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.displayTitle)
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                HStack(spacing: 10) {
                    Label(Fmt.minutes(task.estimatedMinutes), systemImage: "hourglass")
                    if let due = task.plannedDue {
                        Label(Fmt.dayTime(due), systemImage: "calendar")
                    }
                    if let days = task.delayDays(now: now), days > 0 {
                        Text("拖延 \(days) 天").foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
            }
            Spacer()
            TaskStateBadge(state: task.state(at: now))
        }
        .padding(.vertical, 3)
    }
}

/// 勾选/取消完成
struct TaskCheckButton: View {
    let task: TaskItem
    @Environment(\.modelContext) private var context

    var body: some View {
        Button {
            if task.isCompleted {
                Scheduler.uncomplete(task)
            } else {
                Scheduler.complete(task, in: context)
            }
            Scheduler.commit(context)
        } label: {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16))
                .foregroundStyle(task.isCompleted ? Color.green : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(task.isCompleted ? "撤销完成" : "标记完成")
    }
}

struct TaskStateBadge: View {
    let state: TaskState

    var body: some View {
        let (text, color): (String, Color) = {
            switch state {
            case .unscheduled: return ("未排期", .secondary)
            case .scheduled: return ("已排期", .blue)
            case .awaiting: return ("待确认", .orange)
            case .completed: return ("已完成", .green)
            }
        }()
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

// MARK: - 新建任务输入框

private struct NewTaskField: View {
    let milestone: Milestone
    @Environment(\.modelContext) private var context
    @State private var text = ""

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .foregroundStyle(.secondary)
                .frame(width: 16)
            TextField("添加任务，回车确认", text: $text)
                .textFieldStyle(.plain)
                .onSubmit(add)
        }
        .padding(.vertical, 3)
    }

    private func add() {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let index = (milestone.tasks.map(\.sortIndex).max() ?? -1) + 1
        let task = TaskItem(title: title, sortIndex: index)
        context.insert(task)
        task.milestone = milestone
        try? context.save()
        text = ""
    }
}

// MARK: - 可选日期

struct OptionalDatePicker: View {
    let title: String
    @Binding var date: Date?
    var components: DatePickerComponents = .date

    var body: some View {
        HStack(spacing: 6) {
            Toggle(title, isOn: Binding(
                get: { date != nil },
                set: { on in
                    if on {
                        let cal = Calendar.app
                        let base = cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: Date())) ?? Date()
                        date = date ?? cal.date(bySettingHour: 18, minute: 0, second: 0, of: base)
                    } else {
                        date = nil
                    }
                }
            ))
            .toggleStyle(.checkbox)

            if let current = date {
                DatePicker("", selection: Binding(get: { current }, set: { date = $0 }), displayedComponents: components)
                    .labelsHidden()
                    .datePickerStyle(.field)
                    .fixedSize()
            }
        }
    }
}
