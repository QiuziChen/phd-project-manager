import SwiftUI
import SwiftData

/// Review pending blocks and today's completions.
struct DailyReportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw != "cancelled" }, sort: \TimeBlock.start)
    private var blocks: [TimeBlock]
    @Query private var allTasks: [TaskItem]

    private let cal = Calendar.app
    private var now: Date { appState.now }

    private var awaiting: [TimeBlock] {
        blocks.filter { $0.isAwaiting(at: now) }.sorted { $0.end < $1.end }
    }

    private var upcomingToday: [TimeBlock] {
        blocks.filter { $0.isEditable && $0.end > now && $0.overlaps(day: now, calendar: cal) }
    }

    private var completedToday: [TaskItem] {
        allTasks
            .filter { t in t.completedAt.map { cal.isDate($0, inSameDayAs: now) } ?? false }
            .sorted { ($0.completedAt ?? now) < ($1.completedAt ?? now) }
    }

    private func durationToday(_ key: KeyPath<TimeBlock, DateInterval?>) -> TimeInterval {
        guard let day = cal.dateInterval(of: .day, for: now) else { return 0 }
        return blocks.reduce(0) { $0 + ($1[keyPath: key]?.intersection(with: day)?.duration ?? 0) }
    }

    /// Offer a weekly review from Friday through Sunday.
    private var isEndOfWeek: Bool {
        [6, 7, 1].contains(cal.component(.weekday, from: now))
    }

    private var onTimeSummary: String {
        let delays = completedToday.compactMap { $0.delayDays(now: now) }
        return delays.isEmpty ? "—" : "\(delays.filter { $0 <= 0 }.count)/\(delays.count)"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Daily Report")
                    .font(.appTitle2.bold())
                Text(Fmt.fullDay(now))
                    .foregroundStyle(.secondary)
                HStack(spacing: 22) {
                    stat("Tasks completed", "\(completedToday.count)")
                    stat("On time", onTimeSummary)
                    stat("Planned time", Fmt.duration(durationToday(\.plannedInterval)))
                    stat("Actual time", Fmt.duration(durationToday(\.workInterval)))
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionCard(title: "Awaiting review", count: awaiting.count, tint: .orange) {
                        if awaiting.isEmpty {
                            Label("All blocks reviewed", systemImage: "checkmark.seal")
                                .foregroundStyle(.green)
                        } else {
                            ForEach(awaiting) { block in
                                VStack(alignment: .leading, spacing: 8) {
                                    BlockRow(block: block, now: now, showDay: !cal.isDate(block.start, inSameDayAs: now))
                                    ResponseControls(block: block)
                                }
                                if block.persistentModelID != awaiting.last?.persistentModelID { Divider() }
                            }
                        }
                    }

                    SectionCard(title: "Completed Today", count: completedToday.count, tint: .green) {
                        if completedToday.isEmpty {
                            Text("No tasks completed today.").foregroundStyle(.secondary)
                        } else {
                            ForEach(completedToday) { task in
                                HStack {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(task.displayTitle)
                                        Text(task.pathDescription).font(.appCallout).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("Estimated \(Fmt.minutes(task.estimatedMinutes)) · Actual \(Fmt.duration(task.actualDuration))")
                                            .font(.appCallout)
                                            .monospacedDigit()
                                        if let days = task.delayDays(now: now) {
                                            Text(days > 0 ? L10n.text("\(days) days late") : L10n.text("On time"))
                                                .font(.appCallout)
                                                .foregroundStyle(days > 0 ? Color.orange : .green)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !upcomingToday.isEmpty {
                        SectionCard(title: "Remaining Today", count: upcomingToday.count) {
                            ForEach(upcomingToday) { block in
                                BlockRow(block: block, now: now)
                            }
                        }
                    }
                }
                .padding(20)
            }

            Divider()
            HStack {
                if !awaiting.isEmpty {
                    Text("Blocks awaiting review: \(awaiting.count). You can review them later in Today.")
                        .font(.appCallout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isEndOfWeek {
                    Button("Write Weekly Review") {
                        dismiss()
                        appState.selection = .stats
                    }
                }
                Button("Finish Report") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 600, height: 660)
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.appTitle3.bold()).monospacedDigit()
            Text(title).font(.appCallout).foregroundStyle(.secondary)
        }
    }
}
