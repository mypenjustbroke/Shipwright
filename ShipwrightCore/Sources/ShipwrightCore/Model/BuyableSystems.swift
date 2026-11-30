import Foundation

/// FTL's shops sell any system a ship doesn't have, but a bought system only installs if the ship's
/// blueprint gives it a room (`start="false"`). Every stock ship lists all of them. This works out a
/// room for each buyable system the user hasn't placed: Clone Bay shares the Medbay's room; the rest
/// each need an empty room of their own.
public enum BuyableSystems {
    /// Systems players can buy, most commonly wanted first (fills empty rooms in this order).
    public static let priority: [SystemKind] = [
        .shields, .engines, .oxygen, .weapons, .pilot, .medbay, .doors, .sensors,
        .drones, .teleporter, .cloaking, .hacking, .mind, .battery,
    ]

    public struct Plan: Equatable {
        public var placed: [SystemAssignment]      // new start="false" assignments
        public var unplaced: [SystemKind]          // no room left for these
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

        for k in priority where !have.contains(k) {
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
        return Plan(placed: placed, unplaced: unplaced)
    }

    /// The ship as exported: its own systems plus the auto-placed buyable ones.
    public static func completed(_ ship: Ship, catalog: GameCatalog?) -> Ship {
        var s = ship
        s.systems += plan(ship, catalog: catalog).placed
        return s
    }
}
