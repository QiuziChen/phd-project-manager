import Foundation
import SwiftData

enum ExtendPreset {
    case minutes(Int)
    case tomorrowSameTime
    case custom(start: Date, minutes: Int)
}

/// 排期、完成、延长等核心业务操作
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

    /// 标记完成。
    /// - 响应某个时间块（或时间块已结束后补确认）：完成时间 = min(现在, 该块结束时间)，即视为按时。
    /// - 在时间块进行中或提前勾选：完成时间 = 勾选时刻。
    static func complete(_ task: TaskItem, respondingTo block: TimeBlock? = nil, in context: ModelContext) {
        let now = Date()
        let reference = block ?? task.blocks
            .filter { $0.status == .planned && $0.start <= now }
            .max { $0.start < $1.start }
        let completedAt = reference.map { min(now, $0.end) } ?? now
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

    static func uncomplete(_ task: TaskItem) {
        task.completedAt = nil
        for b in task.blocks where b.status == .completed {
            b.status = .planned
            b.respondedAt = nil
        }
    }

    /// 延长：把当前块标记为"已延长"，并新增一个时间块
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

    static func delete(_ block: TimeBlock, in context: ModelContext) {
        NotificationService.shared.clearDelivered(for: block)
        context.delete(block)
    }

    /// 保存并重新同步提醒
    static func commit(_ context: ModelContext) {
        try? context.save()
        NotificationService.shared.scheduleResync()
        NotificationService.shared.tick()
    }
}
