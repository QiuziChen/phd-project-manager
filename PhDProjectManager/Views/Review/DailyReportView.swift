import SwiftUI
import SwiftData

/// 每日汇报：一次性确认当天所有待确认的时间块，并回顾今日完成情况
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

    private var todayBlocks: [TimeBlock] {
        blocks.filter { cal.isDate($0.start, inSameDayAs: now) }
    }

    private var upcomingToday: [TimeBlock] {
        todayBlocks.filter { $0.status == .planned && $0.end > now && !($0.task?.isCompleted ?? true) }
    }

    private var completedToday: [TaskItem] {
        allTasks
            .filter { t in t.completedAt.map { cal.isDate($0, inSameDayAs: now) } ?? false }
            .sorted { ($0.completedAt ?? now) < ($1.completedAt ?? now) }
    }

    private var plannedToday: TimeInterval {
        todayBlocks.filter(\.countsAsPlanned).reduce(0) { $0 + $1.duration }
    }

    private var actualToday: TimeInterval {
        todayBlocks.reduce(0) { $0 + $1.actualDuration }
    }

    /// 周五到周日提示写周回顾
    private var isEndOfWeek: Bool {
        [6, 7, 1].contains(cal.component(.weekday, from: now))
    }

    private var onTimeCount: Int {
        completedToday.filter { ($0.delayDays(now: now) ?? 0) <= 0 }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("每日汇报")
                    .font(.title2.bold())
                Text(Fmt.fullDay(now))
                    .foregroundStyle(.secondary)
                HStack(spacing: 22) {
                    stat("完成任务", "\(completedToday.count)")
                    stat("按时", completedToday.isEmpty ? "—" : "\(onTimeCount)/\(completedToday.count)")
                    stat("计划用时", Fmt.duration(plannedToday))
                    stat("实际用时", Fmt.duration(actualToday))
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionCard(title: "待确认", count: awaiting.count, tint: .orange) {
                        if awaiting.isEmpty {
                            Label("全部确认完毕", systemImage: "checkmark.seal")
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

                    SectionCard(title: "今日完成", count: completedToday.count, tint: .green) {
                        if completedToday.isEmpty {
                            Text("今天还没有完成的任务。").foregroundStyle(.secondary)
                        } else {
                            ForEach(completedToday) { task in
                                HStack {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(task.displayTitle)
                                        Text(task.pathDescription).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("预计 \(Fmt.minutes(task.estimatedMinutes)) · 实际 \(Fmt.duration(task.actualDuration))")
                                            .font(.caption)
                                            .monospacedDigit()
                                        if let days = task.delayDays(now: now), days > 0 {
                                            Text("拖延 \(days) 天").font(.caption).foregroundStyle(.orange)
                                        } else {
                                            Text("按时").font(.caption).foregroundStyle(.green)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !upcomingToday.isEmpty {
                        SectionCard(title: "今日剩余安排", count: upcomingToday.count) {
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
                    Text("还有 \(awaiting.count) 个时间块未确认，可以稍后在「今日」里继续。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isEndOfWeek {
                    Button("写本周回顾") {
                        dismiss()
                        appState.selection = .stats
                    }
                }
                Button("完成汇报") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 600, height: 660)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}
