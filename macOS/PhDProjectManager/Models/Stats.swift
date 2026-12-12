import Foundation
import SwiftData

// MARK: - Reporting periods

enum StatsPeriod: String, CaseIterable, Identifiable {
    case week
    case month

    var id: Self { self }

    var title: String {
        switch self {
        case .week: return L10n.text("week")
        case .month: return L10n.text("month")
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

/// Planned and recorded hours are allocated to the days they overlap.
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
    let standaloneTime: TimeInterval
    let sessionCount: Int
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
        let indexByDay = Dictionary(uniqueKeysWithValues: dayList.indices.map { (dayList[$0].day, $0) })
        @discardableResult
        func allocate(_ span: DateInterval?, to amount: WritableKeyPath<DayHours, TimeInterval>) -> TimeInterval {
            guard let span, let clip = span.intersection(with: interval), clip.duration > 0,
                  var index = indexByDay[calendar.startOfDay(for: clip.start)] else { return 0 }
            var cursor = clip.start
            while cursor < clip.end {
                let boundary = index + 1 < dayList.count ? dayList[index + 1].day : interval.end
                let end = min(clip.end, boundary)
                dayList[index][keyPath: amount] += end.timeIntervalSince(cursor)
                cursor = end
                index += 1
            }
            return clip.duration
        }

        var projects: [UUID: ProjectHours] = [:]
        var sessions = 0
        var standaloneTime: TimeInterval = 0
        for block in blocks {
            allocate(block.plannedInterval, to: \.planned)
            let actual = allocate(block.workInterval, to: \.actual)
            guard actual > 0 else { continue }
            sessions += 1
            if let project = block.task?.project {
                projects[project.uid, default: ProjectHours(id: project.uid, title: project.title, colorHex: project.colorHex)]
                    .actual += actual
            } else if block.isStandalone {
                standaloneTime += actual
            }
        }
        days = dayList
        plannedTime = dayList.reduce(0) { $0 + $1.planned }
        actualTime = dayList.reduce(0) { $0 + $1.actual }
        self.standaloneTime = standaloneTime
        sessionCount = sessions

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
        return L10n.text("Highlights\n\nChallenges\n\nPriorities for next \(p)\n")
    }

    /// A summary for insertion into a review note.
    static func summary(_ s: PeriodStats) -> String {
        var parts = [L10n.text("Completed: \(s.completed.count)")]
        if let rate = s.onTimeRate { parts.append(L10n.text("On-time rate: \(Int((rate * 100).rounded()))%")) }
        parts.append(L10n.text("Actual: \(Fmt.duration(s.actualTime)) (planned: \(Fmt.duration(s.plannedTime)))"))
        parts.append(L10n.text("Work sessions: \(s.sessionCount)"))
        if !s.lateCompleted.isEmpty { parts.append(L10n.text("Completed late: \(s.lateCompleted.count)")) }
        if !s.overdueOpen.isEmpty { parts.append(L10n.text("Overdue: \(s.overdueOpen.count)")) }
        let chinese = AppLanguage.current == .simplifiedChinese
        return "📊 " + parts.joined(separator: chinese ? "，" : ", ") + (chinese ? "。" : ".")
    }
}
