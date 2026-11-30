import XCTest
@testable import ShipwrightCore

final class ShapeTests: XCTestCase {
    /// The user's arch: a 2-wide column each side and a 6-wide top span.
    func archTiles() -> Set<Tile> {
        var t = Set<Tile>()
        for x in 0..<10 { for y in 0..<2 { t.insert(Tile(x, y)) } }       // top span
        for y in 2..<5 { for x in [0, 1, 8, 9] { t.insert(Tile(x, y)) } } // legs
        return t
    }

    func testDecomposeArchIntoThreePieces() {
        let rects = ShapedRooms.decompose(archTiles())
        XCTAssertEqual(rects.count, 3)
        XCTAssertEqual(rects.reduce(0) { $0 + $1.w * $1.h }, archTiles().count)
    }

    func testMakeShapedRoomJoinsPiecesWithDoors() throws {
        var s = Ship()
        let big = try s.makeShapedRoom(archTiles())
        XCTAssertEqual(s.rooms.count, 3)
        XCTAssertEqual(Set(s.rooms.compactMap(\.groupID)).count, 1)
        XCTAssertEqual(s.doors.count, 2)
        for d in s.doors { let (a, b) = s.doorRooms(d); XCTAssertNotNil(a); XCTAssertNotNil(b); XCTAssertNotEqual(a, b) }
        XCTAssertEqual(s.tiles(ofRoom: big), archTiles())
        // valid on its own (connected via the joining doors)
        XCTAssertFalse(Validator.check(s).contains { $0.message.contains("No inside door") })
    }

    func testRejectsBadShapes() {
        var s = Ship()
        XCTAssertThrowsError(try s.makeShapedRoom([])) { XCTAssertEqual($0 as? ShapeError, .empty) }
        XCTAssertThrowsError(try s.makeShapedRoom([Tile(0, 0), Tile(5, 5)])) { XCTAssertEqual($0 as? ShapeError, .notConnected) }
        s.rooms = [Room(x: 0, y: 0, w: 1, h: 1)]
        XCTAssertThrowsError(try s.makeShapedRoom([Tile(0, 0), Tile(1, 0)])) { XCTAssertEqual($0 as? ShapeError, .overlaps) }
    }

    func testGroupMovesAndDeletesAsOne() throws {
        var s = Ship()
        let id = try s.makeShapedRoom(archTiles())
        XCTAssertTrue(s.moveRoomOrGroup(id: id, dx: 3, dy: 1))
        XCTAssertEqual(s.rooms.map(\.x).min(), 3)
        XCTAssertEqual(s.doors.count, 2)                                    // joins came along
        for d in s.doors { let (a, b) = s.doorRooms(d); XCTAssertNotNil(a); XCTAssertNotNil(b) }
        s.deleteRoomOrGroup(id: id)
        XCTAssertTrue(s.rooms.isEmpty); XCTAssertTrue(s.doors.isEmpty)
    }

    func testHullContoursCoverRoomsAndDiffer() {
        var s = sampleShip()
        var images: [Data] = []
        for contour in HullContour.allCases {
            for fill in [0, 40] {
                var look = HullLook(); look.contour = contour; look.fillGaps = fill; look.slope = 24
                s.art = .generated(HullParams(style: .federation, look: look))
                guard let h = HullGenerator.generate(s) else { return XCTFail("\(contour)") }
                let cv = Canvas(image: h.image)
                for r in s.rooms { for tx in r.x..<(r.x + r.w) { for ty in r.y..<(r.y + r.h) {
                    XCTAssertEqual(cv.alpha(tx * tileSize + 2 - h.x, ty * tileSize + 2 - h.y), 255, "\(contour) corner hole at \(tx),\(ty)")
                } } }
                images.append(PNG.encode(h.image))
            }
        }
        XCTAssertEqual(Set(images).count, HullContour.allCases.count, "each contour should look different (fill changes nothing without notches)")
    }

    func testFillGapsPlatesOverTheArchHole() throws {
        var s = Ship()
        try s.makeShapedRoom(archTiles())
        var look = HullLook(); look.fillGaps = 0
        s.art = .generated(HullParams(look: look))
        let open = HullGenerator.generate(s)!
        look.fillGaps = 95
        s.art = .generated(HullParams(look: look))
        let filled = HullGenerator.generate(s)!
        // centre of the arch's hole (tile 5, 3)
        let px = 5 * tileSize, py = 3 * tileSize + 17
        XCTAssertEqual(Canvas(image: open.image).alpha(px - open.x, py - open.y), 0)
        XCTAssertEqual(Canvas(image: filled.image).alpha(px - filled.x, py - filled.y), 255)
    }
}

final class MountEdgeTests: XCTestCase {
    func testAutoMountsAvoidNotches() throws {
        var s = Ship()
        var tiles = Set<Tile>()
        for x in 0..<10 { for y in 0..<2 { tiles.insert(Tile(x, y)) } }
        for y in 2..<5 { for x in [0, 1, 8, 9] { tiles.insert(Tile(x, y)) } }
        try s.makeShapedRoom(tiles)
        s.weaponSlots = 4
        s.autoPlaceMounts(.sides)
        for m in s.mounts where m.side == .bottom {
            XCTAssertEqual(m.y, 5 * tileSize + 12, "bottom mount should sit on the outer edge, not in the arch")
        }
    }
}

final class MirrorTests: XCTestCase {
    func testMirrorsAcrossShipCentre() {
        var s = Ship()
        s.rooms = [Room(x: 0, y: 0, w: 4, h: 4)]                       // centre line between rows 1 and 2
        let axis = Mirror.autoAxis2(s, mode: .topBottom)
        XCTAssertEqual(axis, 4)
        XCTAssertEqual(Mirror.tile(Tile(5, -2), mode: .topBottom, axis2: axis), Tile(5, 5))
        XCTAssertEqual(Mirror.room(Room(x: 5, y: -3, w: 2, h: 2), mode: .topBottom, axis2: axis).y, 5)
        XCTAssertEqual(Mirror.tile(Tile(6, 1), mode: .leftRight, axis2: Mirror.autoAxis2(s, mode: .leftRight)), Tile(-3, 1))
    }

    func testSeparateHalvesBecomeTwoRooms() throws {
        var s = Ship()
        s.rooms = [Room(x: 0, y: 0, w: 4, h: 4)]
        let nacelle: Set<Tile> = [Tile(5, -2), Tile(6, -2), Tile(7, -2), Tile(7, -1)]
        try s.makeShapedRoom(nacelle, mirror: .topBottom, axis2: Mirror.autoAxis2(s, mode: .topBottom))
        let all = Set(s.rooms.dropFirst().flatMap { r in (0..<r.w).flatMap { dx in (0..<r.h).map { Tile(r.x + dx, r.y + $0) } } })
        XCTAssertTrue(all.isSuperset(of: nacelle))
        XCTAssertTrue(all.contains(Tile(5, 5)) && all.contains(Tile(7, 4)))
        XCTAssertEqual(Set(s.rooms.compactMap(\.groupID)).count, 2)      // two shaped rooms, one per half
    }

    func testTouchingHalvesMerge() throws {
        var s = Ship()
        // painted across the axis edge: the mirror touches it, so it's one room
        try s.makeShapedRoom([Tile(0, 0), Tile(1, 0), Tile(1, 1)], mirror: .topBottom, axis2: 4)
        XCTAssertEqual(Set(s.rooms.compactMap(\.groupID)).count, 1)
    }
}

final class DecompositionQualityTests: XCTestCase {
    func testPrefersShortInsideWalls() {
        // the user's bottom room: 6 tiles on top, 4 underneath (left-aligned)
        var t = Set<Tile>()
        for x in 0..<6 { t.insert(Tile(x, 0)) }
        for x in 0..<4 { t.insert(Tile(x, 1)) }
        let rects = ShapedRooms.decompose(t)
        XCTAssertEqual(rects.count, 2)
        XCTAssertEqual(ShapedRooms.innerWallLength(rects), 1)          // 4×2 + 2×1, not 6×1 over 4×1
        XCTAssertTrue(rects.contains(.init(x: 0, y: 0, w: 4, h: 2)))
    }

    func testResplitFixesAnExistingBadShapeAndKeepsSystemsAndOuterDoors() throws {
        var s = Ship()
        let g = UUID()
        let top = Room(x: 0, y: 0, w: 6, h: 1, groupID: g), bottom = Room(x: 0, y: 1, w: 4, h: 1, groupID: g)
        s.rooms = [top, bottom, Room(x: 6, y: 0, w: 2, h: 2)]
        s.doors = [Door(x: 2, y: 1, vertical: false),          // the long inside wall's door
                   Door(x: 6, y: 0, vertical: true)]           // outside door to the neighbour
        s.systems = [SystemAssignment(kind: .engines, roomID: bottom.id, power: 2)]
        XCTAssertEqual(s.resplitAllShapes(), 1)
        let pieces = s.rooms.filter { $0.groupID != nil }
        XCTAssertEqual(Set(pieces.map { "\($0.w)x\($0.h)" }), ["4x2", "2x1"])
        XCTAssertEqual(s.systems.count, 1)
        XCTAssertTrue(pieces.contains { $0.id == s.systems[0].roomID })
        XCTAssertTrue(s.doors.contains { $0.x == 6 && $0.y == 0 && $0.vertical })   // outer door kept
        XCTAssertTrue(s.strandedRooms.isEmpty)
        XCTAssertEqual(s.resplitAllShapes(), 0)                                   // already optimal
    }
}

final class JoinTests: XCTestCase {
    func testJoinTwoTouchingRoomsKeepsLargestSystemAndOuterDoors() throws {
        var s = Ship()
        let a = Room(x: 0, y: 0, w: 2, h: 2), b = Room(x: 2, y: 0, w: 1, h: 1), c = Room(x: 3, y: 0, w: 1, h: 2)
        s.rooms = [a, b, c]
        s.doors = [Door(x: 2, y: 0, vertical: true),   // a|b  → becomes inside
                   Door(x: 3, y: 0, vertical: true)]   // b|c  → outside door, kept
        s.systems = [SystemAssignment(kind: .shields, roomID: a.id, power: 2), SystemAssignment(kind: .oxygen, roomID: b.id, power: 1)]
        let r = try s.joinRooms([a.id, b.id])
        XCTAssertEqual(r.dropped, [.oxygen])
        XCTAssertEqual(s.systems.map(\.kind), [.shields])
        XCTAssertTrue(s.groupMembers(s.room(id: r.main)!.groupID!).count >= 2)
        XCTAssertEqual(s.tiles(ofRoom: r.main).count, 5)
        XCTAssertTrue(s.doors.contains { $0.x == 3 && $0.y == 0 && $0.vertical })
        XCTAssertTrue(s.strandedRooms.isEmpty)
    }

    func testJoinRejectsSeparatedRooms() {
        var s = Ship()
        let a = Room(x: 0, y: 0, w: 1, h: 1), b = Room(x: 5, y: 0, w: 1, h: 1)
        s.rooms = [a, b]
        XCTAssertThrowsError(try s.joinRooms([a.id, b.id])) { XCTAssertEqual($0 as? JoinError, .notTouching) }
        XCTAssertEqual(s.rooms.count, 2)
        XCTAssertThrowsError(try s.joinRooms([a.id])) { XCTAssertEqual($0 as? JoinError, .needTwo) }
    }

    func testJoinMedbayAndClonebayRoomsKeepsBoth() throws {
        var s = Ship()
        let a = Room(x: 0, y: 0, w: 2, h: 2), b = Room(x: 2, y: 0, w: 1, h: 2)
        s.rooms = [a, b]
        s.systems = [SystemAssignment(kind: .medbay, roomID: a.id, power: 1), SystemAssignment(kind: .clonebay, roomID: b.id, power: 1, start: false)]
        let r = try s.joinRooms([a.id, b.id])
        XCTAssertTrue(r.dropped.isEmpty)
        XCTAssertEqual(Set(s.systems.map(\.kind)), [.medbay, .clonebay])
    }

    func testJoiningAnExistingShapeWithARoomExtendsIt() throws {
        var s = Ship()
        let main = try s.makeShapedRoom([Tile(0, 0), Tile(1, 0), Tile(0, 1)])
        let extra = Room(x: 1, y: 1, w: 1, h: 1); s.rooms.append(extra)
        let r = try s.joinRooms([main, extra.id])
        XCTAssertEqual(s.tiles(ofRoom: r.main).count, 4)
        XCTAssertEqual(s.rooms.count, 1)            // 2×2 square → one plain room
    }
}
