import Foundation
import SwiftData

// MARK: - Reporting periods

enum StatsPeriod: String, CaseIterable, Identifiable {
    case week
    case month

    var id: Self { self }

    var title: String {
        switch self {
        case .week: return "week"
        case .month: return "month"
        }
    }

    private var component: Calendar.Component {
        self == .week ? .weekOfYear : .month
    }

    /// The Monday-based week or month containing the date.
    func interval(containing date: Date, calendar: Calendar = .app) -> DateInterval {
        calendar.dateInterval(of: component, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 7 * 86400)
    }

    func shift(_ date: Date, by count: Int, calendar: Calendar = .app) -> Date {
        calendar.date(byAdding: component, value: count, to: date) ?? date
    }
}

// MARK: - Statistics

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
    /// Actual divided by estimated time, minus one.
    var deviation: Double { estimated > 0 ? actual / estimated - 1 : 0 }
}

/// Period statistics assign each block to its start date.
@MainActor
struct PeriodStats {
    let interval: DateInterval
    let days: [DayHours]
    let completed: [TaskItem]
    /// Completed tasks with a planned due date.
    let ratedCount: Int
    let onTimeCount: Int
    /// Late completions in descending order of delay.
    let lateCompleted: [TaskItem]
    let plannedTime: TimeInterval
    let actualTime: TimeInterval
    let extensionCount: Int
    let byProject: [ProjectHours]
    let estimates: [EstimateRow]
    /// Open tasks past their planned due date.
    let overdueOpen: [TaskItem]
    /// Open tasks due in the following period.
    let upcoming: [TaskItem]

    var onTimeRate: Double? {
        ratedCount == 0 ? nil : Double(onTimeCount) / Double(ratedCount)
    }

    /// Mean delay among late tasks.
    var averageDelayDays: Double? {
        let delays = lateCompleted.compactMap { $0.delayDays() }
        return delays.isEmpty ? nil : Double(delays.reduce(0, +)) / Double(delays.count)
    }

    /// Aggregate bias equals total actual time divided by total estimated time, minus one.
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

        // Planned and actual time by day.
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

        // Completions.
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

        // Overdue and upcoming tasks.
        let open = tasks.filter { !$0.isCompleted }
        overdueOpen = open
            .filter { ($0.plannedDue ?? .distantFuture) < now }
            .sorted { ($0.plannedDue ?? now) < ($1.plannedDue ?? now) }
        upcoming = open
            .filter { $0.plannedDue.map { next.contains($0) && $0 < next.end } ?? false }
            .sorted { ($0.plannedDue ?? now) < ($1.plannedDue ?? now) }
    }
}

// MARK: - Review note persistence

@MainActor
enum ReviewNoteStore {
    /// Match period starts within the interval to tolerate time-zone changes.
    static func note(for period: StatsPeriod, in interval: DateInterval, context: ModelContext) -> ReviewNote? {
        let raw = period.rawValue
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<ReviewNote>(
            predicate: #Predicate { $0.periodRaw == raw && $0.periodStart >= start && $0.periodStart < end }
        )
        return try? context.fetch(descriptor).first
    }

    /// Insert new notes, delete empty notes, and skip unchanged notes.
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

    /// Review template.
    static func template(for period: StatsPeriod) -> String {
        let p = period.title
        return "Highlights\n\nChallenges\n\nPriorities for next \(p)\n"
    }

    /// A summary for insertion into a review note.
    static func summary(_ s: PeriodStats) -> String {
        var parts = ["Completed: \(s.completed.count)"]
        if let rate = s.onTimeRate { parts.append("On-time rate: \(Int((rate * 100).rounded()))%") }
        parts.append("Actual: \(Fmt.duration(s.actualTime)) (planned: \(Fmt.duration(s.plannedTime)))")
        if s.extensionCount > 0 { parts.append("Extensions: \(s.extensionCount)") }
        if !s.lateCompleted.isEmpty { parts.append("Completed late: \(s.lateCompleted.count)") }
        if !s.overdueOpen.isEmpty { parts.append("Overdue: \(s.overdueOpen.count)") }
        return "📊 " + parts.joined(separator: ", ") + "."
    }
}
