import Foundation
import SwiftData

enum ExtendPreset {
    case minutes(Int)
    case tomorrowSameTime
    case custom(start: Date, minutes: Int)
}

/// Scheduling, completion, and extension operations.
@MainActor
enum Scheduler {

    @discardableResult
    static func schedule(_ task: TaskItem, start: Date, minutes: Int, in context: ModelContext) -> TimeBlock {
        let length = Double(max(15, minutes)) * 60
        let block = TimeBlock(start: start, end: start.addingTimeInterval(length))
        context.insert(block)
        block.task = task
        return block
    }

    /// Mark a task complete.
    /// A response records the earlier of the current time and the block's end.
    /// Direct completion records the current time.
    static func complete(_ task: TaskItem, respondingTo block: TimeBlock? = nil, in context: ModelContext) {
        let now = Date()
        let completedAt = block.map { min(now, $0.end) } ?? now
        task.completedAt = completedAt
        for b in task.blocks where b.status == .planned {
            if b.start >= completedAt {
                b.status = .cancelled
            } else {
                b.status = .completed
                b.respondedAt = now
            }
        }
        NotificationService.shared.clearDelivered(for: task)
    }

    /// Restore confirmed blocks and future blocks cancelled by early completion.
    static func uncomplete(_ task: TaskItem) {
        task.completedAt = nil
        for b in task.blocks where b.status == .completed || b.status == .cancelled {
            b.status = .planned
            b.respondedAt = nil
        }
    }

    /// Mark the block extended and schedule its successor.
    @discardableResult
    static func extend(_ block: TimeBlock, preset: ExtendPreset, in context: ModelContext) -> TimeBlock? {
        guard let task = block.task else { return nil }
        let now = Date()
        let cal = Calendar.app
        let start: Date
        let end: Date
        switch preset {
        case .minutes(let m):
            start = max(block.end, now.roundedUp(toMinutes: 5))
            end = start.addingTimeInterval(Double(m) * 60)
        case .tomorrowSameTime:
            start = cal.date(byAdding: .day, value: 1, to: block.start) ?? block.start.addingTimeInterval(86400)
            end = start.addingTimeInterval(block.duration)
        case .custom(let s, let m):
            start = s
            end = s.addingTimeInterval(Double(max(15, m)) * 60)
        }
        block.status = .extended
        block.respondedAt = now

        let newBlock = TimeBlock(start: start, end: end, isExtension: true)
        context.insert(newBlock)
        newBlock.task = task
        NotificationService.shared.clearDelivered(for: block)
        return newBlock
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
        if newEnd.timeIntervalSince(block.start) >= 15 * 60 {
            block.end = newEnd
        }
    }

    /// Keep start times and confirmed history when the project's estimate changes.
    static func updateEstimate(_ task: TaskItem, minutes: Int) {
        guard minutes != task.estimatedMinutes else { return }
        task.estimatedMinutes = minutes
        var remaining = Double(minutes) * 60
        let originals = task.blocks.filter(\.countsAsPlanned)
        for block in originals { remaining -= block.duration }
        let editable = originals.filter(\.isEditable).sorted {
            $0.start == $1.start ? $0.uid.uuidString > $1.uid.uuidString : $0.start > $1.start
        }
        // Apply the difference to the latest slots first. Keep at least 15 minutes per slot.
        for block in editable {
            guard remaining != 0 else { break }
            let change = max(remaining, -max(0, block.duration - 15 * 60))
            guard change != 0 else { continue }
            block.end = block.end.addingTimeInterval(change)
            remaining -= change
            NotificationService.shared.clearDelivered(for: block)
        }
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
