import SwiftUI
import AppKit

struct InstallerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        Window("Install Shipwright", id: "installer") {
            InstallerView()
                .frame(width: 500)
                .fixedSize(horizontal: false, vertical: true)
        }
        .windowResizability(.contentSize)
    }

    final class Delegate: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ n: Notification) { NSApp.activate() }
        func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    }
}
