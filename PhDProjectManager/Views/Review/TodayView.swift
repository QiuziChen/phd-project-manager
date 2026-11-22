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
        blocks.filter { cal.isDate($0.start, inSameDayAs: now) }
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
                    SectionCard(title: "待确认", count: awaiting.count, tint: .orange) {
                        ForEach(awaiting) { block in
                            VStack(alignment: .leading, spacing: 8) {
                                BlockRow(block: block, now: now, showDay: !cal.isDate(block.start, inSameDayAs: now))
                                ResponseControls(block: block)
                            }
                            if block.persistentModelID != awaiting.last?.persistentModelID { Divider() }
                        }
                    }
                }

                SectionCard(title: "今日安排", count: todayBlocks.count) {
                    if todayBlocks.isEmpty {
                        Text("今天还没有安排。到「日历」里把任务拖到时间轴上吧。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(todayBlocks) { block in
                            HStack(spacing: 10) {
                                if let task = block.task {
                                    TaskCheckButton(task: task)
                                }
                                BlockRow(block: block, now: now)
                            }
                        }
                    }
                }

                SectionCard(title: "7 天内到期", count: dueSoon.count) {
                    if dueSoon.isEmpty {
                        Text("近期没有到期的任务。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(dueSoon) { task in
                            HStack(spacing: 10) {
                                TaskCheckButton(task: task)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.displayTitle).fontWeight(.medium)
                                    Text(task.pathDescription).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let due = task.plannedDue {
                                    Text(Fmt.dayTime(due))
                                        .font(.callout)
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
        .navigationTitle("今日")
        .toolbar {
            ToolbarItem {
                Button {
                    appState.showDailyReport = true
                } label: {
                    Label("每日汇报", systemImage: "list.clipboard")
                }
                .help("每日汇报（⇧⌘R）")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Fmt.fullDay(now))
                .font(.largeTitle.bold())
            HStack(spacing: 14) {
                Label("今日完成 \(completedToday.count) 项", systemImage: "checkmark.circle")
                Label("安排 \(todayBlocks.count) 个时间块", systemImage: "calendar")
                if !awaiting.isEmpty {
                    Label("\(awaiting.count) 个待确认", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    var count: Int? = nil
    var tint: Color = .secondary
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title).font(.headline)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.caption.bold())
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
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }
}
