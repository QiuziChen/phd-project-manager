import Foundation
import SwiftData

// MARK: - 统计周期

enum StatsPeriod: String, CaseIterable, Identifiable {
    case week
    case month

    var id: Self { self }

    var title: String {
        switch self {
        case .week: return "周"
        case .month: return "月"
        }
    }

    private var component: Calendar.Component {
        self == .week ? .weekOfYear : .month
    }

    /// 包含 date 的整周（周一开始）或整月
    func interval(containing date: Date, calendar: Calendar = .app) -> DateInterval {
        calendar.dateInterval(of: component, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 7 * 86400)
    }

    func shift(_ date: Date, by count: Int, calendar: Calendar = .app) -> Date {
        calendar.date(byAdding: component, value: count, to: date) ?? date
    }
}

// MARK: - 统计结果

struct DayHours: Identifiable {
    let day: Date
    var planned: TimeInterval = 0
    var actual: TimeInterval = 0
    var id: Date { day }
}

struct ProjectHours: Identifiable {
    let id: UUID
    let title: String
    let colorHex: String
    var actual: TimeInterval = 0
    var completedCount = 0
}

struct EstimateRow: Identifiable {
    let task: TaskItem
    let estimated: TimeInterval
    let actual: TimeInterval
    var id: UUID { task.uid }
    /// 实际 / 预计 - 1，正数为超出预计
    var deviation: Double { estimated > 0 ? actual / estimated - 1 : 0 }
}

/// 某个统计周期内的完成情况。时间块按开始时间归属到某一天。
@MainActor
struct PeriodStats {
    let interval: DateInterval
    let days: [DayHours]
    let completed: [TaskItem]
    /// 有计划完成时间、可以判断是否按时的已完成任务数
    let ratedCount: Int
    let onTimeCount: Int
    /// 本期完成但拖延的任务（按拖延天数降序）
    let lateCompleted: [TaskItem]
    let plannedTime: TimeInterval
    let actualTime: TimeInterval
    let extensionCount: Int
    let byProject: [ProjectHours]
    let estimates: [EstimateRow]
    /// 截至 now 仍未完成且已过计划完成时间的任务
    let overdueOpen: [TaskItem]
    /// 计划完成时间落在下一个周期内的未完成任务
    let upcoming: [TaskItem]

    var onTimeRate: Double? {
        ratedCount == 0 ? nil : Double(onTimeCount) / Double(ratedCount)
    }

    /// 拖延任务的平均拖延天数
    var averageDelayDays: Double? {
        let delays = lateCompleted.compactMap { $0.delayDays() }
        return delays.isEmpty ? nil : Double(delays.reduce(0, +)) / Double(delays.count)
    }

    /// 总体估时偏差：Σ实际 / Σ预计 - 1
    var estimateBias: Double? {
        let est = estimates.reduce(0) { $0 + $1.estimated }
        let act = estimates.reduce(0) { $0 + $1.actual }
        return est > 0 ? act / est - 1 : nil
    }

    func day(containing date: Date, calendar: Calendar = .app) -> DayHours? {
        days.first { calendar.isDate($0.day, inSameDayAs: date) }
    }

    init(tasks: [TaskItem], blocks: [TimeBlock], interval: DateInterval, next: DateInterval,
         now: Date = Date(), calendar: Calendar = .app) {
        self.interval = interval

        // 每日计划 / 实际用时
        var dayList: [DayHours] = []
        var cursor = calendar.startOfDay(for: interval.start)
        while cursor < interval.end {
            dayList.append(DayHours(day: cursor))
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? interval.end
        }
        let periodBlocks = blocks.filter { interval.contains($0.start) && $0.start < interval.end }
        var projects: [UUID: ProjectHours] = [:]
        for block in periodBlocks {
            if let i = dayList.firstIndex(where: { calendar.isDate($0.day, inSameDayAs: block.start) }) {
                if block.countsAsPlanned { dayList[i].planned += block.duration }
                dayList[i].actual += block.actualDuration
            }
            if let project = block.task?.project, block.actualDuration > 0 {
                projects[project.uid, default: ProjectHours(id: project.uid, title: project.title, colorHex: project.colorHex)]
                    .actual += block.actualDuration
            }
        }
        days = dayList
        plannedTime = dayList.reduce(0) { $0 + $1.planned }
        actualTime = dayList.reduce(0) { $0 + $1.actual }
        extensionCount = periodBlocks.filter { $0.isExtension }.count

        // 完成情况
        let done = tasks
            .filter { $0.completedAt.map { interval.contains($0) && $0 < interval.end } ?? false }
            .sorted { ($0.completedAt ?? now) < ($1.completedAt ?? now) }
        completed = done
        let rated = done.filter { $0.plannedDue != nil }
        ratedCount = rated.count
        onTimeCount = rated.filter { ($0.delayDays() ?? 0) <= 0 }.count
        lateCompleted = rated
            .filter { ($0.delayDays() ?? 0) > 0 }
            .sorted { ($0.delayDays() ?? 0) > ($1.delayDays() ?? 0) }

        for task in done {
            guard let project = task.project else { continue }
            projects[project.uid, default: ProjectHours(id: project.uid, title: project.title, colorHex: project.colorHex)]
                .completedCount += 1
        }
        byProject = projects.values.sorted { $0.actual == $1.actual ? $0.completedCount > $1.completedCount : $0.actual > $1.actual }

        estimates = done
            .filter { $0.actualDuration > 0 }
            .map { EstimateRow(task: $0, estimated: Double($0.estimatedMinutes) * 60, actual: $0.actualDuration) }
            .sorted { abs($0.deviation) > abs($1.deviation) }

        // 回顾：逾期与下期到期
        let open = tasks.filter { !$0.isCompleted }
        overdueOpen = open
            .filter { ($0.plannedDue ?? .distantFuture) < now }
            .sorted { ($0.plannedDue ?? now) < ($1.plannedDue ?? now) }
        upcoming = open
            .filter { $0.plannedDue.map { next.contains($0) && $0 < next.end } ?? false }
            .sorted { ($0.plannedDue ?? now) < ($1.plannedDue ?? now) }
    }
}

// MARK: - 回顾笔记读写

@MainActor
enum ReviewNoteStore {
    /// 某个周期的笔记（按周期开始时间落在区间内匹配，避免时区变化导致对不上）
    static func note(for period: StatsPeriod, in interval: DateInterval, context: ModelContext) -> ReviewNote? {
        let raw = period.rawValue
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<ReviewNote>(
            predicate: #Predicate { $0.periodRaw == raw && $0.periodStart >= start && $0.periodStart < end }
        )
        return try? context.fetch(descriptor).first
    }

    /// 保存笔记：没有则新建；内容清空则删除；内容未变则不动
    @discardableResult
    static func save(_ text: String, for period: StatsPeriod, in interval: DateInterval,
                     context: ModelContext, now: Date = Date()) -> ReviewNote? {
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let note = note(for: period, in: interval, context: context) {
            if isEmpty {
                context.delete(note)
                try? context.save()
                return nil
            }
            guard note.text != text else { return note }
            note.text = text
            note.updatedAt = now
            try? context.save()
            return note
        }
        guard !isEmpty else { return nil }
        let note = ReviewNote(periodRaw: period.rawValue, periodStart: interval.start, text: text)
        note.createdAt = now
        note.updatedAt = now
        context.insert(note)
        try? context.save()
        return note
    }

    /// 笔记模板
    static func template(for period: StatsPeriod) -> String {
        let p = period.title
        return "✅ 做得好的：\n\n⚠️ 遇到的问题：\n\n🎯 下\(p)重点：\n"
    }

    /// 本期数据摘要，插入到笔记里方便回看
    static func summary(_ s: PeriodStats) -> String {
        var parts = ["完成 \(s.completed.count) 项"]
        if let rate = s.onTimeRate { parts.append("按时完成率 \(Int((rate * 100).rounded()))%") }
        parts.append("实际用时 \(Fmt.duration(s.actualTime))（计划 \(Fmt.duration(s.plannedTime))）")
        if s.extensionCount > 0 { parts.append("延长 \(s.extensionCount) 次") }
        if !s.lateCompleted.isEmpty { parts.append("拖延完成 \(s.lateCompleted.count) 项") }
        if !s.overdueOpen.isEmpty { parts.append("逾期未完成 \(s.overdueOpen.count) 项") }
        return "📊 " + parts.joined(separator: "，") + "。"
    }
}
