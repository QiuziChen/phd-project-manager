import SwiftUI
import AppKit
import SwiftData
import Observation

enum SidebarItem: Hashable {
    case today
    case calendar
    case timeline
    case stats
    case project(PersistentIdentifier)
}

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var selection: SidebarItem? = .today
    var calendar = CalendarNavigation()
    /// The block selected for review from a notification or the app.
    var confirmingBlock: TimeBlock?
    var showDailyReport = false
    /// Updated every 30 seconds for time-dependent status labels.
    var now = Date()

    var awaitingCount = 0
    @ObservationIgnored private var mainWindow: NSWindow?

    var windowTitle: String {
        selection == .calendar ? calendar.title : "PhD Project Manager"
    }

    func updateWindowTitle() {
        mainWindow?.title = windowTitle
    }

    func openBlock(_ block: TimeBlock) {
        selection = .today
        confirmingBlock = block
        bringToFront()
    }

    func toggleMainWindowFullScreen() {
        bringToFront()
        mainWindow?.toggleFullScreen(nil)
    }

    func bringToFront() {
        if mainWindow == nil {
            let root = RootView()
                .environment(self)
                .appLanguage()
                .modelContainer(Persistence.container)
                .frame(minWidth: 960, minHeight: 620)
            let window = NSWindow(contentViewController: NSHostingController(rootView: root))
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.collectionBehavior = [.fullScreenPrimary]
            window.identifier = NSUserInterfaceItemIdentifier("main")
            window.title = windowTitle
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 1180, height: 760))
            window.center()
            if !Persistence.isRunningTests { window.setFrameAutosaveName("PhDProjectManagerMain") }
            mainWindow = window
        }
        NSApp.activate()
        if mainWindow?.isMiniaturized == true { mainWindow?.deminiaturize(nil) }
        mainWindow?.makeKeyAndOrderFront(nil)
        // If macOS declines the activation request (menu bar apps often are), still show the window.
        mainWindow?.orderFrontRegardless()
    }
}

enum Persistence {
    /// Test hosts use an in-memory database.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static let schema = Schema([Project.self, Milestone.self, TaskItem.self, TimeBlock.self, ReviewNote.self])

    /// Move projects from the original colors to the validated palette (runs once; idempotent).
    @MainActor static func migrateProjectColors(in modelContext: ModelContext? = nil) {
        let context = modelContext ?? container.mainContext
        let projects = (try? context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        let colors = Palette.migrated(projects.map(\.colorHex))
        var changed = false
        for (project, color) in zip(projects, colors) where project.colorHex != color {
            project.colorHex = color
            changed = true
        }
        if changed { try? context.save() }
    }

    /// In-memory container for tests and previews.
    @MainActor static func makeInMemoryContainer() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    @MainActor static let container: ModelContainer = {
        if isRunningTests, let memory = try? makeInMemoryContainer() { return memory }
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhDProjectManager", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = ModelConfiguration(schema: schema, url: dir.appendingPathComponent("data.store"))
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }()
}
