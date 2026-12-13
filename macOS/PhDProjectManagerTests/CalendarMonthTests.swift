import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct CalendarMonthTests {
    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0,
                      in cal: Calendar = .app) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func gridContainsExactlyTheWeeksIntersectingTheMonth() {
        let december = CalendarMonth(containing: date(2026, 12, 13))
        #expect(december.days.first == date(2026, 11, 30))
        #expect(december.days.last == date(2027, 1, 3))
        #expect(december.end == date(2027, 1, 4))
        #expect(december.rows == 5)
        #expect(CalendarMonth(containing: date(2021, 2, 1)).rows == 4)
        #expect(CalendarMonth(containing: date(2026, 11, 1)).rows == 6)
        let leap = CalendarMonth(containing: date(2028, 2, 1))
        #expect(leap.days.contains(date(2028, 2, 29)))
        #expect(Fmt.monthYear(leap.month.start, language: .simplifiedChinese) == "2028年2月")
        #expect(Fmt.monthYear(leap.month.start, language: .english) == "February 2028")
        #expect(L10n.text("Month", language: .simplifiedChinese) == "月")
    }

    @Test func navigationKeepsTheWeekAndMonthTraysIndependent() {
        var page = CalendarNavigation()
        page.anchor = date(2026, 12, 31)
        #expect(page.showsTray)
        page.isMonth = true
        #expect(!page.showsTray)
        page.shift(1)
        #expect(page.anchor == date(2027, 1, 1))
        let now = date(2027, 1, 9, 10)
        #expect(page.suggestedDay(now: now) == now)
        page.shift(1)
        #expect(page.suggestedDay(now: now) == date(2027, 2, 1))
        page.isMonth = false
        #expect(page.showsTray)
        page.shift(-1)
        #expect(page.weekStart == date(2027, 1, 25))
        page.isMonth = true
        #expect(!page.showsTray)
        page.shift(-1)
        #expect(page.anchor == date(2026, 12, 1))
    }

    @Test func midnightBoundariesAndCancelledEvents() {
        let grid = CalendarMonth(containing: date(2026, 12, 10))
        let old = TimeBlock(start: date(2026, 11, 28), end: grid.days[0])
        let night = TimeBlock(start: date(2026, 11, 29, 23), end: date(2026, 12, 1, 1))
        let cancelled = TimeBlock(start: date(2026, 12, 1, 8), end: date(2026, 12, 1, 9))
        cancelled.status = .cancelled
        let recorded = TimeBlock(start: date(2026, 12, 1, 9), end: date(2026, 12, 2))
        recorded.status = .completed
        let spanning = TimeBlock(start: date(2027, 1, 3, 20), end: date(2027, 1, 6))
        let later = TimeBlock(start: grid.end, end: date(2027, 1, 5))
        let events = grid.eventsByDay([old, night, cancelled, recorded, spanning, later])
        #expect(events[0].map(\.uid) == [night.uid])
        #expect(events[1].map(\.uid) == [night.uid, recorded.uid])
        #expect(events[2].isEmpty)
        #expect(events[34].map(\.uid) == [spanning.uid])
        #expect(events.flatMap { $0 }.count == 4)
    }

    @Test func localDaysAccountForClockChanges() throws {
        var cal = Calendar.app
        cal.timeZone = try #require(TimeZone(identifier: "Europe/Zurich"))
        for (month, day, hours) in [(3, 29, 23), (10, 25, 25)] {
            let start = date(2026, month, day, in: cal)
            let end = date(2026, month, day + 1, in: cal)
            let grid = CalendarMonth(containing: start, calendar: cal)
            let index = try #require(grid.days.firstIndex(of: start))
            #expect(end.timeIntervalSince(start) == Double(hours * 3600))
            let block = TimeBlock(start: start, end: end)
            let grouped = grid.eventsByDay([block])
            #expect(grouped[index].first?.uid == block.uid)
            #expect(grouped.flatMap { $0 }.count == 1)
        }
    }

    @Test func spaceForOverflowAndTaskDropDraft() throws {
        let roomy = MonthCellMetrics(width: 165, height: 150, scale: 1.15)
        #expect(roomy.visibleCount(4) == 4)
        #expect(roomy.visibleCount(6) == 3)
        let compact = MonthCellMetrics(width: 70, height: 80, scale: 1.3)
        #expect(compact.visibleCount(1) == 1)
        #expect(compact.visibleCount(3) == 0)
        let db = try Persistence.makeInMemoryContainer()
        let task = TaskItem(title: "Example", sortIndex: 0)
        db.mainContext.insert(task)
        try db.mainContext.save()
        let payload = [TaskDrag.payload(for: task)]
        let dragged = try #require(TaskDrag.task(from: payload, in: db.mainContext))
        let now = date(2026, 12, 13, 23, 58)
        let draft = CalendarEventDraft(on: now, defaultHour: 10, now: now, task: dragged)
        #expect(draft.start == date(2026, 12, 13, 23, 45))
        #expect(draft.initialTask?.uid == task.uid)
        #expect(CalendarEventDraft(on: date(2026, 12, 24), defaultHour: 10, now: now).start == date(2026, 12, 24, 10))
        #expect(try db.mainContext.fetchCount(FetchDescriptor<TimeBlock>()) == 0)
        task.completedAt = now
        #expect(TaskDrag.task(from: payload, in: db.mainContext) == nil)
    }
}
