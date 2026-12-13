import AppKit
import SwiftUI
import UserNotifications

extension Notification.Name {
    static let plannerWillChangeStore = Notification.Name("plannerWillChangeStore")
}

struct StorageSettingsView: View {
    private var storage: PlannerStorage { .shared }

    var body: some View {
        Form {
            Section("Database folder") {
                Text(verbatim: storage.folder.path)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Open Folder") { NSWorkspace.shared.open(storage.folder) }
                    Button("Change Folder…") {
                        if let folder = PlannerStorage.chooseFolder(startingAt: storage.folder) {
                            changeFolder(folder)
                        }
                    }
                    Spacer()
                    Button("Use Default Folder") { changeFolder(storage.defaultFolder) }
                        .disabled(storage.folder.resolvingSymlinksInPath().path == storage.defaultFolder.resolvingSymlinksInPath().path)
                }
            }
            Text("Choose an empty folder to copy your data, or a folder containing data.store to open an existing database. The previous database stays in its original folder.")
                .font(.appCallout)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private func changeFolder(_ folder: URL) {
        guard folder.resolvingSymlinksInPath().path != storage.folder.resolvingSymlinksInPath().path else { return }
        let alert = NSAlert()
        let mode = PlannerStorage.destination(in: folder)
        let action: String
        switch mode {
        case .openExisting:
            alert.messageText = L10n.text("Open the database in this folder?")
            alert.informativeText = L10n.text("The data in this folder will be shown instead. Your current data will stay in its original folder. The databases will not be merged.")
            action = L10n.text("Open Existing Database")
        case .copyCurrent:
            alert.messageText = L10n.text("Copy your data to this folder?")
            alert.informativeText = L10n.text("Future changes will be saved here. The original database will be kept.")
            action = L10n.text("Copy and Switch")
        }
        alert.informativeText += "\n\n" + folder.path
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: L10n.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // A notification may have opened an editor while the folder dialog was on screen.
        if AppState.shared.confirmingBlock != nil || AppState.shared.showDailyReport ||
            NSApp.windows.contains(where: { $0.identifier?.rawValue == "main" && $0.attachedSheet != nil }) {
            let warning = NSAlert()
            warning.messageText = L10n.text("Finish editing in the main window before changing folders.")
            warning.runModal()
            return
        }

        do {
            NotificationCenter.default.post(name: .plannerWillChangeStore, object: nil)
            try storage.switchFolder(to: folder, mode: mode)
            if mode == .openExisting {
                if case .project = AppState.shared.selection { AppState.shared.selection = .today }
                UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                Persistence.migrateProjectColors()
            }
            NotificationService.shared.tick()
            NotificationService.shared.resync()
        } catch {
            let failure = NSAlert()
            failure.messageText = L10n.text("Could not change the database folder")
            failure.informativeText = error.localizedDescription
            failure.runModal()
        }
    }
}
