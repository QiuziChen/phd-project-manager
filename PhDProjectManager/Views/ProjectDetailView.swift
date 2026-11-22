import SwiftUI
import SwiftData

struct ProjectDetailView: View {
    @Bindable var project: Project
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    @State private var selectedTaskID: PersistentIdentifier?
    @State private var showInspector = false
    @State private var milestonePendingDeletion: Milestone?
    @State private var collapsed: Set<PersistentIdentifier> = []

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
                let id = milestone.persistentModelID
                let tasks = milestone.sortedTasks
                Section {
                    if !collapsed.contains(id) {
                        ForEach(tasks) { task in
                            TaskRow(task: task, now: appState.now)
                                .contentShape(Rectangle())
                                .onTapGesture { edit(task) }
                                .draggable(TaskDrag.payload(for: task))
                                .tag(task.persistentModelID)
                        }
                        .dropDestination(for: String.self) { items, index in
                            moveTask(items, to: milestone, before: tasks.dropFirst(index).first)
                        }
                    }
                    if tasks.isEmpty || !collapsed.contains(id) {
                        addTaskButton(in: milestone)
                            .selectionDisabled()
                    }
                } header: {
                    MilestoneHeader(milestone: milestone, isCollapsed: collapsed.contains(id),
                                    onToggle: { toggle(id) }) {
                        milestonePendingDeletion = milestone
                    }
                    .dropDestination(for: String.self) { items, _ in
                        moveTask(items, to: milestone, before: nil)
                    }
                }
            }

            Section {
                Button(action: addMilestone) {
                    Label("Add Milestone", systemImage: "flag.badge.ellipsis")
                }
                .buttonStyle(.borderless)
            }
        }
        .listStyle(.inset)
        .navigationTitle(project.title.isEmpty ? "Untitled project" : project.title)
        .inspector(isPresented: $showInspector) {
            Group {
                if let task = selectedTask {
                    TaskEditorView(task: task) { deleteTask(task) }
                        .id(task.persistentModelID)
                } else {
                    ContentUnavailableView("Select a Task", systemImage: "checklist", description: Text("Select a task to view or edit its details."))
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
        }
        .toolbar {
            ToolbarItem {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Task Details", systemImage: "sidebar.right")
                }
            }
        }
        .onChange(of: selectedTaskID) { _, newValue in
            if newValue != nil { showInspector = true }
        }
        .confirmationDialog(
            "Delete milestone “\(milestonePendingDeletion?.title ?? "")”?",
            isPresented: Binding(
                get: { milestonePendingDeletion != nil },
                set: { if !$0 { milestonePendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let m = milestonePendingDeletion { deleteMilestone(m) }
                milestonePendingDeletion = nil
            }
        } message: {
            Text("This also deletes its tasks and time blocks.")
        }
    }

    // MARK: - Actions

    private func toggle(_ id: PersistentIdentifier) {
        withAnimation(.snappy) {
            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        }
    }

    private func addMilestone() {
        let index = (project.milestones.map(\.sortIndex).max() ?? -1) + 1
        let milestone = Milestone(title: "Milestone \(index + 1)", sortIndex: index)
        context.insert(milestone)
        milestone.project = project
        try? context.save()
    }

    private func edit(_ task: TaskItem) {
        selectedTaskID = task.persistentModelID
        showInspector = true
    }

    private func addTaskButton(in milestone: Milestone) -> some View {
        Button {
            let task = TaskItem(title: "", sortIndex: 0)
            context.insert(task)
            milestone.place(task)
            try? context.save()
            collapsed.remove(milestone.persistentModelID)
            edit(task)
        } label: {
            Label("Add Task", systemImage: "plus")
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help("Add a task here")
        .frame(maxWidth: .infinity, alignment: .leading)
        .dropDestination(for: String.self) { items, _ in
            moveTask(items, to: milestone, before: nil)
        }
    }

    @discardableResult
    private func moveTask(_ items: [String], to milestone: Milestone, before next: TaskItem?) -> Bool {
        guard let payload = items.first, let task = project.allTasks.first(where: {
            TaskDrag.payload(for: $0) == payload
        }) else { return false }
        milestone.place(task, before: next)
        collapsed.remove(milestone.persistentModelID)
        try? context.save()
        return true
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

// MARK: - Project header

private struct ProjectHeader: View {
    @Bindable var project: Project
    @State private var editingStyle = false

    private var color: Color { Palette.color(project.colorHex) }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Project name", text: $project.title)
                    .font(.app(size: 26, weight: .bold))
                    .textFieldStyle(.plain)

                HStack(spacing: 8) {
                    Button { editingStyle = true } label: {
                        HStack(spacing: 6) {
                            Circle().fill(color).frame(width: 9, height: 9)
                            Text(project.abbreviation.isEmpty ? "Add Abbreviation" : project.abbreviation)
                        }
                        .font(.appCallout.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(color.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Change the color and abbreviation")
                    .popover(isPresented: $editingStyle, arrowEdge: .bottom) {
                        ProjectStyleEditor(project: project)
                    }

                    DeadlinePill(date: $project.deadline)

                    let total = project.allTasks.count
                    Text(total == 0 ? "No tasks yet" : "\(project.completedTaskCount) of \(total) tasks done")
                        .font(.appCallout)
                        .foregroundStyle(.secondary)
                }

                TextField("Add notes", text: $project.notes, axis: .vertical)
                    .font(.appBody)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.secondary)
                    .lineLimit(1...4)
            }
            Spacer(minLength: 12)
            ProgressRing(progress: project.progress, color: color, lineWidth: 7,
                         labelFont: .app(size: 15, weight: .semibold).monospacedDigit())
                .frame(width: 64, height: 64)
        }
        .padding(.vertical, 10)
    }
}

private struct ProjectStyleEditor: View {
    @Bindable var project: Project

    var body: some View {
        Form {
            TextField("Abbreviation", text: $project.abbreviation, prompt: Text("e.g. VRP")).font(.appBody)
            LabeledContent("Color") {
                HStack(spacing: 8) {
                    ForEach(Palette.colors, id: \.self) { hex in
                        Button { project.colorHex = hex } label: {
                            Circle()
                                .fill(Palette.color(hex))
                                .frame(width: 18, height: 18)
                                .overlay(Circle().stroke(Color.primary.opacity(hex == project.colorHex.lowercased() ? 0.8 : 0),
                                                         lineWidth: 2).padding(-3))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 340)
    }
}

// MARK: - Milestone header

private struct MilestoneHeader: View {
    @Bindable var milestone: Milestone
    var isCollapsed: Bool
    var onToggle: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: "chevron.right")
                    .font(.appCallout.weight(.semibold))
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
            }
            .buttonStyle(.plain)
            .help(isCollapsed ? "Show tasks" : "Hide tasks")
            Image(systemName: "flag.fill")
                .font(.appCallout)
                .foregroundStyle(Palette.color(milestone.project?.colorHex ?? Palette.neutral))
            TextField("Milestone name", text: $milestone.title)
                .textFieldStyle(.plain)
                .font(.appTitle3.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            if !milestone.tasks.isEmpty {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                    .frame(width: 70, height: 5)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Palette.color(milestone.project?.colorHex ?? Palette.neutral))
                            .frame(width: 70 * milestone.progress, height: 5)
                    }
                Text("\(milestone.completedTaskCount)/\(milestone.tasks.count)")
                    .font(.appCallout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            DeadlinePill(date: $milestone.deadline, compact: true)
            Menu {
                Button("Delete Milestone…", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.top, 10)
        .padding(.bottom, 2)
        .textCase(nil)
    }
}

// MARK: - Task row

struct TaskRow: View {
    @Bindable var task: TaskItem
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            TaskCheckButton(task: task)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.displayTitle)
                    .font(.appBody.weight(.medium))
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                HStack(spacing: 10) {
                    Label(Fmt.minutes(task.estimatedMinutes), systemImage: "hourglass")
                    if let due = task.plannedDue {
                        Label(Fmt.dayTime(due), systemImage: "calendar")
                    }
                    if let days = task.delayDays(now: now), days > 0 {
                        Text("\(days) days late").foregroundStyle(.orange)
                    }
                }
                .font(.appCallout)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
            }
            Spacer()
            if !task.isCompleted, let next = WidgetTaskRow.nextBlock(of: task, now: now) {
                Text(Calendar.app.isDate(next.start, inSameDayAs: now)
                     ? "Today \(Fmt.time(next.start))" : "\(Fmt.weekday(next.start)) \(Fmt.time(next.start))")
                    .font(.appCallout.monospacedDigit())
                    .foregroundStyle(next.isRunning(at: now) ? Color.blue : Color.secondary)
            }
            TaskStateBadge(state: task.state(at: now))
        }
        .padding(.vertical, 5)
    }
}

/// Toggle task completion.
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
                .font(.app(size: 16))
                .foregroundStyle(task.isCompleted ? Color.green : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(task.isCompleted ? "Mark Incomplete" : "Mark Complete")
    }
}

struct TaskStateBadge: View {
    let state: TaskState

    var body: some View {
        let (text, color): (String, Color) = {
            switch state {
            case .unscheduled: return ("Unscheduled", .secondary)
            case .scheduled: return ("Scheduled", .blue)
            case .awaiting: return ("Awaiting review", .orange)
            case .completed: return ("Completed", .green)
            }
        }()
        Text(text)
            .font(.appSubheadline.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

// MARK: - Optional dates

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
