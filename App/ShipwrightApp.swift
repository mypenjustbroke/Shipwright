import SwiftUI
import ShipwrightCore

@main
struct ShipwrightApp: App {
    @StateObject private var app = AppModel.shared

    init() { SnapshotMode.runIfRequested() }

    var body: some Scene {
        DocumentGroup(newDocument: ShipDocument()) { file in
            EditorView(document: file.$document)
                .environmentObject(app)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .commands {
            CommandGroup(after: .saveItem) {
                ExportCommands()
            }
        }

        Settings {
            SettingsView().environmentObject(app)
        }
    }
}

/// File ▸ Export menu items, routed to the focused editor window.
struct ExportCommands: View {
    @FocusedValue(\.exportActions) var actions

    var body: some View {
        Button("Export .ftl Mod…") { actions?.exportFile() }
            .keyboardShortcut("e", modifiers: [.command])
            .disabled(actions == nil)
        Button("Export to Mods Folder") { actions?.exportToMods() }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(actions == nil)
    }
}

struct ExportActions {
    var exportFile: () -> Void
    var exportToMods: () -> Void
}

private struct ExportActionsKey: FocusedValueKey { typealias Value = ExportActions }

extension FocusedValues {
    var exportActions: ExportActions? {
        get { self[ExportActionsKey.self] }
        set { self[ExportActionsKey.self] = newValue }
    }
}
