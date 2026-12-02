import AppKit

/// Installs the Shipwright.app bundled inside this installer into /Applications.
///
/// - Fresh install: copy the app and erase Shipwright's settings, so it opens to the setup screen.
/// - Update: replace the app only; settings (name, game/mods paths, Slipstream, hotkeys) are kept.
/// Ship files and exported mods live in the user's own folders and are never touched.
enum Installer {
    static let bundleID = "com.mypenjustbroke.Shipwright"

    /// Overridable for testing: INSTALLER_TARGET_DIR (default /Applications), INSTALLER_PREFS_DOMAIN.
    static var targetDir: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["INSTALLER_TARGET_DIR"] ?? "/Applications", isDirectory: true)
    }
    static var prefsDomain: String { ProcessInfo.processInfo.environment["INSTALLER_PREFS_DOMAIN"] ?? bundleID }
    static var destination: URL { targetDir.appendingPathComponent("Shipwright.app") }

    /// The app this installer carries (Contents/Resources/Shipwright.app), or INSTALLER_PAYLOAD for testing.
    static var payload: URL? {
        if let p = ProcessInfo.processInfo.environment["INSTALLER_PAYLOAD"] { return URL(fileURLWithPath: p) }
        let u = Bundle.main.resourceURL?.appendingPathComponent("Shipwright.app")
        return u.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    struct Version: Comparable, CustomStringConvertible {
        var short: String, build: Int
        init(short: String, build: Int) { self.short = short; self.build = build }
        init?(app: URL) {
            guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { return nil }
            short = info["CFBundleShortVersionString"] as? String ?? "?"
            build = Int(info["CFBundleVersion"] as? String ?? "") ?? 0
        }
        static func < (a: Version, b: Version) -> Bool {
            switch a.short.compare(b.short, options: .numeric) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame: return a.build < b.build
            }
        }
        var description: String { "\(short) (build \(build))" }
    }

    static var installedVersion: Version? {
        FileManager.default.fileExists(atPath: destination.path) ? Version(app: destination) : nil
    }

    enum Mode { case fresh, update }

    enum Failure: LocalizedError {
        case noPayload, stillRunning, cancelled, copy(String)
        var errorDescription: String? {
            switch self {
            case .noPayload: return "This installer is missing its copy of Shipwright. Download it again."
            case .stillRunning: return "Shipwright is still open. Save your work and quit it, then click the button again."
            case .cancelled: return "Installation was cancelled."
            case .copy(let s): return "Couldn't copy Shipwright into Applications: \(s)"
            }
        }
    }

    // MARK: steps

    /// Ask a running Shipwright to quit and wait for it (it may be showing a save prompt).
    /// Only copies running from the app being replaced are closed — never another Shipwright elsewhere.
    static func quitRunningShipwright(timeout: TimeInterval = 20) async throws {
        let dest = destination.resolvingSymlinksInPath().standardizedFileURL
        func running() -> [NSRunningApplication] {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == dest }
        }
        guard !running().isEmpty else { return }
        running().forEach { $0.terminate() }
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if running().isEmpty { return }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw Failure.stillRunning
    }

    /// Copy the payload over the destination: staged next to it, then swapped in.
    static func placeApp() throws {
        guard let src = payload else { throw Failure.noPayload }
        let fm = FileManager.default
        let dest = destination
        do {
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            let staging = targetDir.appendingPathComponent(".Shipwright-installing-\(UUID().uuidString).app")
            try fm.copyItem(at: src, to: staging)
            stripQuarantine(staging)
            if fm.fileExists(atPath: dest.path) {
                _ = try fm.replaceItemAt(dest, withItemAt: staging)
            } else {
                try fm.moveItem(at: staging, to: dest)
            }
        } catch let e as CocoaError where e.code == .fileWriteNoPermission || e.code == .fileWriteVolumeReadOnly {
            try placeAppAsAdmin(src: src, dest: dest)
        } catch {
            throw Failure.copy(error.localizedDescription)
        }
        register(dest)
    }

    /// Fallback when the account can't write to /Applications: ask for an admin password.
    private static func placeAppAsAdmin(src: URL, dest: URL) throws {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let sh = "rm -rf \(q(dest.path)) && /usr/bin/ditto \(q(src.path)) \(q(dest.path)) && /usr/bin/xattr -dr com.apple.quarantine \(q(dest.path))"
        let script = "do shell script \"\(sh.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        if let err {
            if (err[NSAppleScript.errorNumber] as? Int) == -128 { throw Failure.cancelled }
            throw Failure.copy(err[NSAppleScript.errorMessage] as? String ?? "permission denied")
        }
    }

    /// The user already chose to open this installer, so the copy it installs shouldn't be quarantined again.
    private static func stripQuarantine(_ app: URL) {
        run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
    }

    private static func register(_ app: URL) {
        run("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", ["-f", app.path])
    }

    /// Erase Shipwright's settings so it starts at the setup screen. Never touches ship files or mods.
    static func resetSettings() {
        run("/usr/bin/defaults", ["delete", prefsDomain])
        let lib = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        try? FileManager.default.removeItem(at: lib.appendingPathComponent("Saved Application State/\(prefsDomain).savedState"))
        // "Open Recent" list
        let recents = lib.appendingPathComponent("Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments")
        for f in (try? FileManager.default.contentsOfDirectory(atPath: recents.path)) ?? []
        where f.lowercased().hasPrefix(prefsDomain.lowercased() + ".sfl") {
            try? FileManager.default.removeItem(at: recents.appendingPathComponent(f))
        }
    }

    static func install(_ mode: Mode, progress: @escaping @MainActor (String) -> Void) async throws {
        await progress("Closing Shipwright…")
        try await quitRunningShipwright()
        await progress("Copying Shipwright to Applications…")
        try placeApp()
        if mode == .fresh {
            await progress("Clearing settings…")
            resetSettings()
        }
    }

    static func launchInstalled() {
        NSWorkspace.shared.openApplication(at: destination, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus } catch { return -1 }
    }
}
