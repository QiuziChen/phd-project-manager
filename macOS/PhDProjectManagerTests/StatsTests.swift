import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct StatsTests {
    let container: ModelContainer
    let context: ModelContext
    let milestone: Milestone
    let project: Project
    let cal = Calendar.app
    /// Fixed week starting Monday, November 16, 2026.
    let week: DateInterval
    let nextWeek: DateInterval

    init() throws {
        container = try Persistence.makeInMemoryContainer()
        context = container.mainContext
        project = Project(title: "Thesis", colorHex: Palette.colors[0], sortIndex: 0)
        milestone = Milestone(title: "Chapter One", sortIndex: 0)
        context.insert(project)
        context.insert(milestone)
        milestone.project = project
        let monday = DateComponents(calendar: Calendar.app, year: 2026, month: 11, day: 16).date!
        week = StatsPeriod.week.interval(containing: monday)
        nextWeek = StatsPeriod.week.interval(containing: StatsPeriod.week.shift(monday, by: 1))
    }

    private func at(_ dayOffset: Int, _ hour: Int) -> Date {
        cal.date(byAdding: .day, value: dayOffset, to: week.start)!.addingTimeInterval(Double(hour) * 3600)
    }

    private func task(_ title: String, estimate: Int = 60) -> TaskItem {
        let t = TaskItem(title: title, sortIndex: 0, estimatedMinutes: estimate)
        context.insert(t)
        t.milestone = milestone
        return t
    }

    @discardableResult
    private func block(_ t: TaskItem, day: Int, hour: Int, hours: Double = 1,
                       status: BlockStatus = .planned, ext: Bool = false) -> TimeBlock {
        let start = at(day, hour)
        let b = TimeBlock(start: start, end: start.addingTimeInterval(hours * 3600), isExtension: ext)
        context.insert(b)
        b.task = t
        b.status = status
        return b
    }

    private func stats(now: Date) throws -> PeriodStats {
        PeriodStats(
            tasks: try context.fetch(FetchDescriptor<TaskItem>()),
            blocks: try context.fetch(FetchDescriptor<TimeBlock>()),
            interval: week, next: nextWeek, now: now
        )
    }

    @Test func weekIntervalStartsMonday() {
        #expect(cal.component(.weekday, from: week.start) == 2)
        #expect(week.duration == 7 * 86400)
    }

    @Test func onTimeLateAndHours() throws {
        // Completed on Monday as scheduled.
        let a = task("A", estimate: 60)
        block(a, day: 0, hour: 9, status: .completed)
        a.manualDue = at(0, 10)
        a.completedAt = at(0, 10)

        // Scheduled for Tuesday and completed on Thursday after an extension.
        let b = task("B", estimate: 60)
        block(b, day: 1, hour: 9, status: .extended)
        b.manualDue = at(1, 10)
        block(b, day: 3, hour: 14, status: .completed, ext: true)
        b.completedAt = at(3, 15)

        let s = try stats(now: at(6, 12))

        #expect(s.completed.count == 2)
        #expect(s.ratedCount == 2)
        #expect(s.onTimeCount == 1)
        #expect(s.onTimeRate == 0.5)
        #expect(s.lateCompleted.map(\.title) == ["B"])
        #expect(s.averageDelayDays == 2)
        #expect(s.sessionCount == 3)
        #expect(s.plannedTime == 2 * 3600)      // Exclude extensions from planned time.
        #expect(s.actualTime == 3 * 3600)
        #expect(s.days.count == 7)
        #expect(s.days[3].actual == 3600 && s.days[3].planned == 0)
        #expect(abs((s.byProject.first?.actual ?? 0) - 3 * 3600) < 0.001)   // Allow for floating-point differences in date arithmetic.
        #expect(s.byProject.first?.completedCount == 2)
        // One task took its estimated hour, the other took two hours, for 50% total bias.
        #expect(s.estimateBias == 0.5)
        #expect(s.estimates.first?.task.title == "B")
    }

    @Test func blocksOutsidePeriodAreIgnored() throws {
        let t = task("C")
        block(t, day: -1, hour: 9, status: .extended)   // Previous Sunday.
        block(t, day: 7, hour: 9)                       // Next Monday.
        let s = try stats(now: at(2, 12))
        #expect(s.plannedTime == 0)
        #expect(s.actualTime == 0)
        #expect(s.sessionCount == 0)
    }

    @Test func actualAndScheduledIntervalsAreSplitAtDayAndWeekBoundaries() throws {
        let t = task("Writing")
        let b = block(t, day: -1, hour: 23, hours: 2, status: .completed)
        b.actualStart = at(0, 23)
        b.actualEnd = at(1, 2)
        let crossing = block(t, day: 6, hour: 23, hours: 4, status: .completed)
        crossing.actualStart = at(6, 22)
        crossing.actualEnd = at(7, 1)
        _ = block(t, day: 7, hour: 0, status: .completed)
        t.completedAt = at(6, 22)

        let s = try stats(now: at(7, 12))
        #expect(s.days[0].planned == 3600 && s.days[6].planned == 3600)
        #expect(s.days[0].actual == 3600 && s.days[1].actual == 2 * 3600)
        #expect(s.days[6].actual == 2 * 3600)
        #expect(s.sessionCount == 2 && s.plannedTime == 2 * 3600 && s.actualTime == 5 * 3600)
        #expect(s.byProject.first?.actual == s.actualTime)
        #expect(s.ratedCount == 0 && s.onTimeRate == nil)
    }

    @Test func overdueAndUpcoming() throws {
        let overdue = task("Overdue")
        overdue.manualDue = at(1, 18)
        let upcoming = task("Next week")
        upcoming.manualDue = cal.date(byAdding: .day, value: 2, to: nextWeek.start)
        let later = task("Later")
        later.manualDue = cal.date(byAdding: .day, value: 20, to: nextWeek.start)

        let s = try stats(now: at(3, 12))
        #expect(s.overdueOpen.map(\.title) == ["Overdue"])
        #expect(s.upcoming.map(\.title) == ["Next week"])
    }

    @Test func emptyPeriodHasNoRates() throws {
        let s = try stats(now: at(0, 8))
        #expect(s.onTimeRate == nil)
        #expect(s.averageDelayDays == nil)
        #expect(s.estimateBias == nil)
    }
}
