import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct PanelModelTests {
    let container: ModelContainer
    let context: ModelContext
    let project: Project

    init() throws {
        container = try Persistence.makeInMemoryContainer()
        context = container.mainContext
        project = Project(title: "论文", colorHex: Palette.colors[0], sortIndex: 0)
        context.insert(project)
    }

    @discardableResult
    private func milestone(_ title: String, index: Int, dueIn days: Int?, tasksDone: [Bool]) -> Milestone {
        let m = Milestone(title: title, sortIndex: index)
        context.insert(m)
        m.project = project
        if let days {
            m.deadline = Calendar.app.date(byAdding: .day, value: days, to: Date())
        }
        for (i, done) in tasksDone.enumerated() {
            let t = TaskItem(title: "\(title)-\(i)", sortIndex: i)
            context.insert(t)
            t.milestone = m
            if done { t.completedAt = Date() }
        }
        return m
    }

    @Test func nextMilestoneSkipsFinishedAndUndated() {
        milestone("已完成", index: 0, dueIn: 1, tasksDone: [true, true])
        milestone("无截止", index: 1, dueIn: nil, tasksDone: [false])
        milestone("较晚", index: 2, dueIn: 20, tasksDone: [false])
        milestone("最近", index: 3, dueIn: 5, tasksDone: [true, false])
        #expect(project.nextMilestone?.title == "最近")
    }

    @Test func emptyMilestoneIsNotFinished() {
        let m = milestone("空", index: 0, dueIn: 3, tasksDone: [])
        #expect(!m.isFinished)
        #expect(project.nextMilestone?.title == "空")
    }

    @Test func daysBetweenUsesCalendarDays() {
        let cal = Calendar.app
        let evening = cal.date(bySettingHour: 23, minute: 30, second: 0, of: Date())!
        let nextMorning = cal.date(byAdding: .hour, value: 1, to: evening)!
        #expect(cal.daysBetween(evening, nextMorning) == 1)
        #expect(cal.daysBetween(nextMorning, evening) == -1)
        #expect(cal.daysBetween(evening, evening) == 0)
    }
}
