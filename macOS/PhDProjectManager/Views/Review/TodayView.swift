import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(AppState.self) private var appState

    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw != "cancelled" }, sort: \TimeBlock.start)
    private var blocks: [TimeBlock]
    @Query(filter: #Predicate<TaskItem> { $0.completedAt == nil })
    private var openTasks: [TaskItem]
    @Query private var allTasks: [TaskItem]

    private let cal = Calendar.app
    private var now: Date { appState.now }

    private var awaiting: [TimeBlock] {
        blocks.filter { $0.isAwaiting(at: now) }.sorted { $0.end < $1.end }
    }

    private var todayBlocks: [TimeBlock] {
        blocks.filter { $0.overlaps(day: now) }
    }

    private var completedToday: [TaskItem] {
        allTasks.filter { t in t.completedAt.map { cal.isDate($0, inSameDayAs: now) } ?? false }
    }

    private var dueSoon: [TaskItem] {
        let limit = cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: now)) ?? now
        return openTasks
            .filter { ($0.plannedDue ?? .distantFuture) < limit }
            .sorted { ($0.plannedDue ?? .distantFuture) < ($1.plannedDue ?? .distantFuture) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if !awaiting.isEmpty {
                    SectionCard(title: "Awaiting review", count: awaiting.count, tint: .orange) {
                        ForEach(awaiting) { block in
                            VStack(alignment: .leading, spacing: 8) {
                                BlockRow(block: block, now: now, showDay: !cal.isDate(block.start, inSameDayAs: now))
                                ResponseControls(block: block)
                            }
                            if block.persistentModelID != awaiting.last?.persistentModelID { Divider() }
                        }
                    }
                }

                SectionCard(title: "Today's Schedule", count: todayBlocks.count) {
                    if todayBlocks.isEmpty {
                        Text("Nothing scheduled today. Select a time on the calendar to create an event.")
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(todayBlocks) { block in
                                AgendaRow(block: block, now: now)
                            }
                        }
                    }
                }

                SectionCard(title: "Due Within 7 Days", count: dueSoon.count) {
                    if dueSoon.isEmpty {
                        Text("No upcoming deadlines.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(dueSoon) { task in
                            HStack(spacing: 10) {
                                TaskCheckButton(task: task)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.scheduleTitle).fontWeight(.medium)
                                    Text(task.pathDescription).font(.appCallout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let due = task.plannedDue {
                                    Text(Fmt.dayTime(due))
                                        .font(.appCallout)
                                        .foregroundStyle(due < now ? Color.orange : Color.secondary)
                                }
                                TaskStateBadge(state: task.state(at: now))
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Today")
        .toolbar {
            ToolbarItem {
                Button {
                    appState.showDailyReport = true
                } label: {
                    Label("Daily Report", systemImage: "list.clipboard")
                }
                .help("Daily Report (⇧⌘R)")
            }
        }
    }

    private var scheduledToday: TimeInterval {
        guard let day = cal.dateInterval(of: .day, for: now) else { return 0 }
        return todayBlocks.reduce(0) { $0 + ($1.plannedInterval?.intersection(with: day)?.duration ?? 0) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Fmt.fullDay(now))
                .font(.appLargeTitle.bold())
            HStack(spacing: 8) {
                SummaryPill(symbol: "checkmark.circle.fill", text: "\(completedToday.count) completed", tint: .green)
                SummaryPill(symbol: "calendar", text: "\(todayBlocks.count) blocks", tint: .secondary)
                SummaryPill(symbol: "clock", text: "\(Fmt.duration(scheduledToday)) scheduled", tint: .secondary)
                if !awaiting.isEmpty {
                    SummaryPill(symbol: "exclamationmark.circle.fill", text: "\(awaiting.count) awaiting review", tint: .orange)
                }
            }
        }
    }
}

struct SectionCard<Content: View>: View {
    let title: LocalizedStringKey
    var count: Int? = nil
    var tint: Color = .secondary
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title).font(.appTitle3.weight(.semibold))
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.appCallout.bold())
                        .foregroundStyle(tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(tint.opacity(0.14), in: Capsule())
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                content
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Icon + text summary chip (status is never conveyed by color alone).
struct SummaryPill: View {
    let symbol: String
    let text: LocalizedStringKey
    var tint: Color = .secondary

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.appCallout.weight(.medium))
            .foregroundStyle(tint == .secondary ? Color.secondary : tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background((tint == .secondary ? Color.primary : tint).opacity(0.08), in: Capsule())
    }
}

/// One row of today's agenda: time column, project color, title, status; the running block is highlighted.
private struct AgendaRow: View {
    let block: TimeBlock
    let now: Date
    @Environment(AppState.self) private var appState

    var body: some View {
        let running = block.isRunning(at: now)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.time(block.start)).font(.appBody.weight(.semibold).monospacedDigit())
                Text(Fmt.time(block.end)).font(.appCallout.monospacedDigit()).foregroundStyle(.secondary)
            }
            .frame(width: 52, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2)
                .fill(Palette.color(block.colorHex))
                .frame(width: 4, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.displayTitle)
                    .font(.appBody.weight(.medium))
                    .strikethrough(block.status == .skipped)
                    .foregroundStyle(block.status == .skipped ? .secondary : .primary)
                if let path = block.task?.pathDescription, !path.isEmpty {
                    Text(path).font(.appCallout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            BlockStatusLabel(block: block, now: now)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(running ? Color.accentColor.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { appState.confirmingBlock = block }
    }
}
