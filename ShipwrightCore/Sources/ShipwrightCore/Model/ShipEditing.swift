import Foundation

public extension SystemKind {
    var defaultPower: Int {
        switch self {
        case .shields, .engines: return 2
        case .weapons, .drones: return 3
        default: return 1
        }
    }
}

public extension Ship {
    /// Put `kind` in a room (replacing whatever system was there), picking a matching
    /// interior image and default power. Medbay/Clone Bay may share a room.
    mutating func assign(_ kind: SystemKind?, toRoom roomID: UUID, catalog: GameCatalog?) {
        guard let room = room(id: roomID) else { return }
        if let kind, [.medbay, .clonebay].contains(kind) {
            systems.removeAll { $0.roomID == roomID && ![.medbay, .clonebay].contains($0.kind) }
        } else {
            systems.removeAll { $0.roomID == roomID }
        }
        guard let kind else { return }
        systems.removeAll { $0.kind == kind }
        let img = catalog?.interiorChoices(for: kind, w: room.w, h: room.h).first
        let otherStarts = systems.contains { $0.roomID == roomID && $0.start }
        systems.append(SystemAssignment(kind: kind, roomID: roomID, power: kind.defaultPower,
                                        start: !otherStarts && !kind.isOptionalByDefault, interiorImage: img))
    }

    /// Re-pick interior images after a room is resized (keeps choices that still fit).
    mutating func refreshInteriors(catalog: GameCatalog?) {
        guard let catalog else { return }
        for i in systems.indices {
            guard let r = room(id: systems[i].roomID) else { continue }
            let choices = catalog.interiorChoices(for: systems[i].kind, w: r.w, h: r.h)
            if let cur = systems[i].interiorImage, choices.contains(cur) { continue }
            systems[i].interiorImage = choices.first
            systems[i].slot = nil
        }
    }

    /// Place `weaponSlots` mounts along the top and bottom of the hull, front half, alternating.
    mutating func autoPlaceMounts() {
        guard let gb = gridBounds else { return }
        let T = tileSize
        let n = max(1, weaponSlots)
        let cols = gb.maxX - gb.minX
        var result: [WeaponMount] = []
        let perSide = (n + 1) / 2
        for i in 0..<n {
            let top = i % 2 == 0
            let k = i / 2
            // spread across 40%..85% of the ship's length
            let frac = perSide == 1 ? 0.62 : 0.4 + 0.45 * Double(k) / Double(perSide - 1)
            let col = gb.minX + min(cols - 1, Int(Double(cols) * frac))
            let rows = rooms.filter { $0.x <= col && col < $0.x + $0.w }
            let minY = rows.map(\.y).min() ?? gb.minY
            let maxY = rows.map { $0.y + $0.h }.max() ?? gb.maxY
            let x = col * T + T / 2
            result.append(top ? WeaponMount(x: x, y: minY * T - 14, rotate: true, mirror: true, slide: .up)
                              : WeaponMount(x: x, y: maxY * T + 14, rotate: true, mirror: false, slide: .down))
        }
        mounts = result
    }

    /// Toggle a door on a tile edge.
    mutating func toggleDoor(x: Int, y: Int, vertical: Bool) {
        if let i = doors.firstIndex(where: { $0.x == x && $0.y == y && $0.vertical == vertical }) {
            doors.remove(at: i)
        } else {
            let d = Door(x: x, y: y, vertical: vertical)
            let (a, b) = doorRooms(d)
            guard a != nil || b != nil, a != b else { return }
            doors.append(d)
        }
    }

    /// Move a room by whole tiles, carrying its doors along when it moves alone.
    mutating func moveRoom(id: UUID, dx: Int, dy: Int) -> Bool {
        guard let i = rooms.firstIndex(where: { $0.id == id }), dx != 0 || dy != 0 else { return false }
        var moved = rooms[i]
        moved.x += dx; moved.y += dy
        if rooms.contains(where: { $0.id != id && $0.overlaps(moved) }) { return false }
        // doors fully owned by this room (both sides are this room or space) travel with it
        let owned = doors.indices.filter { j in
            let (a, b) = doorRooms(doors[j])
            return (a == i || b == i) && (a == i || a == nil) && (b == i || b == nil)
        }
        rooms[i] = moved
        for j in owned { doors[j].x += dx; doors[j].y += dy }
        pruneDanglingDoors()
        return true
    }

    static func starter(slot: String = "PLAYER_SHIP_HARD_2", catalog: GameCatalog?) -> Ship {
        var s = Ship(targetSlot: slot)
        let specs: [(Int, Int, Int, Int, SystemKind?)] = [
            (0, 1, 2, 2, .engines), (2, 0, 2, 1, .oxygen), (2, 1, 2, 2, .medbay), (2, 3, 2, 1, .doors),
            (4, 1, 2, 2, .shields), (6, 0, 2, 1, .sensors), (6, 1, 2, 2, .weapons), (6, 3, 2, 1, nil),
            (8, 1, 1, 2, .pilot),
        ]
        for (x, y, w, h, k) in specs {
            let r = Room(x: x, y: y, w: w, h: h)
            s.rooms.append(r)
            if let k { s.assign(k, toRoom: r.id, catalog: catalog) }
        }
        s.doors = [Door(x: 2, y: 1, vertical: true), Door(x: 2, y: 2, vertical: true),
                   Door(x: 2, y: 1, vertical: false), Door(x: 3, y: 3, vertical: false),
                   Door(x: 4, y: 2, vertical: true), Door(x: 6, y: 1, vertical: true),
                   Door(x: 6, y: 1, vertical: false), Door(x: 7, y: 3, vertical: false),
                   Door(x: 8, y: 2, vertical: true), Door(x: 0, y: 3, vertical: false),
                   Door(x: 3, y: 0, vertical: false)]
        s.weaponSlots = 3
        s.weapons = ["LASER_BURST_2", "MISSILES_1"].filter { catalog == nil || catalog?.weapon($0) != nil }
        s.missiles = 8
        s.crew = [CrewEntry(species: "human", count: 3)]
        s.autoPlaceMounts()
        return s
    }
}

extension SystemKind {
    var isOptionalByDefault: Bool { [.clonebay, .teleporter, .artillery, .battery, .mind, .hacking].contains(self) }
}
