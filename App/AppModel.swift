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

    private init() { reload() }

    var resolvedDatURL: URL? {
        if !datPath.isEmpty, let u = GameCatalog.resolveDat(URL(fileURLWithPath: datPath)) { return u }
        return GameCatalog.resolveDat(GameCatalog.defaultDatURL)
    }

    var modsFolder: URL? { modsFolderPath.isEmpty ? nil : URL(fileURLWithPath: modsFolderPath) }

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
