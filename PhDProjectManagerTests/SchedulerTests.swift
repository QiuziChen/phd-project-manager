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
        let project = Project(title: "Thesis", colorHex: Palette.colors[0], sortIndex: 0)
        let milestone = Milestone(title: "Chapter One", sortIndex: 0)
        task = TaskItem(title: "Write introduction", sortIndex: 0, estimatedMinutes: 120)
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

    // MARK: - Completion

    @Test func checkboxCompletionUsesClickTime() {
        let past = block(-24 * 60, 60)        // Yesterday's unreviewed block.
        let future = block(120, 60)           // A block two hours from now.
        let before = Date()

        Scheduler.complete(task, in: context)

        let completedAt = try! #require(task.completedAt)
        #expect(completedAt >= before)        // Use the time of the click for direct completion.
        #expect(past.status == .completed)
        #expect(future.status == .cancelled)
        #expect(task.state() == .completed)
    }

    @Test func respondingToBlockCountsAsOnTime() {
        let awaiting = block(-90, 60)         // Ended 30 minutes ago.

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

    // MARK: - Extensions

    @Test func extendCreatesExtensionBlockWithoutMovingPlannedDue() throws {
        let original = block(-90, 60)
        let due = try #require(task.plannedDue)

        let newBlock = try #require(Scheduler.extend(original, preset: .minutes(30), in: context))

        #expect(original.status == .extended)
        #expect(newBlock.isExtension)
        #expect(newBlock.duration == 30 * 60)
        #expect(newBlock.start >= Date().addingTimeInterval(-1))   // Extend an expired block from the current time.
        #expect(task.plannedDue == due)                             // Extensions do not change the original due date.
        #expect(task.actualDuration == 3600)                        // Extended blocks count toward actual time.
    }

    @Test func extendTomorrowKeepsSameSlot() throws {
        let original = block(-90, 60)
        let newBlock = try #require(Scheduler.extend(original, preset: .tomorrowSameTime, in: context))
        let expected = Calendar.app.date(byAdding: .day, value: 1, to: original.start)
        #expect(newBlock.start == expected)
        #expect(newBlock.duration == original.duration)
    }

    // MARK: - Moving and resizing

    @Test func moveAcrossDaysAndResizeRespectsMinimum() {
        let b = block(60, 60)
        let start = b.start

        Scheduler.move(b, days: 1, minutes: 30)
        #expect(b.start == Calendar.app.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(1800))
        #expect(b.duration == 3600)

        Scheduler.resize(b, deltaMinutes: -50)    // Ignore durations under 15 minutes.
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

    // MARK: - Model calculations

    @Test func editingEstimateResizesAnExistingCalendarBlock() throws {
        let b = block(60, 120)
        let start = b.start
        try context.save()
        for minutes in [180, 45] {
            Scheduler.updateEstimate(task, minutes: minutes)
            try context.save()
            let saved = try #require(ModelContext(container).fetch(FetchDescriptor<TimeBlock>()).first)
            #expect(saved.start == start)
            #expect(saved.end == start.addingTimeInterval(Double(minutes * 60)))
            #expect(task.estimatedMinutes == minutes)
            #expect(task.plannedDue == saved.end)
        }
    }

    @Test func editingEstimateAdjustsLatestOriginalSlotsFirst() {
        let history = block(-120, 30)
        history.status = .extended
        let extensionBlock = block(60, 30, extension: true)
        let first = block(120, 60)
        let last = block(240, 30)
        Scheduler.updateEstimate(task, minutes: 150)
        #expect(first.duration == 60 * 60)
        #expect(last.duration == 60 * 60)
        Scheduler.updateEstimate(task, minutes: 75)
        #expect(first.duration == 30 * 60)
        #expect(last.duration == 15 * 60)
        #expect(history.duration == 30 * 60)
        #expect(extensionBlock.duration == 30 * 60)
    }

    @Test func unschedulingReturnsTheTaskToTheTrayForRescheduling() throws {
        let first = block(60, 90)
        let last = block(240, 30)
        try context.save()
        Scheduler.unschedule(last, in: context)
        #expect(task.state() == .scheduled)
        #expect(task.visibleBlocks == [first])
        Scheduler.unschedule(first, in: context)
        try context.save()
        let fresh = ModelContext(container)
        let saved = try #require(fresh.fetch(FetchDescriptor<TaskItem>()).first)
        #expect(saved.state() == .unscheduled)
        #expect(saved.plannedDue == nil)
        #expect(try fresh.fetchCount(FetchDescriptor<TimeBlock>()) == 0)
        let replacement = Scheduler.schedule(saved, start: Date(), minutes: saved.suggestedBlockMinutes, in: fresh)
        #expect(replacement.duration == 120 * 60)
        #expect(saved.state() == .scheduled)
    }

    @Test func suggestedBlockMinutesUsesRemainingEstimate() {
        #expect(task.suggestedBlockMinutes == 120)
        _ = block(60, 50)
        // Round the remaining 70 minutes up to 75.
        #expect(task.suggestedBlockMinutes == 75)
    }

    @Test func delayDaysCountsCalendarDays() {
        let cal = Calendar.app
        let due = cal.date(bySettingHour: 18, minute: 0, second: 0, of: Date())!
        task.manualDue = due

        #expect(task.delayDays(now: due.addingTimeInterval(-3600)) == nil)   // Before the deadline.
        #expect(task.delayDays(now: due.addingTimeInterval(3600)) == 0)      // Past the deadline on the same day.
        task.completedAt = cal.date(byAdding: .day, value: 2, to: due)
        #expect(task.delayDays() == 2)
        task.completedAt = cal.date(byAdding: .day, value: -1, to: due)
        #expect(task.delayDays() == -1)                                      // Early completion.
    }
}
