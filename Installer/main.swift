import AppKit

// Headless modes for testing (no window is ever shown):
//   INSTALLER_HEADLESS=fresh|update   run the install and print the result
//   INSTALLER_SNAPSHOT=<dir>          render each screen of the installer to PNGs
let env = ProcessInfo.processInfo.environment
if let m = env["INSTALLER_HEADLESS"] {
    let done = DispatchSemaphore(value: 0)
    var code: Int32 = 0
    Task {
        do {
            try await Installer.install(m == "fresh" ? .fresh : .update) { print($0) }
            print("OK \(Installer.installedVersion?.description ?? "?")")
        } catch { print("FAILED \(error.localizedDescription)"); code = 1 }
        done.signal()
    }
    while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    exit(code)
} else if let dir = env["INSTALLER_SNAPSHOT"] {
    MainActor.assumeIsolated {
        NSApplication.shared.setActivationPolicy(.prohibited)
        InstallerSnapshots.render(to: URL(fileURLWithPath: dir))
    }
    exit(0)
} else {
    InstallerApp.main()
}
