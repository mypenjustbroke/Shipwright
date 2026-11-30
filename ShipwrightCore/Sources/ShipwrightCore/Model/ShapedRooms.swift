import Foundation

public struct Tile: Hashable, Sendable {
    public var x: Int, y: Int
    public init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
}

/// FTL rooms are rectangles. A "shaped room" is a group of rectangles that the editor treats as one
/// room; in game the pieces are separate rooms joined by doors.
public enum ShapedRooms {
    public struct Rect: Hashable { public var x, y, w, h: Int }

    /// Split a tile set into rectangles: fewest pieces first, then the least wall between pieces
    /// (every shared wall becomes a wall + door in game, so shorter is cleaner).
    public static func decompose(_ tiles: Set<Tile>) -> [Rect] {
        func greedy(rowFirst: Bool) -> [Rect] {
            var left = tiles, out: [Rect] = []
            while let start = left.min(by: { rowFirst ? ($0.y, $0.x) < ($1.y, $1.x) : ($0.x, $0.y) < ($1.x, $1.y) }) {
                var w = 1, h = 1
                if rowFirst {
                    while left.contains(Tile(start.x + w, start.y)) { w += 1 }
                    while (0..<w).allSatisfy({ left.contains(Tile(start.x + $0, start.y + h)) }) { h += 1 }
                } else {
                    while left.contains(Tile(start.x, start.y + h)) { h += 1 }
                    while (0..<h).allSatisfy({ left.contains(Tile(start.x + w, start.y + $0)) }) { w += 1 }
                }
                for dx in 0..<w { for dy in 0..<h { left.remove(Tile(start.x + dx, start.y + dy)) } }
                out.append(Rect(x: start.x, y: start.y, w: w, h: h))
            }
            return out
        }
        /// Repeatedly carve out the largest rectangle that fits.
        func largestFirst() -> [Rect] {
            var left = tiles, out: [Rect] = []
            while !left.isEmpty {
                var best = Rect(x: 0, y: 0, w: 0, h: 0)
                for t in left {
                    // grow right as far as possible, then for each width grow down
                    var maxW = 0
                    while left.contains(Tile(t.x + maxW, t.y)) { maxW += 1 }
                    var w = maxW, h = 1
                    while w > 0 {
                        while (0..<w).allSatisfy({ left.contains(Tile(t.x + $0, t.y + h)) }) { h += 1 }
                        if w * h > best.w * best.h || (w * h == best.w * best.h && (t.y, t.x) < (best.y, best.x)) {
                            best = Rect(x: t.x, y: t.y, w: w, h: h)
                        }
                        w -= 1
                    }
                }
                for dx in 0..<best.w { for dy in 0..<best.h { left.remove(Tile(best.x + dx, best.y + dy)) } }
                out.append(best)
            }
            return out
        }
        let candidates = [greedy(rowFirst: true), greedy(rowFirst: false), largestFirst()]
        return candidates.min { a, b in
            (a.count, innerWallLength(a)) < (b.count, innerWallLength(b))
        }!
    }

    /// Total length (tiles) of walls shared between pieces.
    public static func innerWallLength(_ rects: [Rect]) -> Int {
        var total = 0
        for i in rects.indices { for j in (i + 1)..<rects.count {
            let a = rects[i], b = rects[j]
            if a.x + a.w == b.x || b.x + b.w == a.x { total += max(0, min(a.y + a.h, b.y + b.h) - max(a.y, b.y)) }
            else if a.y + a.h == b.y || b.y + b.h == a.y { total += max(0, min(a.x + a.w, b.x + b.w) - max(a.x, b.x)) }
        } }
        return total
    }

    public static func isConnected(_ tiles: Set<Tile>) -> Bool {
        guard let first = tiles.first else { return false }
        var seen: Set<Tile> = [first], stack = [first]
        while let t = stack.popLast() {
            for n in [Tile(t.x + 1, t.y), Tile(t.x - 1, t.y), Tile(t.x, t.y + 1), Tile(t.x, t.y - 1)]
            where tiles.contains(n) && seen.insert(n).inserted { stack.append(n) }
        }
        return seen.count == tiles.count
    }

    /// One door in the middle of the edge shared by two touching rectangles (nil if they don't touch).
    static func joiningDoor(_ a: Rect, _ b: Rect) -> Door? {
        if a.x + a.w == b.x || b.x + b.w == a.x {          // side by side → vertical door
            let x = a.x + a.w == b.x ? b.x : a.x
            let lo = max(a.y, b.y), hi = min(a.y + a.h, b.y + b.h)
            guard hi > lo else { return nil }
            return Door(x: x, y: (lo + hi - 1) / 2, vertical: true)
        }
        if a.y + a.h == b.y || b.y + b.h == a.y {          // stacked → horizontal door
            let y = a.y + a.h == b.y ? b.y : a.y
            let lo = max(a.x, b.x), hi = min(a.x + a.w, b.x + b.w)
            guard hi > lo else { return nil }
            return Door(x: (lo + hi - 1) / 2, y: y, vertical: false)
        }
        return nil
    }
}

public enum ShapeError: Error, CustomStringConvertible, Equatable {
    case empty, notConnected, overlaps
    public var description: String {
        switch self {
        case .empty: return "Paint some tiles first."
        case .notConnected: return "The shape has separate pieces — every tile must touch another one."
        case .overlaps: return "The shape overlaps an existing room."
        }
    }
}

public extension Ship {
    func groupMembers(_ group: UUID) -> [Room] { rooms.filter { $0.groupID == group } }

    /// All tiles covered by a room's group (or just the room).
    func tiles(ofRoom id: UUID) -> Set<Tile> {
        guard let r = room(id: id) else { return [] }
        let members = r.groupID.map { groupMembers($0) } ?? [r]
        var t = Set<Tile>()
        for m in members { for dx in 0..<m.w { for dy in 0..<m.h { t.insert(Tile(m.x + dx, m.y + dy)) } } }
        return t
    }

    /// Create a shaped room from painted tiles. Returns the id of its largest piece.
    @discardableResult
    mutating func makeShapedRoom(_ tiles: Set<Tile>) throws -> UUID {
        guard !tiles.isEmpty else { throw ShapeError.empty }
        guard ShapedRooms.isConnected(tiles) else { throw ShapeError.notConnected }
        guard !tiles.contains(where: { t in rooms.contains { $0.contains(tileX: t.x, tileY: t.y) } }) else { throw ShapeError.overlaps }
        let rects = ShapedRooms.decompose(tiles)
        let group: UUID? = rects.count > 1 ? UUID() : nil
        let pieces = rects.map { Room(x: $0.x, y: $0.y, w: $0.w, h: $0.h, groupID: group) }
        rooms += pieces
        // join every touching pair of pieces with one door
        for i in rects.indices { for j in (i + 1)..<rects.count {
            if let d = ShapedRooms.joiningDoor(rects[i], rects[j]),
               !doors.contains(where: { $0.x == d.x && $0.y == d.y && $0.vertical == d.vertical }) { doors.append(d) }
        } }
        return pieces.max { $0.w * $0.h < $1.w * $1.h }!.id
    }

    /// Move a room — or its whole shaped group — by whole tiles.
    mutating func moveRoomOrGroup(id: UUID, dx: Int, dy: Int) -> Bool {
        guard let r = room(id: id) else { return false }
        guard let g = r.groupID else { return moveRoom(id: id, dx: dx, dy: dy) }
        guard dx != 0 || dy != 0 else { return false }
        let memberIDs = Set(groupMembers(g).map(\.id))
        var moved = rooms
        for i in moved.indices where memberIDs.contains(moved[i].id) { moved[i].x += dx; moved[i].y += dy }
        for a in moved where memberIDs.contains(a.id) {
            if moved.contains(where: { !memberIDs.contains($0.id) && $0.overlaps(a) }) { return false }
        }
        // doors touching only the group (internal joins + its airlocks) travel with it
        let memberIdx = Set(rooms.indices.filter { memberIDs.contains(rooms[$0].id) })
        let owned = doors.indices.filter { j in
            let (a, b) = doorRooms(doors[j])
            let sides = [a, b]
            return sides.contains { $0.map(memberIdx.contains) == true } && sides.allSatisfy { $0 == nil || memberIdx.contains($0!) }
        }
        rooms = moved
        for j in owned { doors[j].x += dx; doors[j].y += dy }
        pruneDanglingDoors()
        return true
    }

    /// Delete a room, or every piece of its shaped group.
    mutating func deleteRoomOrGroup(id: UUID) {
        guard let r = room(id: id) else { return }
        if let g = r.groupID { for m in groupMembers(g) { deleteRoom(id: m.id) } } else { deleteRoom(id: id) }
        pruneDanglingDoors()
    }

    /// Re-split a shaped room with the current algorithm (fewer/shorter inside walls).
    /// Keeps its systems (moved to the new main piece) and its outside doors. Returns the new main piece id.
    @discardableResult
    mutating func resplit(_ group: UUID) -> UUID? {
        let members = groupMembers(group)
        guard let any = members.first else { return nil }
        let tiles = self.tiles(ofRoom: any.id)
        let memberIDs = Set(members.map(\.id))
        let memberIdx = Set(rooms.indices.filter { memberIDs.contains(rooms[$0].id) })
        // inside doors (both sides in this group) are rebuilt; everything else stays where it is
        let snapshot = self
        doors.removeAll { d in
            let (a, b) = snapshot.doorRooms(d)
            return a.map(memberIdx.contains) == true && b.map(memberIdx.contains) == true
        }
        let carried = systems.filter { memberIDs.contains($0.roomID) }
        systems.removeAll { memberIDs.contains($0.roomID) }
        rooms.removeAll { memberIDs.contains($0.id) }
        guard let main = try? makeShapedRoom(tiles) else { self = snapshot; return nil }
        for var sys in carried { sys.roomID = main; systems.append(sys) }
        refreshInteriors(catalog: nil)
        return main
    }

    /// Re-split every shaped room. Returns how many changed.
    @discardableResult
    mutating func resplitAllShapes() -> Int {
        var changed = 0
        for g in Set(rooms.compactMap(\.groupID)) {
            let before = groupMembers(g).map { ShapedRooms.Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h) }
            let tiles = self.tiles(ofRoom: groupMembers(g)[0].id)
            let after = ShapedRooms.decompose(tiles)
            if (after.count, ShapedRooms.innerWallLength(after)) < (before.count, ShapedRooms.innerWallLength(before)) {
                resplit(g); changed += 1
            }
        }
        return changed
    }

    /// Turn a shaped room back into independent rectangles.
    mutating func ungroup(_ group: UUID) {
        for i in rooms.indices where rooms[i].groupID == group { rooms[i].groupID = nil }
    }
}

public enum JoinError: Error, CustomStringConvertible, Equatable {
    case needTwo, notTouching
    public var description: String {
        switch self {
        case .needTwo: return "Shift-click at least two rooms to join."
        case .notTouching: return "Those rooms don't all touch each other — joined rooms must form one connected shape."
        }
    }
}

public extension Ship {
    /// Merge rooms (and any shaped rooms they belong to) into one shaped room.
    /// Inside doors are rebuilt, outside doors kept. Systems: one per room is allowed (Medbay +
    /// Clone Bay may share), so the largest room's system wins; the others are returned as dropped.
    @discardableResult
    mutating func joinRooms(_ ids: Set<UUID>) throws -> (main: UUID, dropped: [SystemKind]) {
        // expand to whole groups
        var memberIDs = Set<UUID>()
        for id in ids {
            guard let r = room(id: id) else { continue }
            if let g = r.groupID { groupMembers(g).forEach { memberIDs.insert($0.id) } } else { memberIDs.insert(id) }
        }
        let distinctUnits = Set(rooms.filter { memberIDs.contains($0.id) }.map { $0.groupID ?? $0.id })
        guard distinctUnits.count >= 2 else { throw JoinError.needTwo }
        var tiles = Set<Tile>()
        for r in rooms where memberIDs.contains(r.id) {
            for dx in 0..<r.w { for dy in 0..<r.h { tiles.insert(Tile(r.x + dx, r.y + dy)) } }
        }
        guard ShapedRooms.isConnected(tiles) else { throw JoinError.notTouching }

        // pick which systems survive: largest room first
        let byArea = rooms.filter { memberIDs.contains($0.id) }.sorted { $0.w * $0.h > $1.w * $1.h }
        var kept: [SystemAssignment] = [], dropped: [SystemKind] = []
        for r in byArea {
            for sys in systems(inRoom: r.id) {
                let compatible = kept.isEmpty || kept.allSatisfy { [.medbay, .clonebay].contains($0.kind) } && [.medbay, .clonebay].contains(sys.kind)
                    && !kept.contains { $0.kind == sys.kind }
                if compatible { kept.append(sys) } else { dropped.append(sys.kind) }
            }
        }

        let snapshot = self
        let memberIdx = Set(rooms.indices.filter { memberIDs.contains(rooms[$0].id) })
        doors.removeAll { d in
            let (a, b) = snapshot.doorRooms(d)
            return a.map(memberIdx.contains) == true && b.map(memberIdx.contains) == true
        }
        systems.removeAll { memberIDs.contains($0.roomID) }
        rooms.removeAll { memberIDs.contains($0.id) }
        do {
            let main = try makeShapedRoom(tiles)
            for var s in kept { s.roomID = main; systems.append(s) }
            return (main, dropped)
        } catch {
            self = snapshot
            throw error
        }
    }
}
