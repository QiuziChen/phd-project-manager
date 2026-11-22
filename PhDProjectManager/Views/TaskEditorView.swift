import SwiftUI
import SwiftData

struct TaskEditorView: View {
    @Bindable var task: TaskItem
    var onDelete: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    private var milestones: [Milestone] { task.project?.sortedMilestones ?? [] }

    var body: some View {
        Form {
            Section {
                TextField("标题", text: $task.title)

                Picker("里程碑", selection: Binding(
                    get: { task.milestone?.persistentModelID },
                    set: { id in
                        if let m = milestones.first(where: { $0.persistentModelID == id }), m != task.milestone {
                            // 移到目标里程碑末尾，避免与已有任务的 sortIndex 冲突
                            task.sortIndex = (m.tasks.map(\.sortIndex).max() ?? -1) + 1
                            task.milestone = m
                        }
                    }
                )) {
                    ForEach(milestones) { m in
                        Text(m.title.isEmpty ? "未命名里程碑" : m.title)
                            .tag(Optional(m.persistentModelID))
                    }
                }

                LabeledContent("预计时长") {
                    DurationStepper(minutes: $task.estimatedMinutes)
                }

                Toggle("手动设定计划完成时间", isOn: Binding(
                    get: { task.manualDue != nil },
                    set: { on in task.manualDue = on ? (task.plannedDue ?? Date().roundedUp(toMinutes: 60)) : nil }
                ))
                if let due = task.manualDue {
                    DatePicker("计划完成", selection: Binding(get: { due }, set: { task.manualDue = $0 }))
                }
            }

            Section("备注") {
                TextEditor(text: $task.notes)
                    .font(.body)
                    .frame(minHeight: 70)
                    .scrollContentBackground(.hidden)
            }

            Section("时间块") {
                let blocks = task.visibleBlocks
                if blocks.isEmpty {
                    Text("在「日历」中把任务拖到时间轴上来排期")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                } else {
                    ForEach(blocks) { block in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.day(block.start)).font(.callout)
                                Text(Fmt.range(block.start, block.end) + (block.isExtension ? " · 延长" : ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            BlockStatusLabel(block: block, now: appState.now)
                            if block.isEditable {
                                Button {
                                    Scheduler.delete(block, in: context)
                                    Scheduler.commit(context)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help("删除时间块")
                            }
                        }
                    }
                }
            }

            Section("完成情况") {
                LabeledContent("预计用时", value: Fmt.minutes(task.estimatedMinutes))
                LabeledContent("已安排", value: Fmt.minutes(task.plannedMinutes))
                LabeledContent("实际用时", value: task.actualDuration > 0 ? Fmt.duration(task.actualDuration) : "—")
                LabeledContent("计划完成", value: task.plannedDue.map(Fmt.dayTime) ?? "—")
                LabeledContent("实际完成", value: task.completedAt.map(Fmt.dayTime) ?? "—")
                if let days = task.delayDays(now: appState.now) {
                    LabeledContent("拖延") {
                        Text(days > 0 ? "\(days) 天" : (task.isCompleted ? "按时" : "今天到期"))
                            .foregroundStyle(days > 0 ? Color.orange : Color.green)
                    }
                }
            }

            Section {
                Button(task.isCompleted ? "撤销完成" : "标记完成") {
                    if task.isCompleted {
                        Scheduler.uncomplete(task)
                    } else {
                        Scheduler.complete(task, in: context)
                    }
                    Scheduler.commit(context)
                }
                Button("删除任务", role: .destructive, action: onDelete)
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
            case .completed: return ("已完成", .green)
            case .extended: return ("已延长", .purple)
            case .cancelled: return ("已取消", .secondary)
            case .planned:
                if block.isAwaiting(at: now) { return ("待确认", .orange) }
                if block.isRunning(at: now) { return ("进行中", .blue) }
                return ("已排期", .secondary)
            }
        }()
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
    }
}
