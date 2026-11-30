import Foundation

public enum ImportError: Error, CustomStringConvertible {
    case unknownShip(String)
    case missingLayout(String)
    public var description: String {
        switch self {
        case .unknownShip(let n): return "No player ship named \(n) in the game data."
        case .missingLayout(let n): return "The game data has no layout files for \(n)."
        }
    }
}

/// Turns one of the game's player ships into an editable `Ship` that keeps its original art.
public enum ShipImporter {
    public static func importShip(_ blueprintName: String, from catalog: GameCatalog) throws -> Ship {
        guard let bp = catalog.shipElement(blueprintName) else { throw ImportError.unknownShip(blueprintName) }
        let layout = bp.attr("layout") ?? ""
        let img = bp.attr("img") ?? layout
        guard let txt = try? catalog.archive.readString("data/\(layout).txt"),
              let xmlText = try? catalog.archive.readString("data/\(layout).xml") else {
            throw ImportError.missingLayout(layout)
        }
        let lt = LayoutText.parse(txt)
        let lx = try LayoutXML.parse(xmlText)

        var ship = Ship(targetSlot: blueprintName,
                        name: catalog.resolve(bp, "name"),
                        shipClass: catalog.resolve(bp, "class"),
                        desc: catalog.resolve(bp, "desc"))

        // Rooms: keep the game's id order so room="N" references line up.
        let sortedRooms = lt.rooms.sorted { $0.id < $1.id }
        var idByIndex: [Int: UUID] = [:]
        for r in sortedRooms {
            let room = Room(x: r.x, y: r.y, w: r.w, h: r.h)
            idByIndex[r.id] = room.id
            ship.rooms.append(room)
        }
        ship.doors = lt.doors.map { Door(x: $0.x, y: $0.y, vertical: $0.vertical == 1) }
        ship.offsets = ScreenOffsets(x: lt.xOffset, y: lt.yOffset, vertical: lt.vertical, horizontal: lt.horizontal)
        ship.ellipse = lt.ellipse

        // Systems
        if let list = bp.child("systemList") {
            for case let e as XMLElement in list.children ?? [] {
                guard let name = e.name, let kind = SystemKind(rawValue: name),
                      let roomIdx = e.intAttr("room"), let roomID = idByIndex[roomIdx] else { continue }
                var slot: ManningSlot?
                if let s = e.child("slot") {
                    slot = ManningSlot(direction: s.childText("direction") ?? "up", number: s.childInt("number") ?? 0)
                }
                ship.systems.append(SystemAssignment(kind: kind, roomID: roomID, power: e.intAttr("power") ?? 1,
                                                     start: e.attr("start") != "false",
                                                     interiorImage: e.attr("img"), slot: slot))
            }
        }

        // Loadout
        ship.weaponSlots = bp.childInt("weaponSlots") ?? 4
        ship.droneSlots = bp.childInt("droneSlots") ?? 2
        if let wl = bp.child("weaponList") {
            ship.missiles = wl.intAttr("missiles") ?? 0
            ship.weapons = wl.elements(forName: "weapon").compactMap { $0.attr("name") }
        } else { ship.missiles = 0 }
        if let dl = bp.child("droneList") {
            ship.droneParts = dl.intAttr("drones") ?? 0
            ship.drones = dl.elements(forName: "drone").compactMap { $0.attr("name") }
        }
        ship.augments = bp.elements(forName: "aug").compactMap { $0.attr("name") }
        ship.health = bp.child("health")?.intAttr("amount") ?? 30
        ship.maxPower = bp.child("maxPower")?.intAttr("amount") ?? 8
        ship.crew = bp.elements(forName: "crewCount").compactMap { c in
            guard let cls = c.attr("class") else { return nil }
            return CrewEntry(species: cls, count: c.intAttr("amount") ?? 1)
        }

        // Mounts: hull-image space → room-grid space.
        ship.mounts = lx.mounts.map { m in
            WeaponMount(x: m.x + lx.imgX, y: m.y + lx.imgY, rotate: m.rotate, mirror: m.mirror,
                        slide: MountSlide(rawValue: m.slide) ?? .no, gib: m.gib > 0 ? m.gib : nil)
        }

        // Art
        let shieldName = bp.childText("shieldImage") ?? img
        let cloakName = bp.childText("cloakImage") ?? img
        let floorName = bp.childText("floorImage") ?? img
        guard let base = catalog.data("img/ship/\(img)_base.png") else { throw ImportError.missingLayout(img) }
        var gibs: [GibPiece] = []
        for (i, g) in lx.gibs.enumerated() {
            if let d = catalog.data("img/ship/\(img)_gib\(i + 1).png") {
                gibs.append(GibPiece(png: d, x: g.x, y: g.y, velocity: g.velocity, direction: g.direction, angular: g.angular))
            }
        }
        ship.art = .imported(ImportedArt(
            base: base, x: lx.imgX, y: lx.imgY,
            floor: catalog.data("img/ship/\(floorName)_floor.png"), floorX: lx.floorX, floorY: lx.floorY,
            cloak: catalog.data("img/ship/\(cloakName)_cloak.png"), cloakX: lx.cloakX, cloakY: lx.cloakY,
            shield: catalog.data("img/ship/\(shieldName)_shields1.png"),
            gibs: gibs,
            miniship: catalog.data("img/customizeUI/miniship_\(img).png")))
        return ship
    }
}
