import SwiftUI
import ShipwrightCore

/// App-wide state: the FTL game catalog and user settings.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var catalog: GameCatalog?
    @Published private(set) var loadError: String?
    @Published private(set) var isLoading = false

    @Published var datPath: String = UserDefaults.standard.string(forKey: "ftlDatPath") ?? "" {
        didSet { UserDefaults.standard.set(datPath, forKey: "ftlDatPath") }
    }
    @Published var modsFolderPath: String = UserDefaults.standard.string(forKey: "modsFolderPath") ?? "" {
        didSet { UserDefaults.standard.set(modsFolderPath, forKey: "modsFolderPath") }
    }

    @Published var slipstreamCommand: String = UserDefaults.standard.string(forKey: "slipstreamCommand") ?? "" {
        didSet { UserDefaults.standard.set(slipstreamCommand, forKey: "slipstreamCommand") }
    }

    // MARK: user + agreement

    @Published var username: String = UserDefaults.standard.string(forKey: "username") ?? "" {
        didSet { UserDefaults.standard.set(username, forKey: "username") }
    }
    @Published private(set) var agreedVersion: Int = UserDefaults.standard.integer(forKey: "agreedLegalVersion")
    var agreedDate: Date? { UserDefaults.standard.object(forKey: "agreedLegalDate") as? Date }

    /// Agreed to the current Terms of Service + Privacy Policy and set a name. (Declining is never stored.)
    var hasAgreed: Bool {
        if ProcessInfo.processInfo.environment["SHIPWRIGHT_SNAPSHOT"] != nil { return true }
        return agreedVersion >= LegalDocument.version && !username.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func acceptTerms(username name: String) {
        username = name.trimmingCharacters(in: .whitespacesAndNewlines)
        agreedVersion = LegalDocument.version
        UserDefaults.standard.set(agreedVersion, forKey: "agreedLegalVersion")
        UserDefaults.standard.set(Date(), forKey: "agreedLegalDate")
    }

    private init() { reload() }

    static func cleanPath(_ raw: String) -> String { PathInput.clean(raw) }

    var slipstreamURL: URL? {
        let p = Self.cleanPath(slipstreamCommand)
        return p.isEmpty ? nil : URL(fileURLWithPath: p)
    }

    /// Run the configured Slipstream command. Returns a short description of what was started.
    @discardableResult
    func runSlipstream(mod: URL?) throws -> String {
        guard let url = slipstreamURL else { throw NSError(domain: "Shipwright", code: 1, userInfo: [NSLocalizedDescriptionKey: "No Slipstream command set in Settings."]) }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: "Shipwright", code: 2, userInfo: [NSLocalizedDescriptionKey: "Slipstream command not found: \(url.path)"])
        }
        // Shipwright only opens Slipstream; the user ticks mods and patches there.
        let args: [String] = []
        let dir = url.deletingLastPathComponent()
        let p = Process()
        p.currentDirectoryURL = dir
        let ext = url.pathExtension.lowercased()
        // modman.command only works inside Terminal (launched headless it asks Terminal via AppleScript,
        // which silently fails without Automation permission) — so run the jar beside it with Java directly.
        let jar: URL? = ext == "jar" ? url
            : FileManager.default.fileExists(atPath: dir.appendingPathComponent("modman.jar").path) ? dir.appendingPathComponent("modman.jar") : nil
        if ext == "app" {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-a", url.path] + (args.isEmpty ? [] : ["--args"] + args)
        } else if let jar {
            guard let java = Self.javaExecutable() else {
                throw NSError(domain: "Shipwright", code: 3, userInfo: [NSLocalizedDescriptionKey: "Slipstream needs Java, and none was found. Install Java (for example from adoptium.net), then try again."])
            }
            p.executableURL = java
            p.arguments = ["-jar", jar.path] + args
            p.currentDirectoryURL = jar.deletingLastPathComponent()
        } else {
            // some other script: open it the way a double-click would (in Terminal)
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = [url.path]
        }
        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("shipwright-slipstream.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let log = try FileHandle(forWritingTo: logURL)
        p.standardOutput = log
        p.standardError = log
        try p.run()
        // a broken launch (wrong Java, bad jar) exits almost immediately — report it instead of silence
        let deadline = Date().addingTimeInterval(1.5)
        while p.isRunning && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        if !p.isRunning && p.terminationStatus != 0 && p.executableURL?.lastPathComponent != "open" {
            let tail = (try? String(contentsOf: logURL, encoding: .utf8))?.split(separator: "\n").suffix(3).joined(separator: "\n") ?? ""
            throw NSError(domain: "Shipwright", code: 4, userInfo: [NSLocalizedDescriptionKey: "Slipstream quit straight away (exit \(p.terminationStatus)). \(tail)"])
        }
        if p.isRunning {
            let pid = p.processIdentifier
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                NSRunningApplication(processIdentifier: pid)?.activate()
            }
        }
        return "Opened Slipstream — tick \(mod?.lastPathComponent ?? "your ship") and press Patch."
    }

    /// The Java Slipstream's own launcher would use: java_home's pick, else whatever is on the PATH.
    static func javaExecutable() -> URL? {
        let q = Process(); let pipe = Pipe()
        q.executableURL = URL(fileURLWithPath: "/usr/libexec/java_home")
        q.standardOutput = pipe; q.standardError = FileHandle.nullDevice
        if (try? q.run()) != nil {
            q.waitUntilExit()
            let home = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let java = URL(fileURLWithPath: home).appendingPathComponent("bin/java")
            if q.terminationStatus == 0, FileManager.default.isExecutableFile(atPath: java.path) { return java }
        }
        for c in ["/opt/homebrew/opt/openjdk/bin/java", "/opt/homebrew/bin/java", "/usr/local/bin/java"]
            where FileManager.default.isExecutableFile(atPath: c) { return URL(fileURLWithPath: c) }
        return nil
    }

    var resolvedDatURL: URL? {
        if !datPath.isEmpty, let u = GameCatalog.resolveDat(URL(fileURLWithPath: datPath)) { return u }
        return GameCatalog.resolveDat(GameCatalog.defaultDatURL)
    }

    var modsFolder: URL? {
        let p = Self.cleanPath(modsFolderPath)
        return p.isEmpty ? nil : URL(fileURLWithPath: p)
    }

    func reload() {
        guard let url = resolvedDatURL else {
            catalog = nil
            loadError = "Couldn't find FTL's ftl.dat. Set its location in Settings (⌘,)."
            return
        }
        isLoading = true
        loadError = nil
        Task.detached(priority: .userInitiated) {
            do {
                let c = try GameCatalog(datURL: url)
                await MainActor.run { self.catalog = c; self.isLoading = false }
            } catch {
                await MainActor.run {
                    self.catalog = nil; self.isLoading = false
                    self.loadError = "Couldn't read \(url.path): \(error)"
                }
            }
        }
    }

    func chooseDat() {
        let p = NSOpenPanel()
        p.message = "Choose FTL.app or its ftl.dat"
        p.canChooseFiles = true; p.canChooseDirectories = true; p.allowsMultipleSelection = false
        p.treatsFilePackagesAsDirectories = true
        if p.runModal() == .OK, let u = p.url {
            datPath = u.path
            reload()
        }
    }

    func chooseSlipstream() {
        let p = NSOpenPanel()
        p.message = "Choose Slipstream's modman.command (or the Slipstream app / modman.jar)"
        p.canChooseFiles = true; p.canChooseDirectories = false; p.treatsFilePackagesAsDirectories = false
        if p.runModal() == .OK, let u = p.url { slipstreamCommand = u.path }
    }

    func chooseModsFolder() {
        let p = NSOpenPanel()
        p.message = "Choose Slipstream Mod Manager's mods folder"
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        if p.runModal() == .OK, let u = p.url { modsFolderPath = u.path }
    }

    /// Slot choices, from the game if loaded, otherwise the known vanilla ids.
    var slotChoices: [(id: String, label: String)] {
        if let c = catalog, !c.playerShips.isEmpty { return c.playerShips.map { ($0.blueprintName, $0.label) } }
        let bases = ["HARD": "Kestrel", "CIRCLE": "Engi", "FED": "Federation", "ENERGY": "Zoltan", "MANTIS": "Mantis",
                     "JELLY": "Slug", "ROCK": "Rock", "STEALTH": "Stealth", "CRYSTAL": "Crystal", "ANAEROBIC": "Lanius"]
        return bases.sorted { $0.value < $1.value }.flatMap { k, v in
            [("PLAYER_SHIP_\(k)", "\(v) A"), ("PLAYER_SHIP_\(k)_2", "\(v) B"), ("PLAYER_SHIP_\(k)_3", "\(v) C")]
        }
    }
}
