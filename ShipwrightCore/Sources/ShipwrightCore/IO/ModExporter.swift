import Foundation
import CoreGraphics

public enum ExportError: Error, CustomStringConvertible {
    case invalid([Issue])
    case art
    public var description: String {
        switch self {
        case .invalid(let issues):
            return "Fix these before exporting:\n" + issues.filter { $0.severity == .error }.map { "• " + $0.message }.joined(separator: "\n")
        case .art: return "Couldn't render the ship's art."
        }
    }
}

/// Builds a Slipstream `.ftl` mod that replaces one player ship slot.
public enum ModExporter {
    /// Which data file the game defines a player slot in.
    public static func blueprintFile(for slot: String, catalog: GameCatalog?) -> String {
        if let f = catalog?.entry(slot)?.sourceFile { return f }
        if slot.hasPrefix("PLAYER_SHIP_ANAEROBIC") { return "dlcBlueprints.xml" }
        if slot.hasSuffix("_3") { return "dlcBlueprintsOverwrite.xml" }
        return "blueprints.xml"
    }

    public static func assetName(for slot: String) -> String { "sw_" + slot.lowercased() }

    /// Map of archive path → file bytes.
    public static func files(for input: Ship, catalog: GameCatalog?) throws -> [String: Data] {
        let issues = Validator.check(input, catalog: catalog)
        guard !issues.contains(where: { $0.severity == .error }) else { throw ExportError.invalid(issues) }
        // give every buyable system a room so shop purchases actually install (like stock ships)
        let ship = normalized(BuyableSystems.completed(input, catalog: catalog))
        guard let art = ArtRenderer.render(ship, catalog: catalog) else { throw ExportError.art }
        let name = assetName(for: ship.targetSlot)

        var files: [String: Data] = [:]
        files["img/ship/\(name)_base.png"] = PNG.encode(art.hull)
        files["img/ship/\(name)_floor.png"] = PNG.encode(art.floor)
        files["img/ship/\(name)_cloak.png"] = PNG.encode(art.cloak)
        files["img/ship/\(name)_shields1.png"] = PNG.encode(art.shield)
        files["img/customizeUI/miniship_\(name).png"] = PNG.encode(art.miniship)
        for (i, g) in art.gibs.prefix(6).enumerated() { files["img/ship/\(name)_gib\(i + 1).png"] = g.png }

        // Layout .txt
        var lt = LayoutText()
        let off = ship.offsets ?? DerivedArt.autoOffsets(ship)
        lt.xOffset = off.x; lt.yOffset = off.y; lt.vertical = off.vertical; lt.horizontal = off.horizontal
        lt.ellipse = art.ellipse
        lt.rooms = ship.rooms.enumerated().map { LayoutText.RoomLine(id: $0, x: $1.x, y: $1.y, w: $1.w, h: $1.h) }
        lt.doors = ship.doors.map { d in
            let (a, b) = ship.doorRooms(d)
            return LayoutText.DoorLine(x: d.x, y: d.y, a: a ?? -1, b: b ?? -1, vertical: d.vertical ? 1 : 0)
        }
        files["data/\(name).txt"] = Data(lt.serialized().utf8)

        // Layout .xml
        var lx = LayoutXML()
        lx.imgX = art.hullX; lx.imgY = art.hullY; lx.imgW = art.hull.width; lx.imgH = art.hull.height
        lx.floorX = art.floorX; lx.floorY = art.floorY; lx.cloakX = art.cloakX; lx.cloakY = art.cloakY
        let gibs = Array(art.gibs.prefix(6))
        lx.mounts = ship.mounts.map { m in
            let hx = m.x - art.hullX, hy = m.y - art.hullY
            return LayoutXML.Mount(x: hx, y: hy, rotate: m.rotate, mirror: m.mirror,
                                   gib: m.gib ?? gibIndex(x: hx, y: hy, gibs: gibs), slide: m.slide.rawValue)
        }
        lx.gibs = gibs.map { LayoutXML.Gib(x: $0.x, y: $0.y, velocity: $0.velocity, direction: $0.direction, angular: $0.angular) }
        files["data/\(name).xml"] = Data(lx.serialized().utf8)

        // Blueprint append
        let file = blueprintFile(for: ship.targetSlot, catalog: catalog)
        files["data/\(file).append"] = Data(blueprintAppend(ship, assetName: name).utf8)
        return files
    }

    public static func ftlData(for ship: Ship, catalog: GameCatalog?) throws -> Data {
        var zip = ZipWriter()
        for (path, data) in try files(for: ship, catalog: catalog) { zip.add(path, data) }
        return zip.build()
    }

    /// Shift everything so the top-left room tile is (0, 0).
    static func normalized(_ s: Ship) -> Ship {
        guard let gb = s.gridBounds, gb.minX != 0 || gb.minY != 0 else { return s }
        var t = s
        let dx = -gb.minX, dy = -gb.minY, px = dx * tileSize, py = dy * tileSize
        for i in t.rooms.indices { t.rooms[i].x += dx; t.rooms[i].y += dy }
        for i in t.doors.indices { t.doors[i].x += dx; t.doors[i].y += dy }
        for i in t.mounts.indices { t.mounts[i].x += px; t.mounts[i].y += py }
        if case .imported(var a) = t.art { a.x += px; a.y += py; t.art = .imported(a) }
        return t
    }

    static func gibIndex(x: Int, y: Int, gibs: [GibPiece]) -> Int {
        guard !gibs.isEmpty else { return 1 }
        var best = 1, bestD = Int.max
        for (i, g) in gibs.enumerated() {
            guard let size = PNG.size(g.png) else { continue }
            let cx = min(max(x, g.x), g.x + size.w), cy = min(max(y, g.y), g.y + size.h)
            let d = (cx - x) * (cx - x) + (cy - y) * (cy - y)
            if d < bestD { bestD = d; best = i + 1 }
        }
        return best
    }

    static func blueprintAppend(_ ship: Ship, assetName name: String) -> String {
        let e = XMLEscape.text, a = XMLEscape.attr
        var s = ""
        // The game defines some slots twice; remove every copy (extra blocks are harmless no-ops).
        for _ in 0..<3 {
            s += "<mod:findName type=\"shipBlueprint\" name=\"\(a(ship.targetSlot))\">\n\t<mod:removeTag />\n</mod:findName>\n"
        }
        s += "\n<shipBlueprint name=\"\(a(ship.targetSlot))\" layout=\"\(name)\" img=\"\(name)\">\n"
        s += "\t<class>\(e(ship.shipClass))</class>\n\t<name>\(e(ship.name))</name>\n"
        s += "\t<unlock id=\"ship_\(a(ship.targetSlot))_unlock\" />\n"
        s += "\t<desc>\(e(ship.exportDescription))</desc>\n\t<systemList>\n"
        let roomIndex = Dictionary(uniqueKeysWithValues: ship.rooms.enumerated().map { ($1.id, $0) })
        // Same order every vanilla player ship uses (Piloting first).
        for sys in ship.systems.sorted(by: { $0.kind.vanillaOrder < $1.kind.vanillaOrder }) {
            guard let r = roomIndex[sys.roomID] else { continue }
            var line = "\t\t<\(sys.kind.rawValue) power=\"\(sys.power)\" room=\"\(r)\" start=\"\(sys.start)\""
            if let img = sys.interiorImage { line += " img=\"\(a(img))\"" }
            if let slot = sys.slot {
                line += ">\n\t\t\t<slot>\n\t\t\t\t<direction>\(e(slot.direction))</direction>\n\t\t\t\t<number>\(slot.number)</number>\n\t\t\t</slot>\n\t\t</\(sys.kind.rawValue)>\n"
            } else { line += "/>\n" }
            s += line
        }
        s += "\t</systemList>\n"
        s += "\t<weaponSlots>\(ship.weaponSlots)</weaponSlots>\n\t<droneSlots>\(ship.droneSlots)</droneSlots>\n"
        s += "\t<weaponList count=\"\(ship.weapons.count)\" missiles=\"\(ship.missiles)\">\n"
        for w in ship.weapons { s += "\t\t<weapon name=\"\(a(w))\"/>\n" }
        s += "\t</weaponList>\n"
        s += "\t<droneList count=\"\(ship.drones.count)\" drones=\"\(ship.droneParts)\">\n"
        for d in ship.drones { s += "\t\t<drone name=\"\(a(d))\"/>\n" }
        s += "\t</droneList>\n"
        for aug in ship.augments { s += "\t<aug name=\"\(a(aug))\"/>\n" }
        s += "\t<health amount=\"\(ship.health)\"/>\n\t<maxPower amount=\"\(ship.maxPower)\"/>\n"
        s += "\t<shieldImage>\(name)</shieldImage>\n\t<cloakImage>\(name)</cloakImage>\n\t<floorImage>\(name)</floorImage>\n"
        for line in CrewPlacement.crewCountLines(ship) { s += "\t<crewCount amount=\"\(line.amount)\" class=\"\(a(line.species))\"/>\n" }
        s += "</shipBlueprint>\n"
        return s
    }
}
