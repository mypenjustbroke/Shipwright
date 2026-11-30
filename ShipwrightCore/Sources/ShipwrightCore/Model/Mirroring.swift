import Foundation

/// Mirroring for drawing rooms. Axes are stored doubled (in half-tiles) so they can sit on a
/// tile edge (even) or through the middle of a tile row/column (odd).
public enum MirrorMode: String, CaseIterable, Identifiable, Sendable {
    case off, topBottom, leftRight
    public var id: String { rawValue }
    public var displayName: String {
        switch self { case .off: return "Off"; case .topBottom: return "Top ↔ Bottom"; case .leftRight: return "Left ↔ Right" }
    }
}

public enum Mirror {
    /// Default axis (doubled): the centre of the existing rooms, or of `fallback` tiles if there are none.
    public static func autoAxis2(_ ship: Ship, mode: MirrorMode, fallback: Set<Tile> = []) -> Int {
        if let gb = ship.gridBounds {
            return mode == .leftRight ? gb.minX + gb.maxX : gb.minY + gb.maxY
        }
        guard !fallback.isEmpty else { return 0 }
        // nothing drawn yet: mirror across the shape's far edge so the copy sits right next to it
        return mode == .leftRight ? 2 * (fallback.map(\.x).max()! + 1) : 2 * (fallback.map(\.y).max()! + 1)
    }

    public static func tile(_ t: Tile, mode: MirrorMode, axis2: Int) -> Tile {
        switch mode {
        case .off: return t
        case .topBottom: return Tile(t.x, axis2 - 1 - t.y)
        case .leftRight: return Tile(axis2 - 1 - t.x, t.y)
        }
    }

    public static func tiles(_ ts: Set<Tile>, mode: MirrorMode, axis2: Int) -> Set<Tile> {
        Set(ts.map { tile($0, mode: mode, axis2: axis2) })
    }

    public static func room(_ r: Room, mode: MirrorMode, axis2: Int) -> Room {
        switch mode {
        case .off: return r
        case .topBottom: return Room(x: r.x, y: axis2 - r.y - r.h, w: r.w, h: r.h)
        case .leftRight: return Room(x: axis2 - r.x - r.w, y: r.y, w: r.w, h: r.h)
        }
    }
}

public extension Ship {
    /// Create a shaped room plus its mirror image. Overlapping/touching halves become one room;
    /// separate halves become two rooms. Returns the id of the first room created.
    @discardableResult
    mutating func makeShapedRoom(_ tiles: Set<Tile>, mirror mode: MirrorMode, axis2: Int) throws -> UUID {
        guard mode != .off else { return try makeShapedRoom(tiles) }
        let mirrored = Mirror.tiles(tiles, mode: mode, axis2: axis2)
        let combined = tiles.union(mirrored)
        if ShapedRooms.isConnected(combined) { return try makeShapedRoom(combined) }
        var trial = self
        let first = try trial.makeShapedRoom(tiles)
        try trial.makeShapedRoom(mirrored)
        self = trial
        return first
    }
}
