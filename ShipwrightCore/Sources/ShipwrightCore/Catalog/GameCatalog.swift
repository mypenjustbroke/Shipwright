import Foundation
import CoreGraphics
import ImageIO

public struct CatalogItem: Hashable, Identifiable, Sendable {
    public var id: String { name }
    public var name: String
    public var title: String
    public var power: Int
    public var detail: String
    /// Boss/flagship or enemy-only gear the game never offers the player.
    public var enemyOnly: Bool = false
}

public struct PlayerShipEntry: Hashable, Identifiable, Sendable {
    public var id: String { blueprintName }
    public var blueprintName: String
    public var displayName: String      // "The Kestrel"
    public var shipClass: String
    public var layoutLetter: String     // A / B / C
    /// Data file the game defines this blueprint in (without path), e.g. "blueprints.xml".
    public var sourceFile: String
    public var label: String { "\(shipClass) \(layoutLetter) — \(displayName)" }
}

/// Everything Shipwright needs from the user's FTL install.
public final class GameCatalog: @unchecked Sendable {
    public let archive: PkgArchive
    public private(set) var texts: [String: String] = [:]
    public private(set) var weapons: [CatalogItem] = []
    /// Drone ammunition and other projectiles that live in the weapon list but aren't ship weapons.
    public private(set) var projectiles: Set<String> = []
    public private(set) var drones: [CatalogItem] = []
    public private(set) var augments: [CatalogItem] = []
    public private(set) var crewSpecies: [String] = []
    public private(set) var playerShips: [PlayerShipEntry] = []
    /// Interior room image name (e.g. "room_pilot_2") → size in tiles.
    public private(set) var interiorImages: [String: (w: Int, h: Int)] = [:]
    private var shipElements: [String: XMLElement] = [:]
    var weaponArtName: [String: String] = [:]
    var weaponAnims: [String: WeaponAnimDef] = [:]
    var animSheets: [String: AnimSheetDef] = [:]
    var weaponArtCache: [String: WeaponArt] = [:]
    let artLock = NSLock()

    static let blueprintFiles = ["blueprints.xml", "dlcBlueprints.xml", "dlcBlueprintsOverwrite.xml"]
    static let playerSlotOrder = ["HARD", "CIRCLE", "FED", "ENERGY", "MANTIS", "JELLY", "ROCK", "STEALTH",
                                  "CRYSTAL", "ANAEROBIC"]

    public static var defaultDatURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Steam/steamapps/common/FTL Faster Than Light/FTL.app/Contents/Resources/ftl.dat")
    }

    /// Accepts ftl.dat itself, FTL.app, or the folder containing either.
    public static func resolveDat(_ url: URL) -> URL? {
        let fm = FileManager.default
        let candidates = [url, url.appendingPathComponent("Contents/Resources/ftl.dat"),
                          url.appendingPathComponent("ftl.dat"),
                          url.appendingPathComponent("FTL.app/Contents/Resources/ftl.dat")]
        return candidates.first { $0.lastPathComponent == "ftl.dat" && fm.fileExists(atPath: $0.path) }
    }

    public convenience init(datURL: URL) throws {
        try self.init(archive: PkgArchive(url: datURL))
    }

    public init(archive: PkgArchive) throws {
        self.archive = archive
        try loadTexts()
        try loadBlueprints()
        loadInteriorImages()
        loadAnimations()
    }

    private func loadAnimations() {
        for file in ["data/animations.xml", "data/dlcAnimations.xml"] where archive.contains(file) {
            guard let root = try? FTLXML.parse(archive.readString(file)) else { continue }
            for e in root.descendants(named: "animSheet") {
                guard let n = e.attr("name"), let fw = e.intAttr("fw"), let fh = e.intAttr("fh"),
                      let path = e.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
                animSheets[n] = AnimSheetDef(path: path, fw: fw, fh: fh)
            }
            for e in root.descendants(named: "weaponAnim") {
                guard let n = e.attr("name"), let sheet = e.childText("sheet") else { continue }
                let d = e.child("desc"), m = e.child("mountPoint")
                weaponAnims[n] = WeaponAnimDef(sheet: sheet, frameX: d?.intAttr("x") ?? 0, frameY: d?.intAttr("y") ?? 0,
                                               mountX: m?.intAttr("x") ?? 0, mountY: m?.intAttr("y") ?? 0,
                                               chargedFrame: e.childInt("chargedFrame") ?? 0,
                                               fireFrame: e.childInt("fireFrame") ?? 0, length: d?.intAttr("length") ?? 1)
            }
        }
    }

    public func text(_ id: String?) -> String? { id.flatMap { texts[$0] } }

    /// Text of `<tag>` — either literal content or an `id=` reference into the text tables.
    func resolve(_ e: XMLElement?, _ tag: String) -> String {
        guard let c = e?.child(tag) else { return "" }
        if let id = c.attr("id"), let t = texts[id] { return t }
        return c.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func loadTexts() throws {
        for p in archive.paths where p.hasPrefix("data/text_") && p.hasSuffix(".xml") {
            guard let root = try? FTLXML.parse(archive.readString(p)) else { continue }
            for t in root.descendants(named: "text") {
                if let n = t.attr("name"), t.attr("language") == nil { texts[n] = t.stringValue ?? "" }
            }
        }
    }

    private func loadBlueprints() throws {
        var weaponMap: [String: CatalogItem] = [:], droneMap: [String: CatalogItem] = [:]
        var augMap: [String: CatalogItem] = [:]
        var species = Set<String>()
        var ships: [String: (XMLElement, String)] = [:]
        for file in Self.blueprintFiles {
            guard archive.contains("data/" + file), let root = try? FTLXML.parse(archive.readString("data/" + file)) else { continue }
            for e in root.descendants(named: "weaponBlueprint") {
                guard let n = e.attr("name") else { continue }
                let title = resolve(e, "title")
                guard !title.isEmpty else { continue }
                let type = e.childText("type") ?? ""
                let missiles = e.childInt("missiles") ?? 0
                if let art = e.childText("weaponArt") { weaponArtName[n] = art }
                // drone ammo (DRONE_LASER, ANTI_DRONE_ION, …) has no power cost: it's a projectile, not a weapon
                if n.hasPrefix("DRONE_") || n.hasPrefix("ANTI_DRONE_") || e.child("power") == nil {
                    projectiles.insert(n); weaponArtName[n] = e.childText("weaponArt"); continue
                }
                let enemyOnly = n.hasPrefix("ARTILLERY_") || n.contains("BOSS") || e.attr("NOLOC") == "1"
                weaponMap[n] = CatalogItem(name: n, title: title, power: e.childInt("power") ?? 0,
                                           detail: type + (missiles > 0 ? " · uses missiles" : ""), enemyOnly: enemyOnly)
            }
            for e in root.descendants(named: "droneBlueprint") {
                guard let n = e.attr("name") else { continue }
                let title = resolve(e, "title")
                guard !title.isEmpty else { continue }
                droneMap[n] = CatalogItem(name: n, title: title, power: e.childInt("power") ?? 0, detail: e.childText("type") ?? "")
            }
            for e in root.descendants(named: "augBlueprint") {
                guard let n = e.attr("name") else { continue }
                let title = resolve(e, "title")
                guard !title.isEmpty else { continue }
                augMap[n] = CatalogItem(name: n, title: title, power: 0, detail: resolve(e, "desc"))
            }
            for e in root.descendants(named: "crewBlueprint") {
                if let n = e.attr("name"), !["battle", "repair"].contains(n) { species.insert(n) }
            }
            for e in root.descendants(named: "shipBlueprint") {
                guard let n = e.attr("name"), n.hasPrefix("PLAYER_SHIP_"),
                      n != "PLAYER_SHIP_EASY", n != "PLAYER_SHIP_TUTORIAL" else { continue }
                ships[n] = (e, file)   // later definitions win, like the game
            }
        }
        weapons = weaponMap.values.sorted { $0.title < $1.title }
        drones = droneMap.values.sorted { $0.title < $1.title }
        augments = augMap.values.sorted { $0.title < $1.title }
        crewSpecies = species.sorted()
        shipElements = ships.mapValues { $0.0 }
        playerShips = ships.map { name, v -> PlayerShipEntry in
            let letter = name.hasSuffix("_2") ? "B" : name.hasSuffix("_3") ? "C" : "A"
            return PlayerShipEntry(blueprintName: name, displayName: resolve(v.0, "name"),
                                   shipClass: resolve(v.0, "class"), layoutLetter: letter, sourceFile: v.1)
        }.sorted { a, b in
            func key(_ e: PlayerShipEntry) -> (Int, String) {
                let base = e.blueprintName.replacingOccurrences(of: "PLAYER_SHIP_", with: "")
                    .replacingOccurrences(of: "_2", with: "").replacingOccurrences(of: "_3", with: "")
                return (Self.playerSlotOrder.firstIndex(of: base) ?? 99, e.layoutLetter)
            }
            return key(a) < key(b)
        }
    }

    private func loadInteriorImages() {
        for p in archive.paths where p.hasPrefix("img/ship/interior/room_") && p.hasSuffix(".png") {
            guard let d = try? archive.read(p), let size = PNG.size(d) else { continue }
            let name = String(p.dropFirst("img/ship/interior/".count).dropLast(4))
            interiorImages[name] = (max(1, size.w / tileSize), max(1, size.h / tileSize))
        }
    }

    public func shipElement(_ blueprintName: String) -> XMLElement? { shipElements[blueprintName] }

    public func entry(_ blueprintName: String) -> PlayerShipEntry? {
        playerShips.first { $0.blueprintName == blueprintName }
    }

    public func weapon(_ name: String) -> CatalogItem? { weapons.first { $0.name == name } }

    /// Interior images usable for a system in a room of the given size.
    public func interiorChoices(for kind: SystemKind, w: Int, h: Int) -> [String] {
        let prefix = "room_" + kind.rawValue
        return interiorImages.filter { name, size in
            (name == prefix || name.hasPrefix(prefix + "_")) && !name.hasSuffix("_glow")
                && size.w == w && size.h == h && name.dropFirst(prefix.count).allSatisfy { $0 == "_" || $0.isNumber }
        }.keys.sorted()
    }

    public func data(_ path: String) -> Data? { try? archive.read(path) }
}

public enum PNG {
    public static func size(_ data: Data) -> (w: Int, h: Int)? {
        let b = [UInt8](data.prefix(24))
        guard b.count == 24, b[0] == 0x89, b[1] == 0x50 else { return nil }
        func u32(_ o: Int) -> Int { Int(b[o]) << 24 | Int(b[o + 1]) << 16 | Int(b[o + 2]) << 8 | Int(b[o + 3]) }
        return (u32(16), u32(20))
    }

    public static func image(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    public static func encode(_ image: CGImage) -> Data {
        let out = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dst, image, nil)
        CGImageDestinationFinalize(dst)
        return out as Data
    }
}
