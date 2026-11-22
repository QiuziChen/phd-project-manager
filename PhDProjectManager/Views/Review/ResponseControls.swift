import SwiftUI
import SwiftData

/// 时间块的"完成 / 延长"操作区，用于确认面板、今日视图、每日汇报和日历弹出面板
struct ResponseControls: View {
    let block: TimeBlock
    var onDone: () -> Void = {}

    @Environment(\.modelContext) private var context
    @State private var showCustom = false
    @State private var customStart = Date()
    @State private var customMinutes = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    guard let task = block.task else { return }
                    Scheduler.complete(task, respondingTo: block, in: context)
                    finish()
                } label: {
                    Label("完成", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                Menu {
                    Button("延长 30 分钟") { extend(.minutes(30)) }
                    Button("延长 1 小时") { extend(.minutes(60)) }
                    Button("延长 2 小时") { extend(.minutes(120)) }
                    Button("明天同一时段继续") { extend(.tomorrowSameTime) }
                    Divider()
                    Button("自定义时间…") {
                        customStart = max(block.end, Date().roundedUp(toMinutes: 15))
                        customMinutes = max(15, Int(block.duration / 60))
                        showCustom = true
                    }
                } label: {
                    Label("延长", systemImage: "clock.arrow.circlepath")
                }
                .fixedSize()
            }

            if showCustom {
                VStack(alignment: .leading, spacing: 8) {
                    DatePicker("新时间块开始", selection: $customStart)
                    HStack {
                        Text("时长")
                        DurationStepper(minutes: $customMinutes)
                        Spacer()
                        Button("取消") { showCustom = false }
                        Button("添加时间块") {
                            extend(.custom(start: customStart, minutes: customMinutes))
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func extend(_ preset: ExtendPreset) {
        Scheduler.extend(block, preset: preset, in: context)
        showCustom = false
        finish()
    }

    private func finish() {
        Scheduler.commit(context)
        onDone()
    }
}

/// 点击通知后弹出的确认面板
struct ConfirmBlockSheet: View {
    let block: TimeBlock
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(block.isAwaiting() ? "时间块已结束" : "时间块")
                .font(.caption)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(block.task?.displayTitle ?? "（已删除任务）")
                    .font(.title3.bold())
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).foregroundStyle(.secondary)
                }
                Text(Fmt.day(block.start) + " " + Fmt.range(block.start, block.end))
                    .font(.callout)
            }

            if block.isEditable {
                Text("完成了吗？完成即视为按时；没完成可以延长，会在日历上新增一个时间块。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ResponseControls(block: block) { dismiss() }
            } else {
                Text("这个时间块已经处理过了。")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("稍后确认") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}

/// 时间块列表行
struct BlockRow: View {
    let block: TimeBlock
    let now: Date
    var showDay = false

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: block.colorHex))
                .frame(width: 4, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.task?.displayTitle ?? "（已删除任务）")
                    .fontWeight(.medium)
                    .strikethrough(block.status == .completed)
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text((showDay ? Fmt.day(block.start) + " " : "") + Fmt.range(block.start, block.end))
                    .font(.callout)
                    .monospacedDigit()
                BlockStatusLabel(block: block, now: now)
            }
        }
    }
}
