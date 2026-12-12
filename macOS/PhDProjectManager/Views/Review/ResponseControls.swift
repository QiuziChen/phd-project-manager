import SwiftUI
import SwiftData

/// Review a single event from the calendar, Today, or daily report.
struct ResponseControls: View {
    let block: TimeBlock
    let onDone: () -> Void
    @Environment(\.modelContext) private var context
    @State private var actualStart: Date
    @State private var actualEnd: Date
    @State private var note = ""
    @State private var editingDetails = false
    @State private var recordFailed = false

    init(block: TimeBlock, onDone: @escaping () -> Void = {}) {
        self.block = block
        self.onDone = onDone
        _actualStart = State(initialValue: block.start)
        _actualEnd = State(initialValue: min(block.end, Date()))
    }

    private var validInterval: Bool { actualStart < actualEnd && actualEnd <= Date() }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            DisclosureGroup(isExpanded: $editingDetails) {
                VStack(alignment: .leading, spacing: 8) {
                    DatePicker("Actual start", selection: $actualStart)
                    DatePicker("Actual end", selection: $actualEnd)
                    TextField("Progress note (optional)", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                    if !validInterval {
                        Text("Actual end must follow the start and be in the past.")
                            .font(.appCallout).foregroundStyle(.red)
                    }
                }
                .padding(.top, 5)
            } label: {
                Text("Actual work · \(Fmt.duration(max(0, actualEnd.timeIntervalSince(actualStart))))")
                    .font(.appCallout)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { recordButton; completeButton; skipButton }
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) { recordButton; skipButton }
                    completeButton
                }
            }
            if recordFailed {
                Text("Check the actual times and event status before saving.")
                    .font(.appCallout).foregroundStyle(.red)
            }
        }
    }

    private var recordButton: some View {
        Button("Record Work") { record(completeTask: false) }
            .buttonStyle(.borderedProminent)
            .disabled(!validInterval)
    }

    @ViewBuilder
    private var completeButton: some View {
        if block.task?.isCompleted == false {
            Button("Record & Complete Task") { record(completeTask: true) }
                .disabled(!validInterval)
        }
    }

    private var skipButton: some View {
        Button("Did Not Work") {
            Scheduler.skip(block)
            finish()
        }
    }

    private func record(completeTask: Bool) {
        guard Scheduler.recordWork(block, actualStart: actualStart, actualEnd: actualEnd, note: note,
                                   completeTask: completeTask, in: context) else {
            editingDetails = true
            recordFailed = true
            return
        }
        finish()
    }

    private func finish() {
        Scheduler.commit(context)
        onDone()
    }
}

struct RecordedWorkDetails: View {
    let block: TimeBlock

    var body: some View {
        if let interval = block.workInterval {
            VStack(alignment: .leading, spacing: 4) {
                Text("Recorded work · \(Fmt.duration(interval.duration))").font(.appCallout.bold())
                Text(Fmt.dayTime(interval.start) + " – " + Fmt.dayTime(interval.end))
                    .font(.appCallout)
                if !block.progressNote.isEmpty {
                    Text(block.progressNote).font(.appCallout)
                }
            }
        }
    }
}

/// Event details opened from a notification, widget, or the Today page.
struct ConfirmBlockSheet: View {
    let block: TimeBlock
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            BlockStatusLabel(block: block, now: appState.now)
            VStack(alignment: .leading, spacing: 4) {
                Text(block.displayTitle).font(.appTitle3.bold())
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).foregroundStyle(.secondary)
                }
                Text(Fmt.day(block.start) + " " + Fmt.range(block.start, block.end))
                    .font(.appCallout)
            }

            if block.canReview && block.start < appState.now {
                ResponseControls(block: block) { dismiss() }
            } else {
                RecordedWorkDetails(block: block)
            }

            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 455)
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
                    .strikethrough(block.status == .skipped)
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
