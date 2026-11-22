import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct SchedulerTests {
    let container: ModelContainer
    let context: ModelContext
    let task: TaskItem

    init() throws {
        container = try Persistence.makeInMemoryContainer()
        context = container.mainContext
        let project = Project(title: "论文", colorHex: Palette.colors[0], sortIndex: 0)
        let milestone = Milestone(title: "第一章", sortIndex: 0)
        task = TaskItem(title: "写引言", sortIndex: 0, estimatedMinutes: 120)
        context.insert(project)
        context.insert(milestone)
        context.insert(task)
        milestone.project = project
        task.milestone = milestone
    }

    private func block(_ startOffsetMin: Double, _ minutes: Double, extension isExt: Bool = false) -> TimeBlock {
        let start = Date().addingTimeInterval(startOffsetMin * 60)
        let b = TimeBlock(start: start, end: start.addingTimeInterval(minutes * 60), isExtension: isExt)
        context.insert(b)
        b.task = task
        return b
    }

    // MARK: - 完成

    @Test func checkboxCompletionUsesClickTime() {
        let past = block(-24 * 60, 60)        // 昨天的块，未确认
        let future = block(120, 60)           // 两小时后的块
        let before = Date()

        Scheduler.complete(task, in: context)

        let completedAt = try! #require(task.completedAt)
        #expect(completedAt >= before)        // 是勾选时刻，而不是昨天块的结束时间
        #expect(past.status == .completed)
        #expect(future.status == .cancelled)
        #expect(task.state() == .completed)
    }

    @Test func respondingToBlockCountsAsOnTime() {
        let awaiting = block(-90, 60)         // 30 分钟前结束

        Scheduler.complete(task, respondingTo: awaiting, in: context)

        #expect(task.completedAt == awaiting.end)
        #expect(awaiting.status == .completed)
        #expect(task.actualDuration == 3600)
    }

    @Test func uncompleteRestoresCancelledBlocks() {
        let past = block(-90, 60)
        let future = block(120, 60)
        Scheduler.complete(task, respondingTo: past, in: context)
        #expect(future.status == .cancelled)

        Scheduler.uncomplete(task)

        #expect(task.completedAt == nil)
        #expect(past.status == .planned)
        #expect(future.status == .planned)
        #expect(task.state() == .awaiting)
    }

    // MARK: - 延长

    @Test func extendCreatesExtensionBlockWithoutMovingPlannedDue() throws {
        let original = block(-90, 60)
        let due = try #require(task.plannedDue)

        let newBlock = try #require(Scheduler.extend(original, preset: .minutes(30), in: context))

        #expect(original.status == .extended)
        #expect(newBlock.isExtension)
        #expect(newBlock.duration == 30 * 60)
        #expect(newBlock.start >= Date().addingTimeInterval(-1))   // 已过期的块从现在起延长
        #expect(task.plannedDue == due)                             // 延长块不改变计划完成时间
        #expect(task.actualDuration == 3600)                        // 已延长的块计入实际用时
    }

    @Test func extendTomorrowKeepsSameSlot() throws {
        let original = block(-90, 60)
        let newBlock = try #require(Scheduler.extend(original, preset: .tomorrowSameTime, in: context))
        let expected = Calendar.app.date(byAdding: .day, value: 1, to: original.start)
        #expect(newBlock.start == expected)
        #expect(newBlock.duration == original.duration)
    }

    // MARK: - 移动 / 调整

    @Test func moveAcrossDaysAndResizeRespectsMinimum() {
        let b = block(60, 60)
        let start = b.start

        Scheduler.move(b, days: 1, minutes: 30)
        #expect(b.start == Calendar.app.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(1800))
        #expect(b.duration == 3600)

        Scheduler.resize(b, deltaMinutes: -50)    // 会短于 15 分钟，忽略
        #expect(b.duration == 3600)
        Scheduler.resize(b, deltaMinutes: -45)
        #expect(b.duration == 15 * 60)
    }

    @Test func completedBlocksAreNotEditable() {
        let b = block(-90, 60)
        Scheduler.complete(task, respondingTo: b, in: context)
        let start = b.start
        Scheduler.move(b, days: 1, minutes: 0)
        #expect(b.start == start)
    }

    // MARK: - 模型计算

    @Test func suggestedBlockMinutesUsesRemainingEstimate() {
        #expect(task.suggestedBlockMinutes == 120)
        _ = block(60, 50)
        // 剩余 70 分钟 → 按 15 分钟取整为 75
        #expect(task.suggestedBlockMinutes == 75)
    }

    @Test func delayDaysCountsCalendarDays() {
        let cal = Calendar.app
        let due = cal.date(bySettingHour: 18, minute: 0, second: 0, of: Date())!
        task.manualDue = due

        #expect(task.delayDays(now: due.addingTimeInterval(-3600)) == nil)   // 未到期
        #expect(task.delayDays(now: due.addingTimeInterval(3600)) == 0)      // 当天过期
        task.completedAt = cal.date(byAdding: .day, value: 2, to: due)
        #expect(task.delayDays() == 2)
        task.completedAt = cal.date(byAdding: .day, value: -1, to: due)
        #expect(task.delayDays() == -1)                                      // 提前完成
    }
}
