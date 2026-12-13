import CoreData
import SQLite3
import SwiftData
import SwiftUI
import UserNotifications

/// The directory preference must be readable before the database is open.
@MainActor
@Observable
final class PlannerStorage {
    private static let folderKey = "plannerStorageDirectory"
    static let shared = launch()
    let defaultFolder: URL
    private let defaults: UserDefaults
    private(set) var container: ModelContainer

    var folder: URL {
        guard let configuration = container.configurations.first, !configuration.isStoredInMemoryOnly else {
            return defaultFolder
        }
        return configuration.url.deletingLastPathComponent()
    }

    enum Destination {
        case copyCurrent
        case openExisting
    }

    enum StorageError: LocalizedError {
        case missing, invalid, occupied, failedCopy, unavailable

        var errorDescription: String? {
            switch self {
            case .missing: L10n.text("Cannot find data.store. Reconnect the drive or choose the folder containing your database.")
            case .invalid: L10n.text("The selected file is not a valid PhD Project Manager database.")
            case .occupied: L10n.text("The destination already contains database files. Choose a different folder.")
            case .failedCopy: L10n.text("Could not copy and verify the database. Check free space and folder permissions.")
            case .unavailable: L10n.text("The database is busy or not writable. Check folder permissions and try again.")
            }
        }
    }

    private init(defaultFolder: URL, defaults: UserDefaults, container: ModelContainer) {
        self.defaultFolder = defaultFolder
        self.defaults = defaults
        self.container = container
    }

    private static func file(in folder: URL) -> URL { folder.appendingPathComponent("data.store") }

    static func destination(in folder: URL) -> Destination {
        FileManager.default.fileExists(atPath: file(in: folder).path) ? .openExisting : .copyCurrent
    }

    /// Only the first launch can create an empty store. A missing configured store needs recovery.
    static func open(defaultFolder: URL, defaults: UserDefaults, recoveryFolder: URL? = nil) throws -> PlannerStorage {
        let saved = defaults.string(forKey: folderKey)
        if recoveryFolder == nil, let saved, !saved.hasPrefix("/") { throw StorageError.missing }
        let directory = recoveryFolder ?? saved.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultFolder
        let url = file(in: directory)
        if saved == nil, recoveryFolder == nil, destination(in: directory) == .copyCurrent {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try requireUnused(url)
        } else {
            try checkExisting(url)
        }
        let db = try makeContainer(at: url)
        defaults.set(directory.path, forKey: folderKey)
        return PlannerStorage(defaultFolder: defaultFolder, defaults: defaults, container: db)
    }

    func switchFolder(to directory: URL, mode: Destination) throws {
        let url = Self.file(in: directory)
        if directory.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path { return }
        try container.mainContext.save()
        switch mode {
        case .openExisting:
            try Self.checkExisting(url)
        case .copyCurrent:
            if directory == defaultFolder {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try Self.copyDatabase(from: Self.file(in: folder), to: url)
        }
        // The old container stays active until opening and reading the new store both succeed.
        let next = try Self.makeContainer(at: url)
        defaults.set(directory.path, forKey: Self.folderKey)
        container = next
    }

    private static func makeContainer(at url: URL) throws -> ModelContainer {
        let config = ModelConfiguration(schema: Persistence.schema, url: url)
        let db = try ModelContainer(for: Persistence.schema, configurations: [config])
        let context = db.mainContext
        _ = try context.fetchCount(FetchDescriptor<Project>())
        _ = try context.fetchCount(FetchDescriptor<Milestone>())
        _ = try context.fetchCount(FetchDescriptor<TaskItem>())
        _ = try context.fetchCount(FetchDescriptor<TimeBlock>())
        _ = try context.fetchCount(FetchDescriptor<ReviewNote>())
        return db
    }

    private static func checkExisting(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw StorageError.missing }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, (info.fileSize ?? 0) > 0 else { throw StorageError.invalid }
        try verifySQLite(at: url)
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: url, options: [NSReadOnlyPersistentStoreOption: true])
        guard let hashes = metadata[NSStoreModelVersionHashesKey] as? [String: Data],
              ["Project", "Milestone", "TaskItem", "TimeBlock"].allSatisfy({ hashes[$0] != nil })
        else { throw StorageError.invalid }
    }

    private static func requireUnused(_ url: URL) throws {
        for suffix in ["", "-wal", "-shm", "-journal"] where FileManager.default.fileExists(atPath: url.path + suffix) {
            throw StorageError.occupied
        }
    }

    /// Capture committed WAL pages in a single file. Publish only a complete, checked snapshot.
    private static func copyDatabase(from source: URL, to target: URL) throws {
        try requireUnused(target)
        let fm = FileManager.default
        let scratch = target.deletingLastPathComponent().appendingPathComponent(".planner-\(UUID().uuidString)")
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        let snapshot = file(in: scratch)
        try snapshotDatabase(from: source, to: snapshot)
        try checkExisting(snapshot)
        try requireUnused(target)
        try fm.moveItem(at: snapshot, to: target)
    }

    private static func snapshotDatabase(from source: URL, to destination: URL) throws {
        var reader: OpaquePointer?
        var writer: OpaquePointer?
        defer { sqlite3_close(writer); sqlite3_close(reader) }
        guard sqlite3_open_v2(source.path, &reader, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              sqlite3_busy_timeout(reader, 1500) == SQLITE_OK,
              sqlite3_open_v2(destination.path, &writer, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let backup = sqlite3_backup_init(writer, "main", reader, "main") else { throw StorageError.failedCopy }
        let step = sqlite3_backup_step(backup, -1)
        guard sqlite3_backup_finish(backup) == SQLITE_OK, step == SQLITE_DONE,
              sqlite3_exec(writer, "PRAGMA journal_mode=DELETE", nil, nil, nil) == SQLITE_OK
        else { throw StorageError.failedCopy }
    }

    private static func verifySQLite(at url: URL) throws {
        var reader: OpaquePointer?
        var check: OpaquePointer?
        defer { sqlite3_finalize(check); sqlite3_close(reader) }
        // WAL stores need permission to open their sidecars even for a read-only query.
        // Never pass SQLITE_OPEN_CREATE for an existing database.
        guard sqlite3_open_v2(url.path, &reader, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              sqlite3_db_readonly(reader, "main") == 0,
              sqlite3_busy_timeout(reader, 1500) == SQLITE_OK else { throw StorageError.unavailable }
        guard sqlite3_prepare_v2(reader, "PRAGMA quick_check", -1, &check, nil) == SQLITE_OK,
              sqlite3_step(check) == SQLITE_ROW, let result = sqlite3_column_text(check, 0),
              String(cString: result) == "ok" else {
            if [SQLITE_BUSY, SQLITE_LOCKED, SQLITE_READONLY].contains(sqlite3_errcode(reader)) {
                throw StorageError.unavailable
            }
            throw StorageError.invalid
        }
    }

    private static func launch() -> PlannerStorage {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhDProjectManager", isDirectory: true)
        if Persistence.isRunningTests {
            return PlannerStorage(defaultFolder: base, defaults: .standard, container: try! Persistence.makeInMemoryContainer())
        }
        var selected: URL?
        while true {
            do {
                let storage = try open(defaultFolder: base, defaults: .standard, recoveryFolder: selected)
                if selected != nil { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
                return storage
            }
            catch {
                NSApp.activate()
                let alert = NSAlert()
                alert.messageText = L10n.text("Could not open the database")
                let path = selected?.path ?? UserDefaults.standard.string(forKey: folderKey) ?? base.path
                alert.informativeText = path + "\n\n" + error.localizedDescription
                alert.addButton(withTitle: L10n.text("Retry"))
                alert.addButton(withTitle: L10n.text("Locate Database…"))
                alert.addButton(withTitle: L10n.text("Quit"))
                switch alert.runModal() {
                case .alertFirstButtonReturn: continue
                case .alertSecondButtonReturn:
                    if let folder = chooseFolder(startingAt: base, existingOnly: true) { selected = folder }
                default: exit(EXIT_FAILURE)
                }
            }
        }
    }

    static func chooseFolder(startingAt directory: URL, existingOnly: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = !existingOnly
        panel.directoryURL = directory
        panel.message = existingOnly ? L10n.text("Choose the folder containing data.store.")
            : L10n.text("Choose a folder for your project database.")
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// Remount queries and view-local model selections together, including those in desktop widgets.
struct ActiveDatabase: ViewModifier {
    var storage: PlannerStorage = .shared

    func body(content: Content) -> some View {
        let db = storage.container
        content.modelContainer(db).id(ObjectIdentifier(db))
    }
}
