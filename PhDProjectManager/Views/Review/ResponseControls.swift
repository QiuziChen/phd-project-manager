import SwiftUI
import SwiftData

/// Completion and extension actions shared across the app.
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
                    Label("Complete", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                Menu {
                    Button("Extend by 30 Minutes") { extend(.minutes(30)) }
                    Button("Extend by 1 Hour") { extend(.minutes(60)) }
                    Button("Extend by 2 Hours") { extend(.minutes(120)) }
                    Button("Continue Tomorrow at the Same Time") { extend(.tomorrowSameTime) }
                    Divider()
                    Button("Custom Time…") {
                        customStart = max(block.end, Date().roundedUp(toMinutes: 15))
                        customMinutes = max(15, Int(block.duration / 60))
                        showCustom = true
                    }
                } label: {
                    Label("Extend", systemImage: "clock.arrow.circlepath")
                }
                .fixedSize()
            }

            if showCustom {
                VStack(alignment: .leading, spacing: 8) {
                    DatePicker("Start time", selection: $customStart)
                    HStack {
                        Text("Duration")
                        DurationStepper(minutes: $customMinutes)
                        Spacer()
                        Button("Cancel") { showCustom = false }
                        Button("Add Time Block") {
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

/// Review sheet for notification responses.
struct ConfirmBlockSheet: View {
    let block: TimeBlock
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(block.isAwaiting() ? "Time Block Ended" : "Time Blocks")
                .font(.appCallout)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(block.displayTitle)
                    .font(.appTitle3.bold())
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).foregroundStyle(.secondary)
                }
                Text(Fmt.day(block.start) + " " + Fmt.range(block.start, block.end))
                    .font(.appCallout)
            }

            if block.isEditable {
                Text("Mark the task complete or extend it with a new time block.")
                    .font(.appCallout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ResponseControls(block: block) { dismiss() }
            } else {
                Text("You have already reviewed this time block.")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Review Later") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}

/// A row representing a time block.
struct BlockRow: View {
    let block: TimeBlock
    let now: Date
    var showDay = false

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Palette.color(block.colorHex))
                .frame(width: 4, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.displayTitle)
                    .fontWeight(.medium)
                    .strikethrough(block.status == .completed)
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).font(.appCallout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text((showDay ? Fmt.day(block.start) + " " : "") + Fmt.range(block.start, block.end))
                    .font(.appCallout)
                    .monospacedDigit()
                BlockStatusLabel(block: block, now: now)
            }
        }
    }
}
