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
                        Text(m.title.isEmpty ? "Untitled milestone" : m.title)
                            .tag(Optional(m.persistentModelID))
                    }
                }
            }

            Section("Schedule") {
                LabeledContent("Estimated duration") {
                    DurationStepper(minutes: Binding(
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
                    Text("Drag this task onto the calendar to schedule it.")
                        .foregroundStyle(.secondary)
                        .font(.appCallout)
                } else {
                    ForEach(blocks) { block in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.day(block.start)).font(.appCallout)
                                Text(Fmt.range(block.start, block.end) + (block.isExtension ? " · Extension" : ""))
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
                        Text(days > 0 ? "\(days) days" : (task.isCompleted ? "On time" : "Due today"))
                            .foregroundStyle(days > 0 ? Color.orange : Color.green)
                    }
                }
            }

            Section {
                Button(task.isCompleted ? "Mark Incomplete" : "Mark Complete") {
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

struct DurationStepper: View {
    @Binding var minutes: Int

    var body: some View {
        Stepper(value: $minutes, in: 15...(24 * 60), step: 15) {
            Text(Fmt.minutes(minutes))
                .monospacedDigit()
        }
    }
}

struct BlockStatusLabel: View {
    let block: TimeBlock
    let now: Date

    var body: some View {
        let (text, color): (String, Color) = {
            switch block.status {
            case .completed: return ("Completed", .green)
            case .extended: return ("Extended", .purple)
            case .cancelled: return ("Cancelled", .secondary)
            case .planned:
                if block.isAwaiting(at: now) { return ("Awaiting review", .orange) }
                if block.isRunning(at: now) { return ("In progress", .blue) }
                return ("Scheduled", .secondary)
            }
        }()
        Text(text)
            .font(.appCallout.weight(.medium))
            .foregroundStyle(color)
    }
}
