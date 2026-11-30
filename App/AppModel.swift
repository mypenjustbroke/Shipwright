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
    /// "open" = just launch Slipstream; "patch" = patch the new mod and start FTL.
    @Published var slipstreamMode: String = UserDefaults.standard.string(forKey: "slipstreamMode") ?? "open" {
        didSet { UserDefaults.standard.set(slipstreamMode, forKey: "slipstreamMode") }
    }

    // MARK: user + agreement

    @Published var username: String = UserDefaults.standard.string(forKey: "username") ?? "" {
        didSet { UserDefaults.standard.set(username, forKey: "username") }
    }
    @Published private(set) var agreedVersion: Int = UserDefaults.standard.integer(forKey: "agreedLegalVersion")
    var agreedDate: Date? { UserDefaults.standard.object(forKey: "agreedLegalDate") as? Date }

    /// Agreed to the current Terms of Use + Privacy Policy and set a name. (Declining is never stored.)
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
        var args: [String] = []
        let patching = slipstreamMode == "patch" && mod != nil
        if patching, let mod { args = ["--patch", mod.lastPathComponent, "--runftl"] }
        let p = Process()
        p.currentDirectoryURL = url.deletingLastPathComponent()
        switch url.pathExtension.lowercased() {
        case "app":
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-a", url.path] + (args.isEmpty ? [] : ["--args"] + args)
        case "jar":
            p.executableURL = URL(fileURLWithPath: "/usr/bin/java")
            p.arguments = ["-jar", url.path] + args
        default:   // modman.command / .sh / any executable script
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [url.path] + args
        }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        return patching ? "Slipstream is patching \(mod!.lastPathComponent) and will start FTL." : "Opened Slipstream."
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
