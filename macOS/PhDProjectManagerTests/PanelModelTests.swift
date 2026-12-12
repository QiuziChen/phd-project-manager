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
        project = Project(title: "Thesis", colorHex: Palette.colors[0], sortIndex: 0)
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

    @Test func scheduledTitleTracksTheProjectAbbreviation() throws {
        let task = try #require(milestone("Draft", index: 0, dueIn: nil, tasksDone: [false]).tasks.first)
        let block = TimeBlock(start: Date(), end: Date().addingTimeInterval(3600))
        context.insert(block)
        block.task = task
        #expect(block.displayTitle == "Thesis · Draft-0")
        project.abbreviation = " TH "
        #expect(block.displayTitle == "TH · Draft-0")
        #expect(task.displayTitle == "Draft-0")
    }

    @Test func taskInsertionAndMovesKeepTheirOrderAndScheduledBlock() throws {
        let source = milestone("Source", index: 0, dueIn: nil, tasksDone: [false, false])
        let target = milestone("Target", index: 1, dueIn: nil, tasksDone: [false])
        let original = source.sortedTasks
        let existing = try #require(target.tasks.first)
        let new = TaskItem(title: "", sortIndex: 0)
        context.insert(new)
        source.place(new, before: original[0])
        #expect(source.sortedTasks == [new] + original)
        source.place(new, before: original[1])
        #expect(source.sortedTasks == [original[0], new, original[1]])
        let start = Date()
        let block = try #require(Scheduler.schedule(new, start: start, end: start.addingTimeInterval(3600), in: context))
        target.place(new, before: existing)
        #expect(source.sortedTasks == original)
        #expect(target.sortedTasks == [new, existing])
        target.place(new)
        try context.save()
        let fresh = ModelContext(container)
        let restored = try #require(try fresh.fetch(FetchDescriptor<Milestone>()).first { $0.uid == target.uid })
        #expect(restored.sortedTasks.map(\.uid) == [existing.uid, new.uid])
        #expect(restored.sortedTasks.last?.blocks.first?.uid == block.uid)
    }

    @Test func overnightBlockAppearsOnBothDaysButNotAfterMidnightEnd() throws {
        let day = Calendar.app.startOfDay(for: Date())
        let block = TimeBlock(start: day.addingTimeInterval(-3600), end: day.addingTimeInterval(3600))
        #expect(block.overlaps(day: day))
        #expect(block.overlaps(day: block.start))
        block.end = day
        #expect(!block.overlaps(day: day))
    }

    @Test func nextMilestoneSkipsFinishedAndUndated() {
        milestone("Completed", index: 0, dueIn: 1, tasksDone: [true, true])
        milestone("No deadline", index: 1, dueIn: nil, tasksDone: [false])
        milestone("Later", index: 2, dueIn: 20, tasksDone: [false])
        milestone("Soonest", index: 3, dueIn: 5, tasksDone: [true, false])
        #expect(project.nextMilestone?.title == "Soonest")
    }

    @Test func emptyMilestoneIsNotFinished() {
        let m = milestone("Empty", index: 0, dueIn: 3, tasksDone: [])
        #expect(!m.isFinished)
        #expect(project.nextMilestone?.title == "Empty")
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
