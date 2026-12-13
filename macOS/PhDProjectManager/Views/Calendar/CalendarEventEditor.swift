import SwiftUI
import SwiftData

/// The selected quarter-hour cells within a single calendar day.
struct EventGridSelection: Equatable {
    let dayIndex: Int
    let startMinute: Int
    let endMinute: Int

    init?(start: CGPoint, end: CGPoint, timeColumn: CGFloat, dayWidth: CGFloat, hourHeight: CGFloat) {
        guard dayWidth > 0, hourHeight > 0, start.x >= timeColumn, start.x < timeColumn + 7 * dayWidth,
              start.y >= 0, start.y < 24 * hourHeight else { return nil }
        dayIndex = Int((start.x - timeColumn) / dayWidth)
        let first = min(1425, Int((start.y / hourHeight * 4).rounded(.down)) * 15)
        let last = min(1440, max(0, Int((end.y / hourHeight * 4).rounded()) * 15))
        startMinute = min(first, last)
        endMinute = max(startMinute + 15, max(first, last))
    }

    func dates(inWeek week: Date, calendar: Calendar = .app) -> DateInterval? {
        guard let day = calendar.date(byAdding: .day, value: dayIndex, to: calendar.startOfDay(for: week)) else { return nil }
        func time(at minutes: Int) -> Date? {
            if minutes == 1440 { return calendar.date(byAdding: .day, value: 1, to: day) }
            return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
        }
        guard let start = time(at: startMinute), let end = time(at: endMinute), start < end else { return nil }
        return DateInterval(start: start, end: end)
    }
}

struct CalendarEventDraft: Identifiable {
    static let defaultDuration: TimeInterval = 3600
    let id = UUID()
    let start: Date
    let end: Date
    var block: TimeBlock?
    var initialTask: TaskItem?
}

extension CalendarEventDraft {
    init(on day: Date, defaultHour: Int, now: Date, task: TaskItem? = nil) {
        let cal = Calendar.app
        let start: Date
        if cal.isDate(day, inSameDayAs: now), let bounds = cal.dateInterval(of: .day, for: day) {
            // Rounding up after 23:45 must not move a new event to tomorrow.
            start = min(now.roundedUp(toMinutes: 15), bounds.end.addingTimeInterval(-900))
        } else {
            start = cal.date(bySettingHour: defaultHour, minute: 0, second: 0, of: day) ?? day
        }
        self.init(start: start, end: start.addingTimeInterval(Self.defaultDuration), initialTask: task)
    }
}

struct CalendarEventEditor: View {
    let draft: CalendarEventDraft
    let onSave: (Date) -> Void
    @Query(sort: \Project.sortIndex) private var projects: [Project]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date
    @State private var selectedID: UUID?
    @State private var title: String
    @State private var saveFailed = false

    init(draft: CalendarEventDraft, onSave: @escaping (Date) -> Void) {
        self.draft = draft
        self.onSave = onSave
        _start = State(initialValue: draft.start)
        _end = State(initialValue: draft.end)
        _selectedID = State(initialValue: (draft.block?.task ?? draft.initialTask)?.uid)
        _title = State(initialValue: draft.block?.standaloneTitle ?? draft.block?.task?.displayTitle ?? "")
    }

    private var taskGroups: [(project: Project, tasks: [TaskItem])] {
        projects.compactMap { project in
            let tasks = project.allTasks.filter { task in
                !task.isCompleted && (!project.isArchived || task.uid == draft.block?.task?.uid)
            }
            return tasks.isEmpty ? nil : (project, tasks)
        }
    }

    var body: some View {
        let groups = taskGroups
        let selectedTask = groups.lazy.flatMap(\.tasks).first { $0.uid == selectedID }
        let hasTitle = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canSave = end > start && (selectedID == nil ? hasTitle : selectedTask != nil)
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.block == nil ? L10n.text("New Event") : L10n.text("Edit Event")).font(.appTitle2.bold())
            Form {
                if selectedID == nil {
                    TextField("Title", text: $title, prompt: Text("Event title"))
                }
                DatePicker("Start", selection: $start)
                DatePicker("End", selection: $end)
                if end > start {
                    LabeledContent("Event duration", value: Fmt.duration(end.timeIntervalSince(start)))
                } else {
                    Text("End must be after start.").foregroundStyle(.red)
                }
                Picker("Task", selection: $selectedID) {
                    Text("No task").tag(nil as UUID?)
                    ForEach(groups, id: \.project.uid) { group in
                        Section(group.project.title) {
                            ForEach(group.tasks) { task in
                                Text([task.milestone?.title, task.displayTitle].compactMap { $0 }.joined(separator: " › "))
                                    .tag(Optional(task.uid))
                            }
                        }
                    }
                }
                .pickerStyle(.menu)
                .disabled(groups.isEmpty && selectedID == nil)
            }
            if saveFailed {
                Text("Check the event title, task and dates before saving.")
                    .font(.appCallout).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(draft.block == nil ? L10n.text("Create Event") : L10n.text("Save Changes")) {
                    guard canSave else { return }
                    let saved: Bool
                    if let block = draft.block {
                        saved = Scheduler.reschedule(block, task: selectedTask, title: title, start: start, end: end)
                    } else {
                        saved = Scheduler.schedule(selectedTask, title: title, start: start, end: end, in: context) != nil
                    }
                    if saved {
                        Scheduler.commit(context)
                        onSave(start)
                        dismiss()
                    } else {
                        saveFailed = true
                    }
                }
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 455)
    }
}
