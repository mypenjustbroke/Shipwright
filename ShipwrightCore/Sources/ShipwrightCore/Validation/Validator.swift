import Foundation

public struct Issue: Hashable, Identifiable, Sendable {
    public enum Severity: Int, Sendable { case error, warning }
    public var id: String { message }
    public var severity: Severity
    public var message: String
}

/// Errors block export (they would crash or break FTL); warnings are advice.
public enum Validator {
    public static func check(_ ship: Ship, catalog: GameCatalog? = nil) -> [Issue] {
        var out: [Issue] = []
        func err(_ m: String) { out.append(Issue(severity: .error, message: m)) }
        func warn(_ m: String) { out.append(Issue(severity: .warning, message: m)) }

        if ship.rooms.isEmpty { err("The ship has no rooms.") }
        for (i, a) in ship.rooms.enumerated() {
            if a.w < 1 || a.h < 1 { err("Room \(i) has zero size.") }
            for b in ship.rooms[(i + 1)...] where a.overlaps(b) { err("Two rooms overlap near tile (\(a.x), \(a.y)).") }
        }

        // Doors
        var seenDoors = Set<String>()
        for d in ship.doors {
            let key = "\(d.x),\(d.y),\(d.vertical)"
            if !seenDoors.insert(key).inserted { err("Duplicate door at (\(d.x), \(d.y)).") }
            let (a, b) = ship.doorRooms(d)
            if a == nil && b == nil { err("Door at (\(d.x), \(d.y)) isn't touching any room.") }
            if let a, a == b { err("Door at (\(d.x), \(d.y)) is inside a single room.") }
        }

        // Connectivity
        if ship.rooms.count > 1 {
            var adj = [Int: Set<Int>]()
            for d in ship.doors { if case let (a?, b?) = ship.doorRooms(d), a != b { adj[a, default: []].insert(b); adj[b, default: []].insert(a) } }
            var seen: Set<Int> = [0], stack = [0]
            while let n = stack.popLast() { for m in adj[n] ?? [] where seen.insert(m).inserted { stack.append(m) } }
            let cut = ship.rooms.indices.filter { !seen.contains($0) }
            if !cut.isEmpty { err("\(cut.count) room(s) can't be reached through doors — crew would be stranded.") }
        }

        // Systems
        var byKind = [SystemKind: Int]()
        var byRoom = [UUID: [SystemKind]]()
        for s in ship.systems {
            byKind[s.kind, default: 0] += 1
            byRoom[s.roomID, default: []].append(s.kind)
            if ship.room(id: s.roomID) == nil { err("\(s.kind.displayName) is assigned to a room that no longer exists.") }
            if s.power < 1 || s.power > s.kind.maxPower { err("\(s.kind.displayName) power must be 1–\(s.kind.maxPower).") }
            if let img = s.interiorImage, let c = catalog, let r = ship.room(id: s.roomID),
               let size = c.interiorImages[img], (size.w, size.h) != (r.w, r.h) {
                warn("\(s.kind.displayName) interior \(img) is \(size.w)×\(size.h) but its room is \(r.w)×\(r.h).")
            }
        }
        for (k, n) in byKind where n > 1 { err("\(k.displayName) is assigned more than once.") }
        for (_, kinds) in byRoom where kinds.count > 1 && Set(kinds) != [.medbay, .clonebay] {
            err("A room holds several systems (\(kinds.map(\.displayName).joined(separator: ", "))). Only Medbay/Clone Bay may share.")
        }
        let started = Set(ship.systems.filter(\.start).map(\.kind))
        if !started.contains(.pilot) { warn("No Piloting at start — the ship can't dodge or jump until it's bought.") }
        if !started.contains(.engines) { warn("No Engines at start — the ship can't dodge or jump.") }
        if !started.contains(.oxygen) { warn("No Oxygen at start — the crew will suffocate.") }
        if started.contains(.medbay) && started.contains(.clonebay) { err("Medbay and Clone Bay can't both be installed at start.") }

        // Loadout
        if !(1...4).contains(ship.weaponSlots) { err("Weapon slots must be 1–4.") }
        if !(0...4).contains(ship.droneSlots) { err("Drone slots must be 0–4.") }
        if ship.weapons.count > ship.weaponSlots { err("More starting weapons than weapon slots.") }
        if ship.drones.count > ship.droneSlots { err("More starting drones than drone slots.") }
        if ship.augments.count > 3 { err("At most 3 augments.") }
        if ship.crewTotal < 1 { err("The ship needs at least one crew member.") }
        if ship.crewTotal > 8 { err("At most 8 crew.") }
        if !(1...30).contains(ship.maxPower) { err("Reactor must be 1–30.") }
        if ship.health < 1 { err("Hull must be at least 1.") }
        if ship.mounts.count < ship.weaponSlots {
            err("\(ship.weaponSlots) weapon slots but only \(ship.mounts.count) weapon mount(s) — place more mounts.")
        }
        if !ship.weapons.isEmpty && !started.contains(.weapons) { warn("Starting weapons but no Weapons system at start.") }
        if !ship.drones.isEmpty && !started.contains(.drones) { warn("Starting drones but no Drone Control at start.") }
        if let c = catalog {
            let wp = ship.weapons.compactMap { c.weapon($0)?.power }.reduce(0, +)
            if let ws = ship.systems.first(where: { $0.kind == .weapons && $0.start }), wp > ws.power {
                warn("Starting weapons need \(wp) power but Weapons is level \(ws.power).")
            }
            for w in ship.weapons where c.weapon(w) == nil {
                err("Unknown weapon \(w).")
            }
            let usesMissiles = ship.weapons.contains { w in c.weapon(w)?.detail.contains("missiles") == true }
            if usesMissiles && ship.missiles == 0 { warn("A starting weapon uses missiles but the ship has none.") }
        }
        let used = ship.systems.filter(\.start).reduce(0) { $0 + $1.power }
        if used > ship.maxPower + 4 { warn("Systems want \(used) power but the reactor has \(ship.maxPower).") }
        if ship.name.trimmingCharacters(in: .whitespaces).isEmpty { err("The ship needs a name.") }
        return out.sorted { ($0.severity.rawValue, $0.message) < ($1.severity.rawValue, $1.message) }
    }
}
