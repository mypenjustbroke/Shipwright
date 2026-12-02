import Foundation

/// How the reactor's starting power is spread over the systems a ship starts with.
///
/// FTL blueprints store only the reactor size (`<maxPower>`) and each system's starting
/// level (`power=`); the game hands out reactor bars to installed systems at the start of a
/// run. Piloting, Sensors, Doors and Backup Battery are subsystems and never draw reactor power.
public struct PowerBudget: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var kind: SystemKind
        public var level: Int
    }

    public var reactor: Int
    /// Installed systems that draw reactor power, in FTL's HUD order.
    public var consumers: [Line]
    /// Installed subsystems (free: powered by their own level, not the reactor).
    public var subsystems: [Line]

    /// FTL's reactor upgrade cap in a normal run.
    public static let upgradeCap = 25

    /// Order of the system bars along the bottom of FTL's HUD.
    static let hudOrder: [SystemKind] = [.shields, .engines, .oxygen, .medbay, .clonebay, .teleporter, .cloaking,
                                         .artillery, .mind, .hacking, .weapons, .drones,
                                         .pilot, .sensors, .doors, .battery]

    public init(_ ship: Ship) {
        reactor = ship.maxPower
        let installed = ship.systems.filter(\.start)
            .sorted { (Self.hudOrder.firstIndex(of: $0.kind) ?? 99) < (Self.hudOrder.firstIndex(of: $1.kind) ?? 99) }
            .map { Line(id: $0.id, kind: $0.kind, level: $0.power) }
        consumers = installed.filter { !$0.kind.isSubsystem }
        subsystems = installed.filter { $0.kind.isSubsystem }
    }

    /// Reactor bars needed to run every installed system at full level at once.
    public var demand: Int { consumers.reduce(0) { $0 + $1.level } }
    /// Bars left over when everything is on (negative = short).
    public var spare: Int { reactor - demand }
}

extension Ship {
    /// Set the starting level of the installed system `id`, clamped to what FTL allows.
    public mutating func setStartingLevel(_ level: Int, of id: UUID) {
        guard let i = systems.firstIndex(where: { $0.id == id }) else { return }
        systems[i].power = max(1, min(systems[i].kind.maxPower, level))
    }

    /// Grow the reactor so every installed system can be powered at once.
    public mutating func fitReactorToSystems() {
        maxPower = max(1, min(30, PowerBudget(self).demand))
    }
}
