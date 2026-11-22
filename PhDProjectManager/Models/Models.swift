import Foundation
import SwiftData

// MARK: - 项目

@Model
final class Project {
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

    init(title: String, colorHex: String, sortIndex: Int) {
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

    /// 最近的未完成且设了截止日期的里程碑
    var nextMilestone: Milestone? {
        sortedMilestones
            .filter { $0.deadline != nil && !$0.isFinished }
            .min { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
    }
}

// MARK: - 里程碑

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

    var completedTaskCount: Int {
        tasks.filter { $0.isCompleted }.count
    }

    var progress: Double {
        tasks.isEmpty ? 0 : Double(completedTaskCount) / Double(tasks.count)
    }

    /// 有任务且全部完成
    var isFinished: Bool { !tasks.isEmpty && completedTaskCount == tasks.count }
}

// MARK: - 子任务

enum TaskState {
    case unscheduled   // 未排期
    case scheduled     // 已排期
    case awaiting      // 有时间块已结束但未确认
    case completed     // 已完成
}

@Model
final class TaskItem {
    var uid: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var estimatedMinutes: Int = 60
    /// 用户手动设定的计划完成时间；为空时取原计划时间块（非延长块）的最晚结束时间
    var manualDue: Date?
    /// 实际完成时间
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

    var displayTitle: String { title.isEmpty ? "未命名任务" : title }

    var pathDescription: String {
        [project?.title, milestone?.title]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " › ")
    }

    var colorHex: String { project?.colorHex ?? Palette.neutral }

    /// 日历上可见的时间块（不含已取消）
    var visibleBlocks: [TimeBlock] {
        blocks.filter { $0.status != .cancelled }.sorted { $0.start < $1.start }
    }

    /// 计划完成时间
    var plannedDue: Date? {
        if let manualDue { return manualDue }
        return blocks.filter { !$0.isExtension }.map { $0.end }.max()
    }

    /// 原计划已安排的分钟数（不含延长块、不含已取消）
    var plannedMinutes: Int {
        let seconds = blocks
            .filter(\.countsAsPlanned)
            .reduce(0.0) { $0 + $1.duration }
        return Int(seconds / 60)
    }

    /// 拖到日历上时建议的时间块长度
    var suggestedBlockMinutes: Int {
        let remaining = estimatedMinutes - plannedMinutes
        let raw = remaining >= 15 ? remaining : estimatedMinutes
        return max(15, Int((Double(raw) / 15).rounded()) * 15)
    }

    /// 实际用时 = 所有已确认时间块之和（完成块截止到完成时刻）
    var actualDuration: TimeInterval {
        blocks.reduce(0) { $0 + $1.actualDuration }
    }

    func state(at now: Date = Date()) -> TaskState {
        if isCompleted { return .completed }
        if blocks.contains(where: { $0.status == .planned && $0.end <= now }) { return .awaiting }
        if blocks.contains(where: { $0.status == .planned }) { return .scheduled }
        return .unscheduled
    }

    /// 拖延天数：实际完成日 - 计划完成日（按自然日计）；未完成则相对于今天
    func delayDays(now: Date = Date()) -> Int? {
        guard let due = plannedDue else { return nil }
        let cal = Calendar.app
        let ref = completedAt ?? now
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: due), to: cal.startOfDay(for: ref)).day ?? 0
        if completedAt == nil && ref <= due { return nil }
        return days
    }
}

// MARK: - 时间块

enum BlockStatus: String, Codable {
    case planned     // 已排期 / 进行中 / 待确认（结束后未响应）
    case completed   // 在该时间块确认完成
    case extended    // 该时间块结束时选择了延长（已生成新的时间块）
    case cancelled   // 任务提前完成后，未开始的时间块
}

@Model
final class TimeBlock {
    var uid: UUID = UUID()
    var start: Date = Date()
    var end: Date = Date()
    var statusRaw: String = BlockStatus.planned.rawValue
    /// 是否为"延长"产生的时间块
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

    var duration: TimeInterval { end.timeIntervalSince(start) }

    /// 是否计入"计划用时"：原计划块（非延长块）且未取消
    var countsAsPlanned: Bool { !isExtension && status != .cancelled }

    /// 计入"实际用时"的时长：已延长的块算全长，完成块截止到任务完成时刻，其余为 0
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

    func isRunning(at now: Date = Date()) -> Bool {
        status == .planned && start <= now && now < end
    }

    var isEditable: Bool {
        status == .planned && !(task?.isCompleted ?? true)
    }
}

// MARK: - 回顾笔记

/// 每周 / 每月一条的回顾笔记
@Model
final class ReviewNote {
    var uid: UUID = UUID()
    /// StatsPeriod 的 rawValue
    var periodRaw: String = "week"
    /// 所属周期的开始时间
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
