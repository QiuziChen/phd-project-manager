import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct ProjectOrderTests {
    private func sorted(_ context: ModelContext) throws -> [Project] {
        try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex)]))
    }

    @Test func reorderSurvivesReopeningAndPreservesProjectIdentity() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = ModelConfiguration(schema: Persistence.schema,
                                               url: directory.appendingPathComponent("data.store"))
        let originalID: UUID
        do {
            let store = try ModelContainer(for: Persistence.schema, configurations: [configuration])
            let context = store.mainContext
            let projects = ["A", "B", "C"].enumerated().map { index, title in
                Project(title: title, colorHex: Palette.colors[index], sortIndex: index)
            }
            for project in projects { context.insert(project) }
            originalID = projects[0].uid
            let milestone = Milestone(title: "Draft", sortIndex: 0)
            let task = TaskItem(title: "Proofread", sortIndex: 0)
            context.insert(milestone)
            context.insert(task)
            milestone.project = projects[0]
            task.milestone = milestone
            try context.save()

            try ProjectOrder.move(originalID, to: 3, in: projects, context: context)
            #expect(try sorted(context).map(\.title) == ["B", "C", "A"])
            try ProjectOrder.move(projects[2].uid, to: 0, in: sorted(context), context: context)
            #expect(!context.hasChanges)
        }

        let reopened = try ModelContainer(for: Persistence.schema, configurations: [configuration])
        let saved = try sorted(reopened.mainContext)
        #expect(saved.map(\.title) == ["C", "B", "A"])
        let moved = try #require(saved.last)
        #expect(moved.uid == originalID && moved.colorHex == Palette.colors[0])
        #expect(moved.allTasks.map(\.title) == ["Proofread"])
    }

    @Test func deletingTheSelectedProjectUsesTheFirstRemainingVisibleProject() throws {
        let store = try Persistence.makeInMemoryContainer()
        let state = AppState()
        let projects = ["Archived", "B", "A"].enumerated().map { index, title in
            Project(title: title, colorHex: Palette.colors[index], sortIndex: index)
        }
        projects[0].isArchived = true
        for project in projects { store.mainContext.insert(project) }
        try store.mainContext.save()
        let selected = SidebarItem.project(projects[2].persistentModelID)
        state.selection = selected
        state.selectAfterDeleting(projects[1], from: projects)
        #expect(state.selection == selected)
        state.selectAfterDeleting(projects[2], from: projects)
        #expect(state.selection == .project(projects[1].persistentModelID))
        state.selectAfterDeleting(projects[1], from: Array(projects.prefix(2)))
        #expect(state.selection == .today)
    }

    @Test func movesCountVisibleRowsAndIgnoreInvalidDrops() throws {
        let store = try Persistence.makeInMemoryContainer()
        let context = store.mainContext
        let projects = ["A", "Archived", "B", "C"].enumerated().map { index, title in
            Project(title: title, colorHex: Palette.colors[index], sortIndex: index * 2)
        }
        projects[1].isArchived = true
        for project in projects { context.insert(project) }
        try context.save()
        let id = projects[0].uid
        for (item, gap) in [(id, -1), (id, 0), (id, 1), (id, 4), (projects[1].uid, 0), (UUID(), 0)] {
            try ProjectOrder.move(item, to: gap, in: projects, context: context)
        }
        #expect(try sorted(context).map(\.sortIndex) == [0, 2, 4, 6])
        try ProjectOrder.move(id, to: 2, in: projects, context: context)
        let moved = try sorted(context)
        #expect(moved.map(\.title) == ["B", "Archived", "A", "C"])
        #expect(moved.map(\.sortIndex) == [0, 1, 2, 3])
    }
}
