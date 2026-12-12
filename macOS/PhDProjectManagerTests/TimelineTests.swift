import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct TimelineTests {
    @Test func historyUsesConfirmedWorkAndClipsAtRangeBoundaries() throws {
        let container = try Persistence.makeInMemoryContainer()
        let context = container.mainContext
        let project = Project(title: "Thesis", colorHex: Palette.colors[0], sortIndex: 0)
        let milestone = Milestone(title: "Experiments", sortIndex: 0)
        let task = TaskItem(title: "Fit model", sortIndex: 0)
        context.insert(project)
        context.insert(milestone)
        context.insert(task)
        milestone.project = project
        task.milestone = milestone
        let start = Date(timeIntervalSinceReferenceDate: 500_000)
        let period = DateInterval(start: start, duration: 24 * 3600)

        // The original planned slot is outside this window, but the recorded work overlaps it.
        let session = TimeBlock(start: start.addingTimeInterval(-10_800), end: start.addingTimeInterval(-7200))
        context.insert(session)
        session.task = task
        session.status = .completed
        session.actualStart = start.addingTimeInterval(-1800)
        session.actualEnd = start.addingTimeInterval(1800)
        for status in [BlockStatus.planned, .skipped, .cancelled] {
            let block = TimeBlock(start: start, end: start.addingTimeInterval(1800))
            context.insert(block)
            block.task = task
            block.status = status
        }

        task.completedAt = period.end
        let first = TimelineGroup.project(project, during: period)
        #expect(first.duration == 1800)
        #expect(first.children.first?.children.first?.duration == 1800)
        #expect(first.entries.map(\.id) == [session.uid])
        #expect(first.entries.first?.interval.duration == 3600)

        let next = TimelineGroup.project(project, during: DateInterval(start: period.end, duration: 3600))
        #expect(next.duration == 0)
        #expect(next.entries.first?.isCompletion == true)
        #expect(next.entries.first?.id == task.uid)
    }

    @Test func shortOverlappingMarksRemainIndividuallySelectable() {
        let start = Date(timeIntervalSinceReferenceDate: 100_000)
        let period = DateInterval(start: start, duration: 28 * 86_400)
        let task = TaskItem(title: "Write", sortIndex: 0)
        let session = TimeBlock(start: start, end: start.addingTimeInterval(600))
        let work = TimelineEntry(block: session, work: DateInterval(start: session.start, end: session.end))
        let completion = TimelineEntry(completedTask: task, at: session.end)
        let marks = TimelineMark.layout([work, completion], in: period, width: 400)
        #expect(Set(marks.map(\.lane)).count == 2)
        #expect(marks.allSatisfy { $0.hitWidth >= 14 && $0.left >= 0 && $0.left + $0.hitWidth <= 400 })
    }

    @Test func standaloneWorkAppearsInHistoryWithoutCreatingATaskOrProject() throws {
        let container = try Persistence.makeInMemoryContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSinceReferenceDate: 500_000)
        let period = DateInterval(start: start, duration: 3600)
        let block = try #require(Scheduler.schedule(nil, title: "Seminar", start: start.addingTimeInterval(-600),
                                                     end: start.addingTimeInterval(1200), in: context))
        #expect(TimelineGroup.standalone([block], during: period) == nil)
        #expect(Scheduler.recordWork(block, actualStart: block.start, actualEnd: block.end, note: "Discussion", in: context))
        let group = try #require(TimelineGroup.standalone([block], during: period))
        #expect(group.duration == 1200)
        let entry = try #require(group.entries.first)
        #expect(entry.title == "Seminar" && !entry.isCompletion && entry.taskPath == nil)

        let stats = PeriodStats(tasks: [], blocks: [block], interval: period, next: DateInterval(start: period.end, duration: 3600))
        #expect(stats.actualTime == group.duration && stats.standaloneTime == stats.actualTime)
        #expect(stats.sessionCount == 1 && stats.byProject.isEmpty && stats.completed.isEmpty)
    }
}
