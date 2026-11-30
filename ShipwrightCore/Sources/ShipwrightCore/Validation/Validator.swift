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

        // Connectivity: name the rooms that are cut off from the main ship
        if ship.rooms.count > 1 {
            let stranded = ship.strandedRooms
            if !stranded.isEmpty {
                let names = stranded.map(ship.roomLabel)
                let list = names.count <= 4 ? names.joined(separator: ", ") : names.prefix(4).joined(separator: ", ") + " and \(names.count - 4) more"
                err("No inside door connects \(list) to the rest of the ship — crew can't reach \(stranded.count == 1 ? "it" : "them"). Add a door with the Doors tool, or use “Add Missing Doors”. (Outlined in red on the canvas.)")
            }
        }

        // Buyable systems: only warn when a missing room can actually stop a purchase (FTL caps
        // ships at 8 main systems + 4 subsystems, so extra rooms beyond the cap aren't needed)
        let buy = BuyableSystems.plan(ship, catalog: catalog)
        let blocking = buy.blockingMain + buy.blockingSub
        if !blocking.isEmpty {
            let names = blocking.map(\.displayName).joined(separator: ", ")
            warn("No room for \(names). The ship can still buy \(buy.mainSlotsLeft) more system\(buy.mainSlotsLeft == 1 ? "" : "s") and \(buy.subSlotsLeft) more subsystem\(buy.subSlotsLeft == 1 ? "" : "s") (FTL's cap is 8 + 4), but a bought one needs an empty room to install into — otherwise the scrap is wasted. Add an empty room (any size).")
        }

        // Shaped rooms that could be split with fewer/shorter inside walls
        for g in Set(ship.rooms.compactMap(\.groupID)) {
            let members = ship.groupMembers(g)
            guard let first = members.first else { continue }
            let now = members.map { ShapedRooms.Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h) }
            let best = ShapedRooms.decompose(ship.tiles(ofRoom: first.id))
            if (best.count, ShapedRooms.innerWallLength(best)) < (now.count, ShapedRooms.innerWallLength(now)) {
                warn("The \(ship.roomLabel(ship.rooms.firstIndex { $0.id == first.id } ?? 0)) shape has \(ShapedRooms.innerWallLength(now)) tiles of inside wall; it can be re-split with only \(ShapedRooms.innerWallLength(best)). Use “Optimise Shaped Rooms”.")
            }
        }

        // Systems
        var byKind = [SystemKind: Int]()
        var byRoom = [UUID: [SystemKind]]()
        for s in ship.systems {
            byKind[s.kind, default: 0] += 1
            byRoom[s.roomID, default: []].append(s.kind)
            if ship.room(id: s.roomID) == nil { err("\(s.kind.displayName) is assigned to a room that no longer exists.") }
            if s.power < 1 || s.power > s.kind.maxPower { err("\(s.kind.displayName) power must be 1–\(s.kind.maxPower).") }
            if let r = ship.room(id: s.roomID), !SystemSizes.fits(s.kind, w: r.w, h: r.h, catalog: catalog) {
                warn("\(s.kind.displayName) is in a \(r.w)×\(r.h) room, but FTL only has \(s.kind.displayName) rooms in \(SystemSizes.describe(s.kind, catalog: catalog)). Resize the room or move the system.")
            } else if let img = s.interiorImage, let c = catalog, let r = ship.room(id: s.roomID),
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
        var stationSeen = Set<SystemKind>()
        for c in ship.crew {
            guard let st = c.station else { continue }
            if c.count != 1 { err("Crew assigned to \(st.displayName) must be a single crew member.") }
            if !stationSeen.insert(st).inserted { err("Two crew members are assigned to \(st.displayName).") }
        }
        if ship.crew.contains(where: { $0.station != nil }) {
            let r = CrewPlacement.resolve(ship)
            for st in Set(r.unmet) {
                let open = CrewPlacement.openStations(ship)
                if !open.contains(st) {
                    warn("Nobody can start at \(st.displayName): the ship has no \(st.displayName) at start.")
                } else {
                    warn("The crew member for \(st.displayName) will start somewhere else: FTL seats crew in order (\(open.map(\.displayName).joined(separator: " → "))), so every earlier station needs someone too.")
                }
            }
        }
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
            let wsys = ship.systems.first(where: { $0.kind == .weapons })
            if let ws = wsys {
                for w in ship.weapons {
                    guard let item = c.weapon(w), item.power > ws.kind.maxPower || (ws.start && item.power > ws.power) else { continue }
                    err("\(item.title) needs \(item.power) power but Weapons starts at level \(ws.power) — it can never be powered, so its hotkey does nothing. Raise Weapons to \(item.power) or pick another weapon.")
                }
                if ws.start && wp > ws.power {
                    warn("All starting weapons together need \(wp) power; Weapons level \(ws.power) can only run some of them at once.")
                }
            }
            for w in ship.weapons {
                if let item = c.weapon(w), item.enemyOnly {
                    err("\(item.title) (\(w)) is an enemy/flagship-only weapon. The game never gives it to players and it can break weapon controls — pick a player weapon.")
                }
            }
            for w in ship.weapons where c.weapon(w) == nil {
                if c.projectiles.contains(w) { err("\(w) is a drone's projectile, not a weapon — it can't go in a weapon slot.") }
                else { err("Unknown weapon \(w).") }
            }
            let usesMissiles = ship.weapons.contains { w in c.weapon(w)?.detail.contains("missiles") == true }
            if usesMissiles && ship.missiles == 0 { warn("A starting weapon uses missiles but the ship has none.") }
        }
        // Piloting, Sensors, Doors and Backup Battery don't draw reactor power
        let used = ship.systems.filter { $0.start && !BuyableSystems.subsystems.contains($0.kind) }.reduce(0) { $0 + $1.power }
        if used > ship.maxPower + 4 { warn("Starting systems want \(used) reactor power but the reactor has \(ship.maxPower) (Piloting, Sensors, Doors and Backup Battery don't count).") }
        if ship.name.trimmingCharacters(in: .whitespaces).isEmpty { err("The ship needs a name.") }
        return out.sorted { ($0.severity.rawValue, $0.message) < ($1.severity.rawValue, $1.message) }
    }
}
