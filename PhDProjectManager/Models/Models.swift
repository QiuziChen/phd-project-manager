import Foundation
import SwiftData

// MARK: - Projects

@Model
final class Project {
    var abbreviation: String = ""
    var uid: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var deadline: Date?
    var colorHex: String = "#5B8DEF"
    var sortIndex: Int = 0
    var createdAt: Date = Date()
    var isArchived: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \Milestone.project)
    var milestones: [Milestone] = []

    init(title: String, abbreviation: String = "", colorHex: String, sortIndex: Int) {
        self.abbreviation = abbreviation.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = title
        self.colorHex = colorHex
        self.sortIndex = sortIndex
    }

    var sortedMilestones: [Milestone] {
        milestones.sorted { $0.sortIndex < $1.sortIndex }
    }

    var allTasks: [TaskItem] {
        sortedMilestones.flatMap { $0.sortedTasks }
    }

    var completedTaskCount: Int {
        allTasks.filter { $0.isCompleted }.count
    }

    var progress: Double {
        let total = allTasks.count
        return total == 0 ? 0 : Double(completedTaskCount) / Double(total)
    }

    /// The earliest unfinished milestone with a deadline.
    var nextMilestone: Milestone? {
        sortedMilestones
            .filter { $0.deadline != nil && !$0.isFinished }
            .min { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
    }
}

// MARK: - Milestones

@Model
final class Milestone {
    var uid: UUID = UUID()
    var title: String = ""
    var deadline: Date?
    var sortIndex: Int = 0
    var project: Project?

    @Relationship(deleteRule: .cascade, inverse: \TaskItem.milestone)
    var tasks: [TaskItem] = []

    init(title: String, sortIndex: Int) {
        self.title = title
        self.sortIndex = sortIndex
    }

    var sortedTasks: [TaskItem] {
        tasks.sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Place an existing or newly inserted task at a gap in this milestone.
    func place(_ task: TaskItem, before next: TaskItem? = nil) {
        guard task != next else { return }
        var ordered = sortedTasks.filter { $0 != task }
        let index = next.flatMap { ordered.firstIndex(of: $0) } ?? ordered.endIndex
        ordered.insert(task, at: index)
        task.milestone = self
        for (index, item) in ordered.enumerated() where item.sortIndex != index {
            item.sortIndex = index
        }
    }

    var completedTaskCount: Int {
        tasks.filter { $0.isCompleted }.count
    }

    var progress: Double {
        tasks.isEmpty ? 0 : Double(completedTaskCount) / Double(tasks.count)
    }

    /// True when a nonempty milestone has no unfinished tasks.
    var isFinished: Bool { !tasks.isEmpty && completedTaskCount == tasks.count }
}

// MARK: - Tasks

enum TaskState {
    case unscheduled   // No planned blocks.
    case scheduled     // Has planned blocks.
    case awaiting      // An ended block is awaiting review.
    case completed     // The task is complete.
}

@Model
final class TaskItem {
    var uid: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var estimatedMinutes: Int = 60
    /// An explicit deadline overrides the latest end of an original block.
    var manualDue: Date?
    /// Actual completion time.
    var completedAt: Date?
    var createdAt: Date = Date()
    var sortIndex: Int = 0
    var milestone: Milestone?

    @Relationship(deleteRule: .cascade, inverse: \TimeBlock.task)
    var blocks: [TimeBlock] = []

    init(title: String, sortIndex: Int, estimatedMinutes: Int = 60) {
        self.title = title
        self.sortIndex = sortIndex
        self.estimatedMinutes = estimatedMinutes
    }

    var isCompleted: Bool { completedAt != nil }

    var project: Project? { milestone?.project }

    var displayTitle: String { title.isEmpty ? "Untitled task" : title }

    var scheduleTitle: String {
        guard let project else { return displayTitle }
        let abbreviation = project.abbreviation.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = abbreviation.isEmpty ? project.title : abbreviation
        return prefix.isEmpty ? displayTitle : "\(prefix) · \(displayTitle)"
    }

    var pathDescription: String {
        [project?.title, milestone?.title]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " › ")
    }

    var colorHex: String { project?.colorHex ?? Palette.neutral }

    /// Calendar blocks in start order, excluding cancellations.
    var visibleBlocks: [TimeBlock] {
        blocks.filter { $0.status != .cancelled }.sorted { $0.start < $1.start }
    }

    /// Planned completion time.
    var plannedDue: Date? {
        if let manualDue { return manualDue }
        return blocks.filter { !$0.isExtension }.map { $0.end }.max()
    }

    /// Minutes allocated to original, uncancelled blocks.
    var plannedMinutes: Int {
        let seconds = blocks
            .filter(\.countsAsPlanned)
            .reduce(0.0) { $0 + $1.duration }
        return Int(seconds / 60)
    }

    /// Suggested duration for a new calendar block.
    var suggestedBlockMinutes: Int {
        let remaining = estimatedMinutes - plannedMinutes
        let raw = remaining >= 15 ? remaining : estimatedMinutes
        return max(15, Int((Double(raw) / 15).rounded()) * 15)
    }

    /// Confirmed time, capped at the completion date for completed blocks.
    var actualDuration: TimeInterval {
        blocks.reduce(0) { $0 + $1.actualDuration }
    }

    func state(at now: Date = Date()) -> TaskState {
        if isCompleted { return .completed }
        if blocks.contains(where: { $0.status == .planned && $0.end <= now }) { return .awaiting }
        if blocks.contains(where: { $0.status == .planned }) { return .scheduled }
        return .unscheduled
    }

    /// Calendar days from the due date to completion or today.
    func delayDays(now: Date = Date()) -> Int? {
        guard let due = plannedDue else { return nil }
        let cal = Calendar.app
        let ref = completedAt ?? now
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: due), to: cal.startOfDay(for: ref)).day ?? 0
        if completedAt == nil && ref <= due { return nil }
        return days
    }
}

// MARK: - Time blocks

enum BlockStatus: String, Codable {
    case planned     // Scheduled, running, or awaiting a response.
    case completed   // Completion was confirmed for this block.
    case extended    // An extension block was created.
    case cancelled   // Future block cancelled after early completion.
}

@Model
final class TimeBlock {
    var uid: UUID = UUID()
    var start: Date = Date()
    var end: Date = Date()
    var statusRaw: String = BlockStatus.planned.rawValue
    /// True for a block created by an extension.
    var isExtension: Bool = false
    var respondedAt: Date?
    var task: TaskItem?

    init(start: Date, end: Date, isExtension: Bool = false) {
        self.start = start
        self.end = end
        self.isExtension = isExtension
    }

    var status: BlockStatus {
        get { BlockStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }

    var displayTitle: String { task?.scheduleTitle ?? "Deleted task" }

    var duration: TimeInterval { end.timeIntervalSince(start) }

    /// Original, uncancelled blocks contribute to planned time.
    var countsAsPlanned: Bool { !isExtension && status != .cancelled }

    /// Extended blocks count in full. Completed blocks end at task completion.
    var actualDuration: TimeInterval {
        switch status {
        case .cancelled, .planned:
            return 0
        case .extended:
            return duration
        case .completed:
            let stop = min(end, task?.completedAt ?? end)
            return max(0, stop.timeIntervalSince(start))
        }
    }

    var colorHex: String { task?.colorHex ?? Palette.neutral }

    func isAwaiting(at now: Date = Date()) -> Bool {
        guard let task, !task.isCompleted else { return false }
        return status == .planned && end <= now
    }

    func overlaps(day: Date, calendar: Calendar = .app) -> Bool {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return false }
        return start < interval.end && end > interval.start
    }

    func isRunning(at now: Date = Date()) -> Bool {
        status == .planned && start <= now && now < end
    }

    var isEditable: Bool {
        status == .planned && !(task?.isCompleted ?? true)
    }
}

// MARK: - Review notes

/// One note per week or month.
@Model
final class ReviewNote {
    var uid: UUID = UUID()
    /// The raw StatsPeriod value.
    var periodRaw: String = "week"
    /// Start of the reporting period.
    var periodStart: Date = Date()
    var text: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(periodRaw: String, periodStart: Date, text: String) {
        self.periodRaw = periodRaw
        self.periodStart = periodStart
        self.text = text
    }
}
