import Foundation

/// FTL's shops sell any system a ship doesn't have, but a bought system only installs if the ship's
/// blueprint gives it a room (`start="false"`). Every stock ship lists all of them. This works out a
/// room for each buyable system the user hasn't placed: Clone Bay shares the Medbay's room; the rest
/// each need an empty room of their own.
public enum BuyableSystems {
    /// Systems players can buy, most commonly wanted first (fills empty rooms in this order).
    /// Core systems first, then subsystems (their own cap, so a free slot always deserves a room),
    /// then the optional main systems.
    public static let priority: [SystemKind] = [
        .shields, .engines, .oxygen, .weapons, .pilot, .doors, .sensors, .battery, .medbay,
        .drones, .teleporter, .cloaking, .hacking, .mind,
    ]

    /// FTL caps a ship at 8 main systems and 4 subsystems (Medbay/Clone Bay count once).
    public static let mainCap = 8, subCap = 4
    static let subsystems: Set<SystemKind> = [.pilot, .sensors, .doors, .battery]

    /// Medbay and Clone Bay are one slot; everything else is its own.
    static func slot(_ k: SystemKind) -> SystemKind { k == .clonebay ? .medbay : k }

    public struct Plan: Equatable {
        public var placed: [SystemAssignment]      // new start="false" assignments
        public var unplaced: [SystemKind]          // no room left for these
        /// How many more main systems / subsystems the player can still buy (FTL's caps).
        public var mainSlotsLeft = 0, subSlotsLeft = 0
        /// Buyable systems that can't be bought because of the caps would have no room — real problems only.
        public var blockingMain: [SystemKind] = [], blockingSub: [SystemKind] = []
        /// Main systems with no room, but the cap is already covered by other reserved rooms.
        public var optionalMain: [SystemKind] = []
    }

    /// Main systems / subsystems the ship has (installed or reserved) — Medbay+Clone Bay once.
    public static func counts(_ systems: [SystemAssignment], startOnly: Bool) -> (main: Int, sub: Int) {
        let kinds = Set(systems.filter { !startOnly || $0.start }.map { slot($0.kind) })
        return (kinds.filter { !subsystems.contains($0) && $0 != .artillery }.count + (kinds.contains(.artillery) ? 1 : 0),
                kinds.filter { subsystems.contains($0) }.count)
    }

    public static func plan(_ ship: Ship, catalog: GameCatalog?) -> Plan {
        let have = Set(ship.systems.map(\.kind))
        var usedRooms = Set(ship.systems.map(\.roomID))
        var placed: [SystemAssignment] = []
        var unplaced: [SystemKind] = []

        // Clone Bay goes in with the Medbay (exclusive alternatives in FTL)
        if !have.contains(.clonebay), let med = ship.systems.first(where: { $0.kind == .medbay }) {
            placed.append(SystemAssignment(kind: .clonebay, roomID: med.roomID, power: 1, start: false))
        }
        // …and a ship that starts with a Clone Bay keeps the Medbay alternative in that same room
        if !have.contains(.medbay), let clone = ship.systems.first(where: { $0.kind == .clonebay }),
           let room = ship.room(id: clone.roomID) {
            let img = catalog?.interiorChoices(for: .medbay, w: room.w, h: room.h).first
            placed.append(SystemAssignment(kind: .medbay, roomID: clone.roomID, power: 1, start: false, interiorImage: img))
        }

        for k in priority where !have.contains(k) && !placed.contains(where: { $0.kind == k }) {
            let empty = ship.rooms.filter { !usedRooms.contains($0.id) }
            // prefer a room FTL has art for (smallest that fits), else any empty room
            let fitting = empty.filter { SystemSizes.fits(k, w: $0.w, h: $0.h, catalog: catalog) }
                .sorted { $0.w * $0.h < $1.w * $1.h }
            guard let room = fitting.first ?? empty.sorted(by: { $0.w * $0.h > $1.w * $1.h }).first else {
                unplaced.append(k); continue
            }
            usedRooms.insert(room.id)
            let img = catalog?.interiorChoices(for: k, w: room.w, h: room.h).first
            placed.append(SystemAssignment(kind: k, roomID: room.id, power: 1, start: false, interiorImage: img))
            // a Medbay placed now also brings its Clone Bay alternative
            if k == .medbay, !have.contains(.clonebay) {
                placed.append(SystemAssignment(kind: .clonebay, roomID: room.id, power: 1, start: false))
            }
        }
        if !have.contains(.clonebay), !have.contains(.medbay), !placed.contains(where: { $0.kind == .clonebay }) {
            unplaced.append(.clonebay)
        }
        var plan = Plan(placed: placed, unplaced: unplaced)
        // caps: what can the player still buy, and does a missing room actually stop them?
        let installed = counts(ship.systems, startOnly: true)
        plan.mainSlotsLeft = max(0, mainCap - installed.main)
        plan.subSlotsLeft = max(0, subCap - installed.sub)
        let haveSlots = Set(ship.systems.map { slot($0.kind) })
        let reservedMain = Set((ship.systems.filter { !$0.start } + placed).map { slot($0.kind) })
            .filter { !subsystems.contains($0) && !Set(ship.systems.filter(\.start).map { slot($0.kind) }).contains($0) }
        let reservedSub = Set((ship.systems.filter { !$0.start } + placed).map { slot($0.kind) })
            .filter { subsystems.contains($0) && !Set(ship.systems.filter(\.start).map { slot($0.kind) }).contains($0) }
        let unplacedMain = unplaced.filter { !subsystems.contains($0) && !haveSlots.contains(slot($0)) }
        let unplacedSub = unplaced.filter { subsystems.contains($0) }
        if reservedMain.count >= plan.mainSlotsLeft { plan.optionalMain = unplacedMain } else { plan.blockingMain = unplacedMain }
        if reservedSub.count < plan.subSlotsLeft { plan.blockingSub = unplacedSub }
        return plan
    }

    /// The ship as exported: its own systems plus the auto-placed buyable ones.
    public static func completed(_ ship: Ship, catalog: GameCatalog?) -> Ship {
        var s = ship
        s.systems += plan(ship, catalog: catalog).placed
        return s
    }
}
