import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct MigrationTests {
    @Test func openingLegacyEventsPreservesPartialAndExtendedWork() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PhDPMEvents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("data.store")
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        let end = start.addingTimeInterval(3600)
        do {
            let oldSchema = Schema([LegacyEvents.TaskItem.self, LegacyEvents.TimeBlock.self])
            let old = try ModelContainer(for: oldSchema, configurations: [ModelConfiguration(schema: oldSchema, url: url)])
            let context = old.mainContext
            let task = LegacyEvents.TaskItem()
            context.insert(task)
            task.completedAt = start.addingTimeInterval(25 * 60)
            for status in ["completed", "extended", "cancelled"] {
                let block = LegacyEvents.TimeBlock()
                context.insert(block)
                block.start = start
                block.end = end
                block.statusRaw = status
                block.task = task
            }
            let orphan = LegacyEvents.TimeBlock()
            orphan.start = start
            orphan.end = end
            context.insert(orphan)
            try context.save()
        }
        let current = try ModelContainer(for: Persistence.schema, configurations: [ModelConfiguration(schema: Persistence.schema, url: url)])
        let task = try #require(current.mainContext.fetch(FetchDescriptor<TaskItem>()).first)
        #expect(task.blocks.count == 3)
        #expect(task.blocks.allSatisfy { $0.actualStart == nil && $0.actualEnd == nil && $0.progressNote.isEmpty })
        #expect(task.blocks.allSatisfy { $0.standaloneTitle == nil && !$0.isStandalone })
        let orphan = try #require(current.mainContext.fetch(FetchDescriptor<TimeBlock>()).first { $0.task == nil })
        #expect(!orphan.isStandalone && !orphan.canReview && !orphan.isAwaiting())
        #expect(task.actualDuration == 85 * 60)
        Scheduler.uncomplete(task)
        #expect(task.actualDuration == 85 * 60)
        try current.mainContext.save()
    }

    /// A pre-notes database preserves projects and accepts new review notes.
    @Test func openingPreNotesStoreKeepsData() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhDPMMigration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("data.store")

        do {
            let oldSchema = Schema([Project.self, Milestone.self, TaskItem.self, TimeBlock.self])
            let old = try ModelContainer(for: oldSchema, configurations: [ModelConfiguration(schema: oldSchema, url: url)])
            let ctx = ModelContext(old)
            ctx.insert(Project(title: "Legacy project", colorHex: Palette.colors[0], sortIndex: 0))
            try ctx.save()
        }

        let schema = Persistence.schema
        let new = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let ctx = ModelContext(new)
        #expect(try ctx.fetch(FetchDescriptor<Project>()).map(\.title) == ["Legacy project"])

        let week = StatsPeriod.week.interval(containing: Date())
        #expect(ReviewNoteStore.save("Post-migration note", for: .week, in: week, context: ctx) != nil)
        #expect(try ctx.fetchCount(FetchDescriptor<ReviewNote>()) == 1)
    }
}

/// Pre-event schemas have no stored actual times or progress note.
enum LegacyEvents {
    @Model final class TaskItem {
        var uid: UUID = UUID()
        var title: String = ""
        var notes: String = ""
        var estimatedMinutes: Int = 60
        var manualDue: Date?
        var completedAt: Date?
        var createdAt: Date = Date()
        var sortIndex: Int = 0
        @Relationship(deleteRule: .cascade, inverse: \TimeBlock.task) var blocks: [TimeBlock] = []
        init() {}
    }

    @Model final class TimeBlock {
        var uid: UUID = UUID()
        var start: Date = Date()
        var end: Date = Date()
        var statusRaw: String = "planned"
        var isExtension: Bool = false
        var respondedAt: Date?
        var task: TaskItem?
        init() {}
    }
}
