import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct MigrationTests {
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
