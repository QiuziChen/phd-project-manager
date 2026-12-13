import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PhDProjectManager

@MainActor
struct PlannerStorageTests {
    private struct ProjectTitle: View {
        @Query var projects: [Project]
        var body: some View { Text(verbatim: projects.first?.title ?? "–").fixedSize() }
    }

    @Test func openViewsFollowTheActiveDatabase() async throws {
        let name = "PlannerStorageTests-\(UUID().uuidString)"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        let defaults = try #require(UserDefaults(suiteName: name))
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        let other = root.appendingPathComponent("second", isDirectory: true)
        let storage = try PlannerStorage.open(defaultFolder: root, defaults: defaults)
        let before = storage.container.mainContext
        before.insert(Project(title: "A", colorHex: Palette.colors[0], sortIndex: 0))
        try before.save()
        let host = NSHostingView(rootView: ProjectTitle().modifier(ActiveDatabase(storage: storage)))
        let width = host.fittingSize.width
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        try storage.switchFolder(to: other, mode: .copyCurrent)
        let project = try #require(storage.container.mainContext.fetch(FetchDescriptor<Project>()).first)
        project.title = "Title in the new database"
        try storage.container.mainContext.save()
        for _ in 0..<20 where host.fittingSize.width <= width { try await Task.sleep(for: .milliseconds(25)) }
        #expect(host.fittingSize.width > width)
        try storage.switchFolder(to: root, mode: .openExisting)
        for _ in 0..<20 where host.fittingSize.width != width { try await Task.sleep(for: .milliseconds(25)) }
        #expect(host.fittingSize.width == width)
    }

    @Test func upgradeFindsTheOriginalDatabaseWithoutALocationPreference() throws {
        try withFolders { base, _, defaults in
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            try autoreleasepool {
                let schema = Schema([Project.self, Milestone.self, TaskItem.self, TimeBlock.self])
                let url = base.appendingPathComponent("data.store")
                let db = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
                db.mainContext.insert(Project(title: "Legacy", colorHex: Palette.colors[0], sortIndex: 0))
                try db.mainContext.save()
            }
            let storage = try PlannerStorage.open(defaultFolder: base, defaults: defaults)
            #expect(try storage.container.mainContext.fetch(FetchDescriptor<Project>()).first?.title == "Legacy")
            #expect(try storage.container.mainContext.fetchCount(FetchDescriptor<ReviewNote>()) == 0)
        }
    }

    private func withFolders(_ test: (URL, URL, UserDefaults) throws -> Void) throws {
        let name = "PlannerStorageTests-\(UUID().uuidString)"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        let defaults = try #require(UserDefaults(suiteName: name))
        let other = root.appendingPathComponent("研究 数据", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        try autoreleasepool {
            try test(root.appendingPathComponent("default", isDirectory: true), other, defaults)
        }
    }

    @Test func migratingLiveStoreKeepsPendingEditsRelationsAndNotes() throws {
        try withFolders { base, other, defaults in
            let uid: UUID
            do {
                let storage = try PlannerStorage.open(defaultFolder: base, defaults: defaults)
                let original = storage.container
                let context = original.mainContext
                let project = Project(title: "Current", colorHex: Palette.colors[1], sortIndex: 8)
                let milestone = Milestone(title: "Study", sortIndex: 2)
                let task = TaskItem(title: "Run", sortIndex: 3)
                let now = Date()
                context.insert(project)
                context.insert(milestone)
                context.insert(task)
                milestone.project = project
                task.milestone = milestone
                let event = try #require(Scheduler.schedule(task, start: now.addingTimeInterval(-1200), end: now, in: context))
                event.actualStart = event.start
                event.actualEnd = event.end
                event.status = .completed
                event.progressNote = "Verified"
                uid = event.uid
                try context.save()
                project.notes = "Pending change"
                context.insert(ReviewNote(periodRaw: "week", periodStart: now, text: "Review"))
                try storage.switchFolder(to: other, mode: .copyCurrent)
                #expect(storage.container !== original)
                let copied = try #require(storage.container.mainContext.fetch(FetchDescriptor<Project>()).first)
                #expect(copied.notes == "Pending change" && copied.sortIndex == 8)
                #expect(copied.allTasks.first?.blocks.first?.uid == uid)
                copied.title = "New location only"
                try storage.container.mainContext.save()
            }
            let reopened = try PlannerStorage.open(defaultFolder: base, defaults: defaults)
            #expect(reopened.folder.path == other.path)
            let db = reopened.container.mainContext
            let event = try #require(db.fetch(FetchDescriptor<TimeBlock>()).first)
            #expect(event.uid == uid && event.progressNote == "Verified" && event.actualDuration == 1200)
            #expect(event.task?.project?.title == "New location only")
            #expect(try db.fetch(FetchDescriptor<ReviewNote>()).first?.text == "Review")
            try reopened.switchFolder(to: base, mode: .openExisting)
            #expect(try reopened.container.mainContext.fetch(FetchDescriptor<Project>()).first?.title == "Current")
            #expect(try PlannerStorage.open(defaultFolder: base, defaults: defaults).folder.path == base.path)
        }
    }

    @Test func invalidOccupiedAndMissingDestinationsDoNotChangeTheActiveStore() throws {
        try withFolders { base, other, defaults in
            let storage = try PlannerStorage.open(defaultFolder: base, defaults: defaults)
            let original = storage.container
            let file = other.appendingPathComponent("data.store")
            #expect(throws: Error.self) { try storage.switchFolder(to: other, mode: .openExisting) }
            #expect(!FileManager.default.fileExists(atPath: file.path))
            let sidecar = other.appendingPathComponent("data.store-wal")
            try Data().write(to: sidecar)
            #expect(throws: Error.self) { try storage.switchFolder(to: other, mode: .copyCurrent) }
            try FileManager.default.removeItem(at: sidecar)
            let contents = Data("unrelated file".utf8)
            try contents.write(to: file)
            #expect(throws: Error.self) { try storage.switchFolder(to: other, mode: .copyCurrent) }
            #expect(throws: Error.self) { try storage.switchFolder(to: other, mode: .openExisting) }
            #expect(try Data(contentsOf: file) == contents)
            #expect(storage.container === original)
            #expect(try PlannerStorage.open(defaultFolder: base, defaults: defaults).folder.path == base.path)
        }
    }

    @Test func recoveryNeverCreatesAnEmptyReplacement() throws {
        try withFolders { base, other, defaults in
            try autoreleasepool {
                let storage = try PlannerStorage.open(defaultFolder: base, defaults: defaults)
                storage.container.mainContext.insert(Project(title: "Still here", colorHex: Palette.colors[0], sortIndex: 0))
                try storage.switchFolder(to: other, mode: .copyCurrent)
            }
            let moved = other.deletingLastPathComponent().appendingPathComponent("Moved", isDirectory: true)
            try FileManager.default.moveItem(at: other, to: moved)
            #expect(throws: Error.self) { try PlannerStorage.open(defaultFolder: base, defaults: defaults) }
            #expect(!FileManager.default.fileExists(atPath: other.path))
            let recovered = try PlannerStorage.open(defaultFolder: base, defaults: defaults, recoveryFolder: moved)
            #expect(try recovered.container.mainContext.fetch(FetchDescriptor<Project>()).first?.title == "Still here")
            #expect(try PlannerStorage.open(defaultFolder: base, defaults: defaults).folder.path == moved.path)
        }
    }
}
