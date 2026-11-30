import Foundation

public extension Ship {
    /// Room indices grouped into door-connected components, largest first.
    func roomComponents() -> [[Int]] {
        var adj = [Int: Set<Int>]()
        for d in doors {
            if case let (a?, b?) = doorRooms(d), a != b { adj[a, default: []].insert(b); adj[b, default: []].insert(a) }
        }
        var seen = Set<Int>(), comps: [[Int]] = []
        for start in rooms.indices where !seen.contains(start) {
            var comp: [Int] = [], stack = [start]
            seen.insert(start)
            while let n = stack.popLast() {
                comp.append(n)
                for m in adj[n] ?? [] where seen.insert(m).inserted { stack.append(m) }
            }
            comps.append(comp.sorted())
        }
        // the "main" ship is the biggest component (ties: the one with Piloting)
        let pilotRoom = systems.first { $0.kind == .pilot }.flatMap { s in rooms.firstIndex { $0.id == s.roomID } }
        return comps.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            return pilotRoom.map { a.contains($0) } ?? false
        }
    }

    /// Rooms not connected (through inside doors) to the main body of the ship.
    var strandedRooms: [Int] { Array(roomComponents().dropFirst().joined()).sorted() }

    /// Human name for a room: its system, else its size and position.
    func roomLabel(_ i: Int) -> String {
        guard rooms.indices.contains(i) else { return "room \(i)" }
        let r = rooms[i]
        if let s = systems(inRoom: r.id).first { return "\(s.kind.displayName) room" }
        if let g = r.groupID, let s = groupMembers(g).lazy.compactMap({ self.systems(inRoom: $0.id).first }).first {
            return "\(s.kind.displayName) room (part)"
        }
        return "\(r.w)×\(r.h) room at (\(r.x), \(r.y))"
    }

    /// Add one door from each stranded group of rooms to a neighbouring room of the main ship.
    /// Returns how many doors were added. Rooms with no neighbour at all are left alone.
    @discardableResult
    mutating func addMissingDoors() -> Int {
        var added = 0
        while true {
            let comps = roomComponents()
            guard comps.count > 1 else { return added }
            let main = Set(comps[0])
            var progress = false
            for comp in comps.dropFirst() {
                // shortest shared wall between a room in this component and one in the main ship
                var best: (Door, Int)?
                for i in comp { for j in main {
                    if let d = sharedWallDoor(rooms[i], rooms[j]) {
                        let len = sharedWallLength(rooms[i], rooms[j])
                        if best == nil || len > best!.1 { best = (d, len) }
                    }
                } }
                if let (d, _) = best, !doors.contains(where: { $0.x == d.x && $0.y == d.y && $0.vertical == d.vertical }) {
                    doors.append(d); added += 1; progress = true
                    break   // recompute components after each door
                }
            }
            if !progress { return added }
        }
    }

    private func sharedWallLength(_ a: Room, _ b: Room) -> Int {
        if a.x + a.w == b.x || b.x + b.w == a.x { return max(0, min(a.y + a.h, b.y + b.h) - max(a.y, b.y)) }
        if a.y + a.h == b.y || b.y + b.h == a.y { return max(0, min(a.x + a.w, b.x + b.w) - max(a.x, b.x)) }
        return 0
    }

    private func sharedWallDoor(_ a: Room, _ b: Room) -> Door? {
        ShapedRooms.joiningDoor(.init(x: a.x, y: a.y, w: a.w, h: a.h), .init(x: b.x, y: b.y, w: b.w, h: b.h))
    }
}
