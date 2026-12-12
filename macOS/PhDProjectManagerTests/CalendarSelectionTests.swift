import Foundation
import Testing
@testable import PhDProjectManager

struct CalendarSelectionTests {
    private func selection(from start: CGPoint, to end: CGPoint) -> EventGridSelection? {
        EventGridSelection(start: start, end: end, timeColumn: 50, dayWidth: 100, hourHeight: 60)
    }

    @Test func reverseDragKeepsTheStartingDayAndOrderedTimes() throws {
        let range = try #require(selection(from: CGPoint(x: 280, y: 662), to: CGPoint(x: 120, y: 601)))
        #expect(range.dayIndex == 2)
        #expect(range.startMinute == 600)
        #expect(range.endMinute == 660)
        #expect(selection(from: CGPoint(x: 49, y: 600), to: CGPoint(x: 100, y: 660)) == nil)
    }

    @Test func finalSundaySlotEndsAtNextLocalMidnightAcrossDST() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Zurich"))
        let week = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 23)))
        let range = try #require(selection(from: CGPoint(x: 700, y: 1431), to: CGPoint(x: 700, y: 1500)))
        let interval = try #require(range.dates(inWeek: week, calendar: calendar))
        #expect(calendar.component(.day, from: interval.start) == 29)
        #expect(calendar.component(.hour, from: interval.start) == 23)
        #expect(calendar.component(.day, from: interval.end) == 30)
        #expect(calendar.component(.hour, from: interval.end) == 0)
        #expect(interval.duration == 15 * 60)
    }
}
