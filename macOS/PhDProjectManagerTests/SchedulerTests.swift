import Foundation
import SwiftData
import Testing
import UserNotifications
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

    @Test func checkboxCompletionPreservesUnreviewedWork() throws {
        let past = block(-180, 60)
        let running = block(-30, 60)
        let future = block(120, 60)
        let before = Date()

        Scheduler.complete(task, in: context)

        let completion = try #require(task.completedAt)
        #expect(completion >= before)
        #expect(past.isAwaiting())
        #expect(running.status == .planned)
        #expect(future.status == .cancelled)
        #expect(task.actualDuration == 0)
        #expect(Scheduler.recordWork(past, actualStart: past.start, actualEnd: past.end, in: context))
        #expect(task.completedAt == completion)
        #expect(task.actualDuration == 3600)
    }

    @Test func recordOneSessionUsingActualTimes() throws {
        let first = block(-300, 120)
        let later = block(-120, 60)
        let actualStart = first.start.addingTimeInterval(17 * 60)
        let actualEnd = actualStart.addingTimeInterval(90 * 60)
        #expect(Scheduler.recordWork(first, actualStart: actualStart, actualEnd: actualEnd,
                                     note: "  Finished analysis  ", in: context))
        #expect(!task.isCompleted)
        #expect(first.duration == 2 * 3600)
        #expect(first.workInterval == DateInterval(start: actualStart, end: actualEnd))
        #expect(first.progressNote == "Finished analysis")
        #expect(later.isAwaiting())
        #expect(!Scheduler.recordWork(first, actualStart: first.start, actualEnd: first.end,
                                      completeTask: true, in: context))
        #expect(!task.isCompleted)
        Scheduler.skip(first)
        #expect(first.status == .completed)
        try context.save()
        let uid = first.uid
        let fresh = ModelContext(container)
        let saved = try #require(fresh.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.uid == uid })).first)
        #expect(saved.workInterval == first.workInterval)
        #expect(saved.progressNote == first.progressNote)
    }

    @Test func finishWithSessionAndReopenPreserveHistory() {
        let logged = block(-360, 30)
        let skipped = block(-300, 45)
        let unreviewed = block(-240, 60)
        let final = block(-120, 60)
        let future = block(120, 60)
        #expect(Scheduler.recordWork(logged, actualStart: logged.start, actualEnd: logged.end, in: context))
        Scheduler.skip(skipped)
        let stop = final.end.addingTimeInterval(-15 * 60)
        #expect(Scheduler.recordWork(final, actualStart: final.start, actualEnd: stop, completeTask: true, in: context))
        #expect(task.completedAt == stop)
        #expect(unreviewed.isAwaiting())
        #expect(future.status == .cancelled)
        Scheduler.uncomplete(task)
        #expect(task.completedAt == nil)
        #expect(logged.status == .completed)
        #expect(skipped.status == .skipped && skipped.actualDuration == 0)
        #expect(unreviewed.isAwaiting())
        #expect(future.status == .planned)
        #expect(task.actualDuration == 75 * 60)
    }

    @Test func reopeningLegacyTaskKeepsPreviouslyCappedHours() {
        let old = block(-120, 60)
        old.status = .completed
        task.completedAt = old.start.addingTimeInterval(25 * 60)
        #expect(old.actualEnd == nil)
        #expect(old.actualDuration == 25 * 60)
        Scheduler.uncomplete(task)
        #expect(old.actualDuration == 25 * 60)
        #expect(old.status == .completed)
    }

    @Test func invalidWorkDoesNotChangeEventOrTask() {
        let event = block(-120, 60)
        #expect(!Scheduler.recordWork(event, actualStart: event.end, actualEnd: event.start, in: context))
        #expect(!Scheduler.recordWork(event, actualStart: event.start, actualEnd: Date().addingTimeInterval(120),
                                      completeTask: true, in: context))
        #expect(event.isAwaiting())
        #expect(event.workInterval == nil && !task.isCompleted)
    }

    @Test func reviewRequiresThePlannedStartButNotThePlannedEnd() {
        let future = block(60, 30)
        let running = block(-15, 60)
        let now = Date()
        #expect(!Scheduler.recordWork(future, actualStart: running.start, actualEnd: now,
                                      completeTask: true, in: context))
        Scheduler.skip(future)
        #expect(future.status == .planned && future.respondedAt == nil)
        #expect(future.isEditable && future.workInterval == nil && !task.isCompleted)
        #expect(Scheduler.recordWork(running, actualStart: running.start, actualEnd: now, in: context))
        let stopped = block(-10, 30)
        Scheduler.skip(stopped)
        #expect(stopped.status == .skipped)
    }

    @Test func awaitingReviewTakesPriorityOverFuturePlans() {
        let past = block(-90, 60)
        _ = block(60, 30)
        #expect(task.state() == .awaiting)
        Scheduler.skip(past)
        #expect(task.state() == .scheduled)
    }

    @Test func moveAcrossDaysAndResizeRespectsMinimum() {
        let b = block(60, 60)
        let start = b.start
        Scheduler.move(b, days: 1, minutes: 30)
        #expect(b.start == Calendar.app.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(1800))
        #expect(b.duration == 3600)
        Scheduler.resize(b, deltaMinutes: -59)
        #expect(b.duration == 60)
        Scheduler.resize(b, deltaMinutes: -1)
        #expect(b.duration == 60)
    }

    @Test func completedBlocksAreNotEditable() {
        let b = block(-90, 60)
        #expect(Scheduler.recordWork(b, actualStart: b.start, actualEnd: b.end, in: context))
        let start = b.start
        Scheduler.move(b, days: 1, minutes: 0)
        #expect(b.start == start)
        #expect(!Scheduler.reschedule(b, task: task, start: start, end: start.addingTimeInterval(60)))
    }

    @Test func estimateAndDeadlineAreIndependentOfScheduledEvents() throws {
        let first = block(60, 37)
        let second = block(240, 90)
        let firstStart = first.start
        Scheduler.updateEstimate(task, minutes: 45)
        #expect(task.estimatedMinutes == 45)
        #expect(first.start == firstStart && first.duration == 37 * 60 && second.duration == 90 * 60)
        #expect(task.plannedDue == nil)
        task.manualDue = first.end
        Scheduler.move(first, days: 1, minutes: 30)
        #expect(task.plannedDue == firstStart.addingTimeInterval(37 * 60))
        try context.save()
    }

    @Test func eventCanBeReassignedOrReturnedToTray() throws {
        let other = TaskItem(title: "Edit draft", sortIndex: 1)
        context.insert(other)
        let start = Date()
        let end = start.addingTimeInterval(19 * 60)
        let b = try #require(Scheduler.schedule(task, start: start, end: end, in: context))
        #expect(Scheduler.schedule(task, start: start, end: start, in: context) == nil)
        #expect(b.duration == 19 * 60)
        #expect(Scheduler.reschedule(b, task: other, start: start, end: end))
        #expect(task.visibleBlocks.isEmpty)
        #expect(other.visibleBlocks == [b])
        other.completedAt = Date()
        #expect(Scheduler.schedule(other, start: start, end: end, in: context) == nil)
        other.completedAt = nil
        Scheduler.unschedule(b, in: context)
        try context.save()
        #expect(other.state() == .unscheduled)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<TimeBlock>()) == 0)
    }

    @Test func standaloneWorkPersistsWithoutChangingTasks() throws {
        let start = Date().addingTimeInterval(-7200)
        let end = start.addingTimeInterval(3600)
        #expect(Scheduler.schedule(nil, title: "   ", start: start, end: end, in: context) == nil)
        let event = try #require(Scheduler.schedule(nil, title: "  Seminar  ", start: start, end: end, in: context))
        #expect(event.isStandalone && event.isEditable && event.isAwaiting())
        #expect(event.displayTitle == "Seminar")
        let reminder = try #require(NotificationService.reminderContent(for: event))
        #expect(reminder.categoryIdentifier == NotificationService.Category.standaloneEnd)
        #expect(reminder.userInfo["taskID"] == nil && reminder.userInfo["standaloneTitle"] as? String == "Seminar")
        #expect(!Scheduler.recordWork(event, actualStart: start, actualEnd: end, completeTask: true, in: context))
        #expect(event.isAwaiting())
        #expect(Scheduler.recordWork(event, actualStart: start, actualEnd: end, note: "Questions", in: context))
        try context.save()

        let fresh = ModelContext(container)
        let saved = try #require(fresh.fetch(FetchDescriptor<TimeBlock>()).first)
        #expect(saved.isStandalone && saved.task == nil && !saved.canReview)
        #expect(saved.displayTitle == "Seminar" && saved.actualDuration == 3600 && saved.progressNote == "Questions")
        #expect(task.actualDuration == 0 && !task.isCompleted && task.blocks.isEmpty)
    }

    @Test func eventCanSwitchBetweenTaskAndStandalone() throws {
        let event = block(-90, 60)
        let start = event.start
        let end = event.end
        #expect(!Scheduler.reschedule(event, task: nil, title: "", start: start, end: end))
        #expect(event.task == task)
        #expect(Scheduler.reschedule(event, task: nil, title: "Reading group", start: start, end: end))
        #expect(event.isStandalone && task.blocks.isEmpty)
        #expect(Scheduler.reschedule(event, task: task, start: start, end: end))
        #expect(event.standaloneTitle == nil && task.blocks == [event] && event.displayTitle == task.scheduleTitle)
        let reminder = try #require(NotificationService.reminderContent(for: event))
        #expect(reminder.categoryIdentifier == NotificationService.Category.blockEnd)
        #expect(reminder.userInfo["taskID"] as? String == task.uid.uuidString)
        #expect(Scheduler.reschedule(event, task: nil, title: "Meeting", start: start, end: end))
        try context.save()
        context.delete(task)
        try context.save()

        let fresh = ModelContext(container)
        let saved = try #require(fresh.fetch(FetchDescriptor<TimeBlock>()).first)
        #expect(saved.isStandalone && saved.displayTitle == "Meeting")
        Scheduler.skip(saved)
        #expect(saved.status == .skipped && !saved.canReview && saved.actualDuration == 0)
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
