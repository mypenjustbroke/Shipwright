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

    /// Make Medbay or Clone Bay the room's starting system, keeping the other in the same room as
    /// the buyable alternative (how every stock ship does it: FTL lets you own only one of the two).
    mutating func setMedical(_ kind: SystemKind, inRoom roomID: UUID, catalog: GameCatalog?, keepAlternative: Bool = true) {
        precondition(kind == .medbay || kind == .clonebay)
        guard let room = room(id: roomID) else { return }
        let other: SystemKind = kind == .medbay ? .clonebay : .medbay
        // the room holds only the medical pair; neither may live in another room
        systems.removeAll { ($0.roomID == roomID && ![.medbay, .clonebay].contains($0.kind))
            || ([.medbay, .clonebay].contains($0.kind) && $0.roomID != roomID) }
        func upsert(_ k: SystemKind, start: Bool) {
            if let i = systems.firstIndex(where: { $0.kind == k }) { systems[i].start = start; return }
            let img = k == .clonebay ? nil : catalog?.interiorChoices(for: k, w: room.w, h: room.h).first
            systems.append(SystemAssignment(kind: k, roomID: roomID, power: k.defaultPower, start: start, interiorImage: img))
        }
        upsert(kind, start: true)
        if keepAlternative { upsert(other, start: false) } else { systems.removeAll { $0.kind == other } }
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

    /// Re-place `weaponSlots` mounts using a layout preset, hugging the hull edge.
    mutating func autoPlaceMounts(_ layout: MountLayout = .sides) {
        guard let gb = gridBounds else { return }
        let T = tileSize, edge = 12
        let n = max(1, weaponSlots)
        let cols = gb.maxX - gb.minX
        func column(_ frac: Double) -> Int { gb.minX + min(cols - 1, max(0, Int(Double(cols) * frac))) }
        func extent(_ col: Int) -> (top: Int, bottom: Int) {
            let rs = rooms.filter { $0.x <= col && col < $0.x + $0.w }
            return ((rs.map(\.y).min() ?? gb.minY) * T, (rs.map { $0.y + $0.h }.max() ?? gb.maxY) * T)
        }
        // Prefer columns that reach the ship's outer top/bottom edge, so a weapon never ends up
        // inside a notch (which "fill gaps" may plate over). Avoid stacking two mounts in one column.
        var usedTop = Set<Int>(), usedBottom = Set<Int>()
        func edgeColumn(_ frac: Double, top: Bool) -> Int {
            let want = column(frac)
            let order = (0..<cols).map { gb.minX + $0 }.sorted { abs($0 - want) < abs($1 - want) }
            let outer = top ? gb.minY * T : gb.maxY * T
            let used = top ? usedTop : usedBottom
            let pick = order.first { c in !used.contains(c) && (top ? extent(c).top : extent(c).bottom) == outer }
                ?? order.first { !used.contains($0) } ?? want
            if top { usedTop.insert(pick) } else { usedBottom.insert(pick) }
            return pick
        }
        func top(_ frac: Double, dx: Int = 0) -> WeaponMount {
            let col = edgeColumn(frac, top: true)
            return WeaponMount(x: col * T + T / 2 + dx, y: extent(col).top - edge, rotate: true, mirror: true, slide: .up)
        }
        func bottom(_ frac: Double, dx: Int = 0) -> WeaponMount {
            let col = edgeColumn(frac, top: false)
            return WeaponMount(x: col * T + T / 2 + dx, y: extent(col).bottom + edge, rotate: true, mirror: false, slide: .down)
        }
        func spread(_ i: Int, _ count: Int, _ a: Double, _ b: Double) -> Double {
            count <= 1 ? (a + b) / 2 : a + (b - a) * Double(i) / Double(count - 1)
        }
        var result: [WeaponMount] = []
        switch layout {
        case .sides:
            let perSide = (n + 1) / 2
            for i in 0..<n { let f = spread(i / 2, perSide, 0.55, 0.9); result.append(i % 2 == 0 ? top(f) : bottom(f)) }   // fins cover ~12–46%
        case .dorsal:
            for i in 0..<n { result.append(top(spread(i, n, 0.52, 0.92))) }
        case .ventral:
            for i in 0..<n { result.append(bottom(spread(i, n, 0.52, 0.92))) }
        case .wings:
            // out on the fin tips near the tail, stacked outward
            for i in 0..<n {
                let k = i / 2, f = 0.22
                var m = i % 2 == 0 ? top(f, dx: 10) : bottom(f, dx: 10)
                m.y += (i % 2 == 0 ? -1 : 1) * (38 + k * 18)
                result.append(m)
            }
        case .forward:
            // stacked ahead of the bow, firing forward
            let col = column(0.97), ext = extent(col)
            let midY = (ext.top + ext.bottom) / 2
            for i in 0..<n {
                let off = (i - (n - 1) / 2) * 18 - (n % 2 == 0 ? 9 : 0)
                result.append(WeaponMount(x: (col + 1) * T - 6, y: midY + off, rotate: true, mirror: off < 0, slide: .right))
            }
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

public extension SystemKind {
    /// Position in the systemList of every vanilla player ship.
    var vanillaOrder: Int {
        [SystemKind.pilot, .doors, .sensors, .medbay, .clonebay, .oxygen, .shields, .engines, .weapons, .drones,
         .teleporter, .artillery, .cloaking, .battery, .mind, .hacking].firstIndex(of: self) ?? 99
    }
}

public enum MountLayout: String, CaseIterable, Identifiable, Sendable {
    case sides, dorsal, ventral, wings, forward
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .sides: return "Top & bottom"
        case .dorsal: return "All on top"
        case .ventral: return "All underneath"
        case .wings: return "Wing tips"
        case .forward: return "Forward battery"
        }
    }
}

public extension WeaponMount {
    /// Which side of the hull the weapon hangs from (sets mirror + slide together).
    enum Side: String, CaseIterable { case top, bottom, front }
    var side: Side {
        get { slide == .right ? .front : (mirror ? .top : .bottom) }
        set {
            switch newValue {
            case .top: mirror = true; slide = .up; rotate = true
            case .bottom: mirror = false; slide = .down; rotate = true
            case .front: slide = .right; rotate = true
            }
        }
    }
}
