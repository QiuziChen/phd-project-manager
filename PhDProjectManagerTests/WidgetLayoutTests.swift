import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

struct WidgetSnapperTests {
    /// 1440 × 875 visible area: unit side 170, pitch 182.
    let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let snapper = WidgetSnapper(area: CGRect(x: 0, y: 25, width: 1440, height: 875), unit: 170)
    let week = CGSize(width: 716, height: 534)
    let today = CGSize(width: 352, height: 534)

    @Test func snapsToGridFromEitherEdge() {
        // Dropped a little off the top-left grid cell.
        let left = snapper.snap(CGRect(origin: CGPoint(x: 31, y: area.maxY - 24 - 534 - 9), size: week), avoiding: [])
        #expect(left.minX == area.minX + 24)
        #expect(left.maxY == area.maxY - 24)
        // Dropped near the right edge: flush with the right margin, not the left-counted grid.
        let right = snapper.snap(CGRect(origin: CGPoint(x: area.maxX - 24 - 352 - 7, y: 300), size: today), avoiding: [])
        #expect(right.maxX == area.maxX - 24)
    }

    @Test func snapsNextToAnotherWidgetWithStandardGap() {
        let placed = CGRect(origin: CGPoint(x: area.maxX - 24 - 352, y: area.maxY - 24 - 534), size: today)
        // Drop the week widget overlapping the today widget a bit.
        let dropped = CGRect(origin: CGPoint(x: placed.minX - 716 + 40, y: placed.minY + 15), size: week)
        let result = snapper.snap(dropped, avoiding: [placed])
        #expect(!result.intersects(placed))
        #expect(abs(placed.minX - result.maxX - 12) < 0.01)   // 12 pt gap
        #expect(result.minY == placed.minY)                     // top edges aligned
    }

    @Test func neverOverlapsWhenThereIsRoom() {
        let a = CGRect(origin: CGPoint(x: 24, y: area.maxY - 24 - 534), size: week)
        for x in stride(from: -200.0, through: 1500, by: 97) {
            for y in stride(from: -100.0, through: 950, by: 83) {
                let r = snapper.snap(CGRect(origin: CGPoint(x: x, y: y), size: today), avoiding: [a])
                #expect(!r.intersects(a.insetBy(dx: -11, dy: -11)))
                #expect(area.insetBy(dx: 23, dy: 23).contains(r))
            }
        }
    }

    @Test func fullScreenStillLandsAlignedInsideMargins() {
        // Week + today fill the top; a third tall widget cannot avoid overlapping on this small screen.
        let a = CGRect(origin: CGPoint(x: 24, y: area.maxY - 24 - 534), size: week)
        let b = CGRect(origin: CGPoint(x: a.maxX + 12, y: a.minY), size: today)
        let r = snapper.snap(CGRect(origin: CGPoint(x: -150, y: -80), size: week), avoiding: [a, b])
        #expect(area.insetBy(dx: 23, dy: 23).contains(r))
        #expect(r.minX == area.minX + 24 && r.minY == area.minY + 24)
    }

    @Test func exactPlacementRoundTrips() {
        let frame = CGRect(x: 412, y: 140, width: 352, height: 534)
        let p = PanelPlacement.exact(frame: frame, in: area)
        #expect(p.frame(size: frame.size, in: area) == frame)
    }

    @Test func projectsWidgetMatchesWeekSize() {
        #expect(DesktopWidget.projects.size(in: area, unit: 170) == DesktopWidget.week.size(in: area, unit: 170))
    }
}

@MainActor
struct WidgetContentTests {
    let container: ModelContainer
    let context: ModelContext
    let cal = Calendar.app
    let weekStart: Date
    let milestone: Milestone

    init() throws {
        container = try Persistence.makeInMemoryContainer()
        context = container.mainContext
        weekStart = cal.startOfWeek(for: DateComponents(calendar: Calendar.app, year: 2026, month: 11, day: 18).date!)
        let project = Project(title: "Thesis", abbreviation: "PhD", colorHex: Palette.colors[0], sortIndex: 0)
        milestone = Milestone(title: "M1", sortIndex: 0)
        context.insert(project); context.insert(milestone); milestone.project = project
    }

    @discardableResult
    private func block(day: Int, from: Double, to: Double, task: TaskItem? = nil) -> TimeBlock {
        let day0 = cal.date(byAdding: .day, value: day, to: weekStart)!
        let b = TimeBlock(start: day0.addingTimeInterval(from * 3600), end: day0.addingTimeInterval(to * 3600))
        context.insert(b)
        b.task = task
        return b
    }

    @Test func focusedHoursDefaultAndWidening() {
        #expect(WeekWidgetContent.focusedHours(blocks: [], weekStart: weekStart) == 8..<20)
        let early = block(day: 1, from: 6.5, to: 7.5)
        let late = block(day: 3, from: 21, to: 22.25)
        #expect(WeekWidgetContent.focusedHours(blocks: [early, late], weekStart: weekStart) == 6..<23)
        let overnight = block(day: 2, from: 23, to: 25)
        #expect(WeekWidgetContent.focusedHours(blocks: [overnight], weekStart: weekStart) == 0..<24)
        let otherWeek = block(day: 9, from: 2, to: 3)
        #expect(WeekWidgetContent.focusedHours(blocks: [otherWeek], weekStart: weekStart) == 8..<20)
    }

    @Test func projectTasksOrderedByUrgency() {
        func task(_ title: String, _ index: Int) -> TaskItem {
            let t = TaskItem(title: title, sortIndex: index)
            context.insert(t); t.milestone = milestone
            return t
        }
        let now = cal.date(byAdding: .day, value: 2, to: weekStart)!.addingTimeInterval(12 * 3600)
        let plain = task("plain", 0)
        let due = task("due", 1); due.manualDue = now.addingTimeInterval(86400 * 3)
        let later = task("later block", 2); block(day: 4, from: 9, to: 10, task: later)
        let sooner = task("sooner block", 3); block(day: 3, from: 9, to: 10, task: sooner)
        let awaiting = task("awaiting", 4); block(day: 1, from: 9, to: 10, task: awaiting)
        let order = ProjectCard.ordered([plain, due, later, sooner, awaiting], now: now).map(\.title)
        #expect(order == ["awaiting", "sooner block", "later block", "due", "plain"])
    }
}
