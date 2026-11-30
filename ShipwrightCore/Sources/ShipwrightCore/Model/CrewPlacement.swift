import Foundation

/// Vanilla FTL has no "start in room X" setting for crew. It walks the starting crew in
/// blueprint order and seats each one at the next empty station, in this priority.
/// Shipwright turns your station choices into that order.
///
/// NOTE: the priority list is our best understanding of the game, not documented by Subset;
/// check the hangar preview after patching.
public enum CrewPlacement {
    public static let stationPriority: [SystemKind] = [.pilot, .engines, .shields, .weapons, .sensors, .doors]

    public struct Result: Equatable {
        /// One species per crew member, in the order to write them.
        public var order: [String]
        /// Station each member will end up at (nil = no free station; wanders).
        public var landsAt: [SystemKind?]
        /// Stations someone asked for that this ship can't honour.
        public var unmet: [SystemKind]
    }

    /// Stations that exist at game start, in seating order.
    public static func openStations(_ ship: Ship) -> [SystemKind] {
        let started = Set(ship.systems.filter(\.start).map(\.kind))
        return stationPriority.filter { started.contains($0) }
    }

    public static func resolve(_ ship: Ship) -> Result {
        var assigned: [SystemKind: String] = [:]
        var unassigned: [String] = []
        var unmet: [SystemKind] = []
        let stations = openStations(ship)
        for c in ship.crew {
            if c.count == 1, let st = c.station {
                if stations.contains(st), assigned[st] == nil { assigned[st] = c.species } else { unmet.append(st); unassigned.append(c.species) }
            } else {
                unassigned += Array(repeating: c.species, count: max(0, c.count))
            }
        }
        var order: [String] = [], lands: [SystemKind?] = []
        var pool = unassigned
        for (i, st) in stations.enumerated() {
            if let sp = assigned[st] {
                order.append(sp); lands.append(st)
            } else if !pool.isEmpty {
                order.append(pool.removeFirst()); lands.append(st)
            } else {
                // Nobody left to fill this gap, so every later request slides forward one station.
                var k = i
                for s in stations[(i + 1)...] where assigned[s] != nil {
                    unmet.append(s); order.append(assigned[s]!); lands.append(stations[k]); k += 1
                }
                break
            }
        }
        for sp in pool { order.append(sp); lands.append(nil) }
        return Result(order: order, landsAt: lands, unmet: unmet)
    }

    /// `<crewCount>` lines in placement order (consecutive same-species members merged).
    public static func crewCountLines(_ ship: Ship) -> [(species: String, amount: Int)] {
        let order = ship.crew.contains(where: { $0.station != nil }) ? resolve(ship).order
            : ship.crew.flatMap { Array(repeating: $0.species, count: max(0, $0.count)) }
        var lines: [(String, Int)] = []
        for sp in order {
            if let last = lines.last, last.0 == sp { lines[lines.count - 1].1 += 1 } else { lines.append((sp, 1)) }
        }
        return lines
    }
}
