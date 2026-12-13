import Foundation
import SwiftData

@MainActor
enum Scheduler {

    @discardableResult
    static func schedule(_ task: TaskItem?, title: String = "", start: Date, end: Date, in context: ModelContext) -> TimeBlock? {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard end > start, canAssign(task, title: name) else { return nil }
        let block = TimeBlock(start: start, end: end)
        context.insert(block)
        block.task = task
        block.standaloneTitle = task == nil ? name : nil
        return block
    }

    /// Update a pending event from the calendar editor.
    @discardableResult
    static func reschedule(_ block: TimeBlock, task: TaskItem?, title: String = "", start: Date, end: Date) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard block.isEditable, end > start, canAssign(task, title: name) else { return false }
        NotificationService.shared.clearDelivered(for: block)
        block.task = task
        block.standaloneTitle = task == nil ? name : nil
        block.start = start
        block.end = end
        return true
    }

    private static func canAssign(_ task: TaskItem?, title: String) -> Bool {
        if let task { return !task.isCompleted }
        return !title.isEmpty
    }

    @discardableResult
    static func recordWork(_ block: TimeBlock, actualStart: Date, actualEnd: Date,
                           note: String = "", completeTask: Bool = false, in context: ModelContext) -> Bool {
        let now = Date()
        guard block.canReview, block.start < now, !completeTask || block.task != nil,
              actualEnd > actualStart, actualEnd <= now else { return false }
        block.actualStart = actualStart
        block.actualEnd = actualEnd
        block.progressNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        block.status = .completed
        block.respondedAt = now
        NotificationService.shared.clearDelivered(for: block)
        if completeTask, let task = block.task { finish(task, at: actualEnd, now: now) }
        return true
    }

    static func skip(_ block: TimeBlock) {
        let now = Date()
        guard block.canReview, block.start < now else { return }
        block.status = .skipped
        block.respondedAt = now
        NotificationService.shared.clearDelivered(for: block)
    }

    static func complete(_ task: TaskItem, in context: ModelContext) {
        let now = Date()
        finish(task, at: now, now: now)
    }

    private static func finish(_ task: TaskItem, at completion: Date, now: Date) {
        guard !task.isCompleted else { return }
        preserveLegacyWork(for: task)
        task.completedAt = completion
        for block in task.blocks where block.status == .planned && block.start >= now {
            block.status = .cancelled
            NotificationService.shared.clearDelivered(for: block)
        }
    }

    static func uncomplete(_ task: TaskItem) {
        guard task.isCompleted else { return }
        preserveLegacyWork(for: task)
        task.completedAt = nil
        let now = Date()
        for block in task.blocks where block.status == .cancelled && block.start >= now {
            block.status = .planned
        }
    }

    /// Freeze the old implicit end before changing the completion date used to derive it.
    private static func preserveLegacyWork(for task: TaskItem) {
        for block in task.blocks where block.status == .completed && block.actualEnd == nil {
            block.actualStart = block.start
            block.actualEnd = min(block.end, task.completedAt ?? block.end)
        }
    }

    static func move(_ block: TimeBlock, days: Int, minutes: Int) {
        guard block.isEditable else { return }
        let cal = Calendar.app
        let length = block.duration
        let shiftedDay = cal.date(byAdding: .day, value: days, to: block.start) ?? block.start
        let newStart = shiftedDay.addingTimeInterval(Double(minutes) * 60)
        block.start = newStart
        block.end = newStart.addingTimeInterval(length)
    }

    static func resize(_ block: TimeBlock, deltaMinutes: Int) {
        guard block.isEditable else { return }
        let newEnd = block.end.addingTimeInterval(Double(deltaMinutes) * 60)
        if newEnd.timeIntervalSince(block.start) >= 60 {
            block.end = newEnd
        }
    }

    static func updateEstimate(_ task: TaskItem, minutes: Int) {
        task.estimatedMinutes = minutes
    }

    static func unschedule(_ block: TimeBlock, in context: ModelContext) {
        guard block.isEditable else { return }
        NotificationService.shared.clearDelivered(for: block)
        block.task = nil
        context.delete(block)
    }

    /// Save changes and reschedule reminders.
    static func commit(_ context: ModelContext) {
        try? context.save()
        NotificationService.shared.scheduleResync()
        NotificationService.shared.tick()
    }
}
