import SwiftUI
import SwiftData

struct TaskEditorView: View {
    @Bindable var task: TaskItem
    var onDelete: () -> Void
    @FocusState private var titleFocused: Bool

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    private var milestones: [Milestone] { task.project?.sortedMilestones ?? [] }

    var body: some View {
        Form {
            Section("Details") {
                TextField("Title", text: $task.title)
                    .font(.appBody)
                    .focused($titleFocused)
                    .onAppear { if task.title.isEmpty { titleFocused = true } }

                Picker("Milestone", selection: Binding(
                    get: { task.milestone?.persistentModelID },
                    set: { id in
                        if let m = milestones.first(where: { $0.persistentModelID == id }), m != task.milestone {
                            m.place(task)
                            try? context.save()
                        }
                    }
                )) {
                    ForEach(milestones) { m in
                        Text(m.title.isEmpty ? L10n.text("Untitled milestone") : m.title)
                            .tag(Optional(m.persistentModelID))
                    }
                }
            }

            Section("Schedule") {
                LabeledContent("Estimated duration") {
                    DurationPicker(minutes: Binding(
                        get: { task.estimatedMinutes },
                        set: { minutes in
                            Scheduler.updateEstimate(task, minutes: minutes)
                            Scheduler.commit(context)
                        }
                    ))
                }

                Toggle("Set a planned due date", isOn: Binding(
                    get: { task.manualDue != nil },
                    set: { on in task.manualDue = on ? (task.plannedDue ?? Date().roundedUp(toMinutes: 60)) : nil }
                ))
                if let due = task.manualDue {
                    DatePicker("Planned due date", selection: Binding(get: { due }, set: { task.manualDue = $0 }))
                }
            }

            Section("Notes") {
                TextEditor(text: $task.notes)
                    .font(.appBody)
                    .frame(minHeight: 70)
                    .scrollContentBackground(.hidden)
            }

            Section("Time Blocks") {
                let blocks = task.visibleBlocks
                if blocks.isEmpty {
                    Text("Select a time on the calendar and assign this task to the event.")
                        .foregroundStyle(.secondary)
                        .font(.appCallout)
                } else {
                    ForEach(blocks) { block in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.day(block.start)).font(.appCallout)
                                Text(Fmt.range(block.start, block.end) + (block.isExtension ? L10n.text(" · Extension") : ""))
                                    .font(.appCallout)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            BlockStatusLabel(block: block, now: appState.now)
                            if block.isEditable {
                                Button {
                                    Scheduler.unschedule(block, in: context)
                                    Scheduler.commit(context)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help("Unschedule Time Block")
                            }
                        }
                    }
                }
            }

            Section("Progress") {
                LabeledContent("Estimated time", value: Fmt.minutes(task.estimatedMinutes))
                LabeledContent("Scheduled time", value: Fmt.minutes(task.plannedMinutes))
                LabeledContent("Actual time", value: task.actualDuration > 0 ? Fmt.duration(task.actualDuration) : "—")
                LabeledContent("Planned due date", value: task.plannedDue.map(Fmt.dayTime) ?? "—")
                LabeledContent("Completed at", value: task.completedAt.map(Fmt.dayTime) ?? "—")
                if let days = task.delayDays(now: appState.now) {
                    LabeledContent("Delay") {
                        Text(days > 0 ? L10n.text("\(days) days") : (task.isCompleted ? L10n.text("On time") : L10n.text("Due today")))
                            .foregroundStyle(days > 0 ? Color.orange : Color.green)
                    }
                }
            }

            Section {
                Button(task.isCompleted ? L10n.text("Mark Incomplete") : L10n.text("Mark Complete")) {
                    if task.isCompleted {
                        Scheduler.uncomplete(task)
                    } else {
                        Scheduler.complete(task, in: context)
                    }
                    Scheduler.commit(context)
                }
                Button("Delete Task", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
    }
}

struct DurationPicker: View {
    @Binding var minutes: Int
#if DEBUG
    // Measure the actual menus in layout tests, including the disabled minute menu.
    var reportHoursFrame: ((CGRect) -> Void)?
    var reportMinutesFrame: ((CGRect) -> Void)?
#endif

    private var hours: Int { minutes / 60 }
    private var minutePart: Int { minutes % 60 }
    @Environment(\.locale) private var locale
    // Allow the longer Chinese units without widening the English form.
    private var menuWidth: CGFloat { locale.language.languageCode == "zh" ? 84 : 68 }

    private var minuteOptions: [Int] {
        // Keep an existing off-grid duration selectable until the user edits it.
        let options = Set([0, 15, 30, 45, minutePart])
        return options.sorted().filter {
            $0 == minutePart || (15...1440).contains(hours * 60 + $0)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Picker("Hours", selection: Binding(
                get: { hours },
                set: { minutes = min(1440, max(15, $0 * 60 + minutePart)) }
            )) {
                ForEach(0...24, id: \.self) { hour in
                    Text("\(hour) h").tag(hour)
                }
                if !(0...24).contains(hours) {
                    Text("\(hours) h").tag(hours)
                }
            }
#if DEBUG
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reportHoursFrame?($0) }
#endif
            .frame(width: menuWidth)

            Picker("Minutes", selection: Binding(
                get: { minutePart },
                set: { minutes = hours * 60 + $0 }
            )) {
                ForEach(minuteOptions, id: \.self) { minute in
                    Text("\(minute) m").tag(minute)
                }
            }
#if DEBUG
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reportMinutesFrame?($0) }
#endif
            .frame(width: menuWidth)
            .disabled(minuteOptions.count == 1)
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }
}

struct BlockStatusLabel: View {
    let block: TimeBlock
    let now: Date

    var body: some View {
        let (text, color): (String, Color) = {
            switch block.status {
            case .completed: return (L10n.text("Work recorded"), .green)
            case .skipped: return (L10n.text("Did not work"), .secondary)
            case .extended: return (L10n.text("Extended"), .purple)
            case .cancelled: return (L10n.text("Cancelled"), .secondary)
            case .planned:
                if block.isAwaiting(at: now) { return (L10n.text("Awaiting review"), .orange) }
                if block.isRunning(at: now) { return (L10n.text("In progress"), .blue) }
                return (L10n.text("Scheduled"), .secondary)
            }
        }()
        Text(text)
            .font(.appCallout.weight(.medium))
            .foregroundStyle(color)
    }
}
