import XCTest
import CoreGraphics
@testable import ShipwrightCore

/// A small needle-like test ship built from scratch.
func sampleShip(style: HullStyle = .engi) -> Ship {
    var s = Ship(targetSlot: "PLAYER_SHIP_CIRCLE", name: "The Test", shipClass: "Test", desc: "Test ship.")
    let specs: [(Int, Int, Int, Int, SystemKind?)] = [
        (0, 0, 2, 2, .engines), (2, 0, 1, 2, .oxygen), (3, 0, 2, 2, .shields), (5, 0, 2, 2, .weapons), (7, 0, 1, 2, .pilot),
    ]
    for (x, y, w, h, k) in specs {
        let r = Room(x: x, y: y, w: w, h: h)
        s.rooms.append(r)
        if let k { s.systems.append(SystemAssignment(kind: k, roomID: r.id, power: 2)) }
    }
    s.doors = [Door(x: 2, y: 0, vertical: true), Door(x: 3, y: 1, vertical: true),
               Door(x: 5, y: 0, vertical: true), Door(x: 7, y: 1, vertical: true), Door(x: 0, y: 2, vertical: false)]
    s.weaponSlots = 2
    s.weapons = ["BOMB_BREACH_1"]
    s.mounts = [WeaponMount(x: 200, y: -12, mirror: true, slide: .up), WeaponMount(x: 200, y: 82, slide: .down)]
    s.crew = [CrewEntry(species: "engi", count: 2)]
    s.art = .generated(HullParams(style: style, nose: 0, tail: 0, fins: 0, pods: 0))
    return s
}

final class LayoutIOTests: XCTestCase {
    func testTxtRoundTrip() {
        let src = "X_OFFSET\n3\nY_OFFSET\n2\nVERTICAL\n0\nELLIPSE\n245\n220\n-10\n0\nROOM\n0\n0\n0\n2\n2\nDOOR\n2\n0\n0\n1\n1\n"
        let t = LayoutText.parse(src)
        XCTAssertEqual(t.xOffset, 3); XCTAssertEqual(t.ellipse, ShieldEllipse(a: 245, b: 220, x: -10, y: 0))
        XCTAssertEqual(t.rooms.first, .init(id: 0, x: 0, y: 0, w: 2, h: 2))
        XCTAssertEqual(LayoutText.parse(t.serialized()), t)
    }

    func testXmlRoundTrip() throws {
        var l = LayoutXML()
        l.imgX = -50; l.imgY = -70; l.imgW = 700; l.imgH = 210; l.floorX = 43; l.floorY = 63
        l.mounts = [.init(x: 196, y: 22, rotate: true, mirror: true, gib: 2, slide: "up")]
        l.gibs = [.init(x: 0, y: 0, velocity: Range2(0.2, 0.6), direction: Range2(150, 210), angular: Range2(-0.4, 0.4))]
        XCTAssertEqual(try LayoutXML.parse(l.serialized()), l)
    }
}

final class ZipTests: XCTestCase {
    func testZipRoundTrip() {
        var z = ZipWriter()
        z.add("data/a.txt", Data("hello".utf8)); z.add("img/b.png", Data([0, 1, 2, 255]))
        let e = ZipReader.entries(z.build())
        XCTAssertEqual(e["data/a.txt"], Data("hello".utf8)); XCTAssertEqual(e["img/b.png"], Data([0, 1, 2, 255]))
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF43926)
    }
}

final class ValidatorTests: XCTestCase {
    func testSampleShipIsValid() {
        let errs = Validator.check(sampleShip()).filter { $0.severity == .error }
        XCTAssertEqual(errs, [])
    }

    func testCatchesProblems() {
        var s = sampleShip()
        s.rooms.append(Room(x: 20, y: 0, w: 1, h: 1))                // unreachable
        s.rooms.append(Room(x: 0, y: 0, w: 1, h: 1))                 // overlaps engines
        s.doors.append(Door(x: 40, y: 40, vertical: true))           // floating
        s.mounts = []
        let msgs = Validator.check(s).filter { $0.severity == .error }.map(\.message).joined(separator: "|")
        XCTAssertTrue(msgs.contains("overlap")); XCTAssertTrue(msgs.contains("No inside door"))
        XCTAssertTrue(msgs.contains("isn't touching")); XCTAssertTrue(msgs.contains("mount"))
    }

    func testDeleteRoomRemovesItsSystemAndDanglingDoors() {
        var s = sampleShip()
        let eng = s.rooms[0].id
        s.deleteRoom(id: eng)
        XCTAssertFalse(s.systems.contains { $0.roomID == eng })
        XCTAssertFalse(s.doors.contains { $0.x == 0 && $0.y == 2 })   // airlock under engines
        XCTAssertTrue(s.doors.contains { $0.x == 2 && $0.y == 0 })    // now an airlock on oxygen, kept
    }
}

final class ArtTests: XCTestCase {
    func testEveryHullPartRendersInEveryStyle() {
        XCTAssertEqual(HullParams.combinations, 14256)
        var s = sampleShip()
        func check(_ p: HullParams, _ label: String) {
            s.art = .generated(p)
            guard let h = HullGenerator.generate(s) else { return XCTFail("no hull for \(label)") }
            XCTAssertLessThan(h.x, 0); XCTAssertLessThan(h.y, 0)
            XCTAssertGreaterThan(h.x + h.image.width, 8 * tileSize)
            XCTAssertGreaterThan(h.y + h.image.height, 2 * tileSize)
            let cv = Canvas(image: h.image)
            for r in s.rooms { for tx in r.x..<(r.x + r.w) { for ty in r.y..<(r.y + r.h) {
                XCTAssertEqual(cv.alpha(tx * tileSize + 17 - h.x, ty * tileSize + 17 - h.y), 255, "\(label) hole")
            } } }
        }
        for style in HullStyle.allCases {
            for n in 0..<HullParams.noseCount { check(HullParams(style: style, nose: n), "\(style) nose \(n)") }
            for t in 0..<HullParams.tailCount { check(HullParams(style: style, tail: t), "\(style) tail \(t)") }
            for f in 0..<HullParams.finCount { check(HullParams(style: style, fins: f), "\(style) fins \(f)") }
            for p in 0..<HullParams.podCount { check(HullParams(style: style, pods: p), "\(style) pods \(p)") }
        }
    }

    func testHullIsOpaqueUnderEveryRoom() {
        let s = sampleShip()
        let h = HullGenerator.generate(s)!
        let cv = Canvas(image: h.image)
        for r in s.rooms {
            for tx in r.x..<(r.x + r.w) { for ty in r.y..<(r.y + r.h) {
                let px = tx * tileSize + tileSize / 2 - h.x, py = ty * tileSize + tileSize / 2 - h.y
                XCTAssertEqual(cv.alpha(px, py), 255, "hole under tile \(tx),\(ty)")
            } }
        }
    }

    func testRenderBundle() throws {
        let b = try XCTUnwrap(ArtRenderer.render(sampleShip()))
        XCTAssertEqual(b.gibs.count, 6)
        XCTAssertEqual(b.miniship.width, 191)
        XCTAssertEqual(b.shield.width, b.ellipse.a * 2)
        XCTAssertGreaterThan(b.ellipse.a * 2, b.hull.width)
    }

    /// Writes preview PNGs for eyeballing: `SHIPWRIGHT_PREVIEW_DIR=/tmp/x swift test`.
    func testWritePreviews() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_PREVIEW_DIR"] else { throw XCTSkip("no preview dir") }
        let url = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for style in HullStyle.allCases {
            for v in 0..<3 {
                var s = sampleShip(style: style)
                s.art = .generated(HullParams(style: style, nose: v, tail: v, fins: v, pods: v))
                let b = try XCTUnwrap(ArtRenderer.render(s))
                let cv = Canvas(w: b.hull.width + 20, h: b.hull.height * 2 + 30)
                cv.ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.13, blue: 0.2, alpha: 1))
                cv.ctx.fill(CGRect(x: 0, y: 0, width: cv.w, height: cv.h))
                cv.draw(b.hull, x: 10, y: 10)
                cv.draw(b.hull, x: 10, y: b.hull.height + 20)
                cv.draw(b.floor, x: 10 + b.floorX, y: b.hull.height + 20 + b.floorY)
                try PNG.encode(cv.image()).write(to: url.appendingPathComponent("\(style.rawValue)_\(v).png"))
            }
        }
    }
}

final class ImportExportTests: XCTestCase {
    func testImportEveryPlayerShip() throws {
        let c = try Fixture.requireCatalog()
        for e in c.playerShips {
            let s = try ShipImporter.importShip(e.blueprintName, from: c)
            XCTAssertFalse(s.rooms.isEmpty, e.blueprintName)
            XCTAssertFalse(s.systems.isEmpty, e.blueprintName)
            XCTAssertFalse(s.name.isEmpty, e.blueprintName)
            guard case .imported(let art) = s.art else { return XCTFail() }
            XCTAssertNotNil(PNG.image(art.base), e.blueprintName)
        }
    }

    func testKestrelExportRoundTrips() throws {
        let c = try Fixture.requireCatalog()
        let k = try ShipImporter.importShip("PLAYER_SHIP_HARD", from: c)
        XCTAssertEqual(k.name, "The Kestrel")
        let files = try ModExporter.files(for: k, catalog: c)
        let txt = LayoutText.parse(String(decoding: files["data/sw_player_ship_hard.txt"]!, as: UTF8.self))
        let orig = LayoutText.parse(try c.archive.readString("data/kestral.txt"))
        XCTAssertEqual(txt.rooms, orig.rooms.sorted { $0.id < $1.id })
        XCTAssertEqual(Set(txt.doors.map { "\($0.x),\($0.y),\($0.vertical),\(min($0.a, $0.b)),\(max($0.a, $0.b))" }),
                       Set(orig.doors.map { "\($0.x),\($0.y),\($0.vertical),\(min($0.a, $0.b)),\(max($0.a, $0.b))" }))
        let bp = String(decoding: files["data/blueprints.xml.append"]!, as: UTF8.self)
        XCTAssertTrue(bp.contains("<mod:findName type=\"shipBlueprint\" name=\"PLAYER_SHIP_HARD\">"))
        XCTAssertTrue(bp.contains("<name>The Kestrel</name>"))
        // the append must parse (with Slipstream's mod: namespace)
        let root = try FTLXML.parse(bp)
        XCTAssertEqual(root.descendants(named: "shipBlueprint").count, 1)
        let xml = try LayoutXML.parse(String(decoding: files["data/sw_player_ship_hard.xml"]!, as: UTF8.self))
        let ox = try LayoutXML.parse(try c.archive.readString("data/kestral.xml"))
        XCTAssertEqual(xml.mounts, ox.mounts)
        XCTAssertEqual(xml.imgX, ox.imgX); XCTAssertEqual(xml.imgY, ox.imgY)
    }

    func testEveryImportedShipExports() throws {
        let c = try Fixture.requireCatalog()
        for e in c.playerShips {
            let s = try ShipImporter.importShip(e.blueprintName, from: c)
            let errs = Validator.check(s, catalog: c).filter { $0.severity == .error }
            XCTAssertEqual(errs, [], e.blueprintName)
            if errs.isEmpty {
                let zip = try ModExporter.ftlData(for: s, catalog: c)
                let entries = ZipReader.entries(zip)
                XCTAssertNotNil(entries["data/\(ModExporter.blueprintFile(for: e.blueprintName, catalog: c)).append"], e.blueprintName)
                XCTAssertEqual(entries.keys.filter { $0.contains("_gib") }.count, 6, e.blueprintName)
            }
        }
    }

    func testGeneratedShipExport() throws {
        let files = try ModExporter.files(for: sampleShip(), catalog: Fixture.catalog)
        XCTAssertNotNil(files["img/ship/sw_player_ship_circle_base.png"])
        let xml = try LayoutXML.parse(String(decoding: files["data/sw_player_ship_circle.xml"]!, as: UTF8.self))
        XCTAssertEqual(xml.mounts.count, 2)
        XCTAssertLessThan(xml.imgX, 0)
        // mount coordinates are converted into hull-image space
        XCTAssertEqual(xml.mounts[0].x, 200 - xml.imgX)
    }

    func testNormalizesNegativeRoomCoordinates() throws {
        var s = sampleShip()
        for i in s.rooms.indices { s.rooms[i].x -= 3; s.rooms[i].y += 2 }
        for i in s.doors.indices { s.doors[i].x -= 3; s.doors[i].y += 2 }
        for i in s.mounts.indices { s.mounts[i].x -= 105; s.mounts[i].y += 70 }
        let files = try ModExporter.files(for: s, catalog: nil)
        let txt = LayoutText.parse(String(decoding: files["data/sw_player_ship_circle.txt"]!, as: UTF8.self))
        XCTAssertEqual(txt.rooms.map(\.x).min(), 0); XCTAssertEqual(txt.rooms.map(\.y).min(), 0)
        XCTAssertTrue(txt.doors.contains { $0.x == 2 && $0.y == 0 && $0.a == 0 && $0.b == 1 })
    }

    func testDocumentCodableRoundTrip() throws {
        let s = sampleShip()
        let d = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(Ship.self, from: d), s)
    }
}

final class EditingTests: XCTestCase {
    func testStarterShipIsValidAndExports() throws {
        let s = Ship.starter(catalog: Fixture.catalog)
        XCTAssertEqual(Validator.check(s, catalog: Fixture.catalog).filter { $0.severity == .error }, [])
        XCTAssertEqual(s.mounts.count, 3)
        XCTAssertNoThrow(try ModExporter.ftlData(for: s, catalog: Fixture.catalog))
    }

    func testAssignReplacesAndPicksInterior() throws {
        let c = try Fixture.requireCatalog()
        var s = sampleShip()
        let pilotRoom = s.rooms[4].id
        s.assign(.cloaking, toRoom: pilotRoom, catalog: c)
        XCTAssertEqual(s.systems(inRoom: pilotRoom).map(\.kind), [.cloaking])
        XCTAssertEqual(s.systems.first { $0.kind == .cloaking }?.interiorImage, "room_cloaking_4") // 1x2
        s.assign(.medbay, toRoom: s.rooms[0].id, catalog: c)
        s.assign(.clonebay, toRoom: s.rooms[0].id, catalog: c)
        XCTAssertEqual(Set(s.systems(inRoom: s.rooms[0].id).map(\.kind)), [.medbay, .clonebay])
        XCTAssertEqual(s.systems.first { $0.kind == .clonebay }?.start, false)
    }

    func testToggleDoorRejectsInteriorAndSpace() {
        var s = sampleShip()
        let n = s.doors.count
        s.toggleDoor(x: 1, y: 0, vertical: true)      // inside the 2x2 engines room
        s.toggleDoor(x: 30, y: 30, vertical: true)    // open space
        XCTAssertEqual(s.doors.count, n)
        s.toggleDoor(x: 2, y: 0, vertical: true)      // existing → removed
        XCTAssertEqual(s.doors.count, n - 1)
    }

    func testMoveRoomBlocksOverlap() {
        var s = sampleShip()
        XCTAssertFalse(s.moveRoom(id: s.rooms[0].id, dx: 1, dy: 0))
        XCTAssertTrue(s.moveRoom(id: s.rooms[4].id, dx: 0, dy: 3))
    }
}

final class PathInputTests: XCTestCase {
    func testCleansPastedPaths() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        XCTAssertEqual(PathInput.clean("  \"/Users/me/Slipstream Mod Manager/mods/\"  "), "/Users/me/Slipstream Mod Manager/mods")
        XCTAssertEqual(PathInput.clean(#"/Users/me/Slipstream\ Mod\ Manager/modman.command"#), "/Users/me/Slipstream Mod Manager/modman.command")
        XCTAssertEqual(PathInput.clean("~/Games/mods"), home + "/Games/mods")
        XCTAssertEqual(PathInput.clean("file:///Users/me/My%20Mods/"), "/Users/me/My Mods")
        XCTAssertEqual(PathInput.clean("'/tmp/x (1)'"), "/tmp/x (1)")
        XCTAssertEqual(PathInput.clean(""), "")
    }
}

final class ConnectivityTests: XCTestCase {
    func testNamesOnlyTheStrandedRoomsEvenWhenRoomZeroIsOne() {
        var s = sampleShip()
        // cut the engines (room 0) off: remove the door between engines and oxygen
        s.doors.removeAll { $0.x == 2 && $0.y == 0 && $0.vertical }
        XCTAssertEqual(s.strandedRooms, [0])
        let msg = Validator.check(s).first { $0.message.contains("No inside door") }?.message ?? ""
        XCTAssertTrue(msg.contains("Engines room"), msg)
        XCTAssertFalse(msg.contains("4 room"), msg)
    }

    func testAddMissingDoorsReconnects() {
        var s = sampleShip()
        s.doors.removeAll { $0.vertical && (($0.x == 2 && $0.y == 0) || ($0.x == 7 && $0.y == 1)) }   // strand engines + pilot
        XCTAssertEqual(Set(s.strandedRooms), [0, 4])
        XCTAssertEqual(s.addMissingDoors(), 2)
        XCTAssertTrue(s.strandedRooms.isEmpty)
        XCTAssertFalse(Validator.check(s).contains { $0.message.contains("No inside door") })
    }

    func testUsersCardozoShipIfPresent() throws {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/Cardozo.ftlship")
        guard let d = try? Data(contentsOf: url) else { throw XCTSkip("no Cardozo.ftlship") }
        var s = try JSONDecoder().decode(Ship.self, from: d)
        s.addMissingDoors()
        XCTAssertTrue(s.strandedRooms.isEmpty)
    }
}

final class SystemSizeTests: XCTestCase {
    func testSizesFromGameMatchFallback() throws {
        let c = try Fixture.requireCatalog()
        for k in SystemKind.allCases {
            XCTAssertEqual(SystemSizes.sizes(for: k, catalog: c), SystemSizes.sizes(for: k, catalog: nil), "\(k)")
        }
        XCTAssertFalse(SystemSizes.fits(.shields, w: 1, h: 2, catalog: c))
        XCTAssertTrue(SystemSizes.fits(.shields, w: 2, h: 2, catalog: c))
        XCTAssertTrue(SystemSizes.fits(.teleporter, w: 3, h: 1, catalog: c))     // no interior art → any size
        XCTAssertFalse(SystemSizes.fits(.weapons, w: 10, h: 2, catalog: nil))
    }

    func testValidatorWarnsOnMisfit() {
        var s = sampleShip()
        let r = s.rooms[4].id      // 1×2 pilot room
        s.systems.removeAll { $0.roomID == r }
        s.systems.append(SystemAssignment(kind: .shields, roomID: r, power: 1))
        s.systems.removeAll { $0.kind == .shields && $0.roomID != r }
        XCTAssertTrue(Validator.check(s).contains { $0.message.contains("Shields is in a 1×2 room") })
    }
}

final class AttributionTests: XCTestCase {
    func testCreatorIsFixedAndEditorIsReplaceable() {
        var s = Ship()
        XCTAssertEqual(s.attributionLine, "A custom ship built with Shipwright.")
        s.recordEdit(by: "Ada")
        XCTAssertEqual(s.attributionLine, "A custom ship built by Ada with Shipwright.")
        s.recordEdit(by: "Ada")                       // creator editing their own ship: unchanged
        XCTAssertNil(s.lastEditor)
        s.recordEdit(by: "Ana")
        XCTAssertEqual(s.attributionLine, "A custom ship built by Ada and customized by Ana.")
        s.recordEdit(by: "Ben")                          // next editor replaces the previous one
        XCTAssertEqual(s.attributionLine, "A custom ship built by Ada and customized by Ben.")
        XCTAssertEqual(s.creator, "Ada")
        s.recordEdit(by: "ada")                       // creator again: credit for Ben stays
        XCTAssertEqual(s.lastEditor, "Ben")
    }

    func testExportDescriptionAppendsAttributionWithoutDuplicates() throws {
        var s = sampleShip()
        s.recordEdit(by: "Ada")
        s.desc = ""
        XCTAssertEqual(s.exportDescription, "A custom ship built by Ada with Shipwright.")
        s.desc = "Fast and fragile. A custom ship by mypenjustbroke built with Shipwright."   // legacy sentence
        XCTAssertEqual(s.exportDescription, "Fast and fragile. A custom ship built by Ada with Shipwright.")
        let bp = ModExporter.blueprintAppend(s, assetName: "x")
        XCTAssertTrue(bp.contains("<desc>Fast and fragile. A custom ship built by Ada with Shipwright.</desc>"))
        // stored in the .ftlship and survives a round trip
        // with a version: "with Shipwright 1.1.", and older sentences (any version) are replaced, not duplicated
        Ship.appVersion = "1.1"
        defer { Ship.appVersion = "" }
        XCTAssertEqual(s.exportDescription, "Fast and fragile. A custom ship built by Ada with Shipwright 1.1.")
        s.desc = "Fast and fragile. A custom ship built by Ada with Shipwright 1.0."
        XCTAssertEqual(s.exportDescription, "Fast and fragile. A custom ship built by Ada with Shipwright 1.1.")
        s.desc = "Fast and fragile. A custom ship built by Ada with Shipwright."
        XCTAssertEqual(s.exportDescription, "Fast and fragile. A custom ship built by Ada with Shipwright 1.1.")
        Ship.appVersion = "1.1a"                       // letter suffix
        XCTAssertEqual(s.exportDescription, "Fast and fragile. A custom ship built by Ada with Shipwright 1.1a.")
        s.desc = "Fast and fragile. A custom ship built by Ada with Shipwright 1.1a."
        XCTAssertEqual(s.exportDescription, "Fast and fragile. A custom ship built by Ada with Shipwright 1.1a.")
        Ship.appVersion = ""
        s.desc = "Fast and fragile. A custom ship by mypenjustbroke built with Shipwright."
        let back = try JSONDecoder().decode(Ship.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.creator, "Ada")
        // older files without the fields still load
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sampleShip())) as! [String: Any]
        json.removeValue(forKey: "creator"); json.removeValue(forKey: "lastEditor")
        XCTAssertNil(try JSONDecoder().decode(Ship.self, from: JSONSerialization.data(withJSONObject: json)).creator)
    }
}

final class BuyableSystemsTests: XCTestCase {
    func testEveryBuyableSystemGetsARoomWhenThereAreEnough() throws {
        var s = sampleShip()                         // 5 rooms, all with systems
        for i in 0..<10 { s.rooms.append(Room(x: i, y: 3, w: 1, h: 2)) }   // plenty of empty rooms
        let plan = BuyableSystems.plan(s, catalog: Fixture.catalog)
        XCTAssertTrue(plan.unplaced.isEmpty, "\(plan.unplaced)")
        let kinds = Set(plan.placed.map(\.kind))
        XCTAssertTrue(kinds.isSuperset(of: [.drones, .teleporter, .hacking, .mind, .battery, .medbay, .clonebay, .doors, .sensors]))
        XCTAssertTrue(plan.placed.allSatisfy { !$0.start })
        // only Medbay + Clone Bay share a room
        let byRoom = Dictionary(grouping: plan.placed + s.systems, by: \.roomID)
        for (_, v) in byRoom where v.count > 1 { XCTAssertEqual(Set(v.map(\.kind)), [.medbay, .clonebay]) }
        // exported blueprint lists them with start="false"
        let bp = ModExporter.blueprintAppend(BuyableSystems.completed(s, catalog: Fixture.catalog), assetName: "x")
        XCTAssertTrue(bp.contains("<teleporter power=\"1\""))
        XCTAssertTrue(bp.contains("start=\"false\""))
    }

    func testWarnsWhenTooFewRooms() {
        let s = sampleShip()                         // no empty rooms, 4 main systems → 4 buyable slots
        let plan = BuyableSystems.plan(s, catalog: nil)
        XCTAssertFalse(plan.unplaced.isEmpty)
        XCTAssertEqual(plan.mainSlotsLeft, 4)
        XCTAssertTrue(Validator.check(s).contains { $0.message.contains("No room for") })
    }

    /// The user's Asym: 6 main systems + 3 subsystems, 3 empty rooms → only 2 more main systems can
    /// ever be bought, and 3 rooms are reserved, so Mind Control's missing room isn't a problem.
    func testCapMeansExtraRoomsArentNeeded() {
        var s = Ship()
        let kinds: [SystemKind] = [.shields, .engines, .oxygen, .weapons, .medbay, .cloaking, .pilot, .sensors, .doors]
        for (i, k) in kinds.enumerated() { let r = Room(x: i * 2, y: 0, w: 2, h: 2); s.rooms.append(r); s.systems.append(SystemAssignment(kind: k, roomID: r.id, power: 1)) }
        for i in 0..<3 { s.rooms.append(Room(x: i * 2, y: 2, w: 2, h: 2)) }
        let plan = BuyableSystems.plan(s, catalog: nil)
        XCTAssertEqual(plan.mainSlotsLeft, 2)
        XCTAssertEqual(plan.subSlotsLeft, 1)
        // battery (the free subsystem slot) gets a room first, then 2 rooms cover the 2 main slots
        XCTAssertTrue(plan.placed.contains { $0.kind == .battery })
        XCTAssertTrue(plan.blockingMain.isEmpty)
        XCTAssertTrue(plan.blockingSub.isEmpty)
        XCTAssertTrue(plan.optionalMain.contains(.mind))
        XCTAssertFalse(Validator.check(s).contains { $0.message.contains("No room for") })
    }

    func testRespectsSystemsTheUserPlaced() {
        var s = sampleShip()
        let r = Room(x: 0, y: 3, w: 2, h: 2); s.rooms.append(r)
        s.systems.append(SystemAssignment(kind: .teleporter, roomID: r.id, power: 1, start: false))
        let plan = BuyableSystems.plan(s, catalog: nil)
        XCTAssertFalse(plan.placed.contains { $0.kind == .teleporter })
    }
}
