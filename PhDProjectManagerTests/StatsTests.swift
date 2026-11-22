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
    /// 固定的一周：2026-11-16（周一）起
    let week: DateInterval
    let nextWeek: DateInterval

    init() throws {
        container = try Persistence.makeInMemoryContainer()
        context = container.mainContext
        project = Project(title: "论文", colorHex: Palette.colors[0], sortIndex: 0)
        milestone = Milestone(title: "第一章", sortIndex: 0)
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
        // 按时：周一 9–10 点完成
        let a = task("A", estimate: 60)
        block(a, day: 0, hour: 9, status: .completed)
        a.completedAt = at(0, 10)

        // 拖延：周二原计划，延长到周四才完成
        let b = task("B", estimate: 60)
        block(b, day: 1, hour: 9, status: .extended)
        block(b, day: 3, hour: 14, status: .completed, ext: true)
        b.completedAt = at(3, 15)

        let s = try stats(now: at(6, 12))

        #expect(s.completed.count == 2)
        #expect(s.ratedCount == 2)
        #expect(s.onTimeCount == 1)
        #expect(s.onTimeRate == 0.5)
        #expect(s.lateCompleted.map(\.title) == ["B"])
        #expect(s.averageDelayDays == 2)
        #expect(s.extensionCount == 1)
        #expect(s.plannedTime == 2 * 3600)      // 延长块不计入计划
        #expect(s.actualTime == 3 * 3600)
        #expect(s.days.count == 7)
        #expect(s.days[3].actual == 3600 && s.days[3].planned == 0)
        #expect(abs((s.byProject.first?.actual ?? 0) - 3 * 3600) < 0.001)   // Date 相减有浮点误差
        #expect(s.byProject.first?.completedCount == 2)
        // A 预计 1h 实际 1h；B 预计 1h 实际 2h → 总体偏差 +50%
        #expect(s.estimateBias == 0.5)
        #expect(s.estimates.first?.task.title == "B")
    }

    @Test func blocksOutsidePeriodAreIgnored() throws {
        let t = task("C")
        block(t, day: -1, hour: 9, status: .extended)   // 上周日
        block(t, day: 7, hour: 9)                       // 下周一
        let s = try stats(now: at(2, 12))
        #expect(s.plannedTime == 0)
        #expect(s.actualTime == 0)
        #expect(s.extensionCount == 0)
    }

    @Test func overdueAndUpcoming() throws {
        let overdue = task("逾期")
        overdue.manualDue = at(1, 18)
        let upcoming = task("下周")
        upcoming.manualDue = cal.date(byAdding: .day, value: 2, to: nextWeek.start)
        let later = task("更晚")
        later.manualDue = cal.date(byAdding: .day, value: 20, to: nextWeek.start)

        let s = try stats(now: at(3, 12))
        #expect(s.overdueOpen.map(\.title) == ["逾期"])
        #expect(s.upcoming.map(\.title) == ["下周"])
    }

    @Test func emptyPeriodHasNoRates() throws {
        let s = try stats(now: at(0, 8))
        #expect(s.onTimeRate == nil)
        #expect(s.averageDelayDays == nil)
        #expect(s.estimateBias == nil)
    }
}
