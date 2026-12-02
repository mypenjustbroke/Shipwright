import SwiftUI
import ShipwrightCore

@main
struct ShipwrightApp: App {
    @StateObject private var app = AppModel.shared
    @NSApplicationDelegateAdaptor(ShipwrightAppDelegate.self) private var delegate

    init() {
        // exported mod descriptions credit the version that built them
        Ship.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        SnapshotMode.runIfRequested()
    }

    var body: some Scene {
        DocumentGroup(newDocument: ShipDocument()) { file in
            EditorView(document: file.$document)
                .environmentObject(app)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Shipwright") { AboutWindow.show() }
            }
            CommandGroup(after: .saveItem) {
                Divider()
                HotkeyMenuItems(group: "Ship")
            }
            CommandMenu("Tools") { HotkeyMenuItems(group: "Tools") }
            CommandGroup(after: .help) {
                Button("Terms of Service") { LegalWindows.show(.terms) }
                Button("Privacy Policy") { LegalWindows.show(.privacy) }
            }
            CommandGroup(after: .toolbar) {
                HotkeyMenuItems(group: "Views")
                Divider()
                HotkeyMenuItems(group: "Canvas")
            }
        }

        Settings {
            TabView {
                SettingsView().environmentObject(app)
                    .tabItem { Label("General", systemImage: "gearshape") }
                ShortcutsSettingsView()
                    .frame(width: 560, height: 620)
                    .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            }
        }
    }
}

