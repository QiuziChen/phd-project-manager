import SwiftData
import SwiftUI

enum ProjectOrder {
    /// SwiftUI reports the gap in the visible list before removing the dragged row.
    @MainActor
    static func move(_ id: UUID, to gap: Int, in projects: [Project], context: ModelContext) throws {
        let slots = projects.indices.filter { !projects[$0].isArchived }
        var visible = slots.map { projects[$0] }
        guard (0...visible.count).contains(gap),
              let source = visible.firstIndex(where: { $0.uid == id }),
              gap != source, gap != source + 1 else { return }
        visible.move(fromOffsets: [source], toOffset: gap)

        // Keep archived projects in their original slots, even when normalizing old ranks.
        var ordered = projects
        for (slot, project) in zip(slots, visible) { ordered[slot] = project }
        let previous = ordered.map(\.sortIndex)
        for (index, project) in ordered.enumerated() where project.sortIndex != index {
            project.sortIndex = index
        }
        do {
            try context.save()
        } catch {
            // A full rollback would also discard any pending edits in the project details.
            for (project, rank) in zip(ordered, previous) { project.sortIndex = rank }
            throw error
        }
    }
}
