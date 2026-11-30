import XCTest
import CoreGraphics
@testable import ShipwrightCore

final class CustomizationTests: XCTestCase {
    func testOldFilesWithoutLookStillDecode() throws {
        let json = #"{"style":"engi","nose":1,"tail":2,"fins":0,"pods":1}"#
        let p = try JSONDecoder().decode(HullParams.self, from: Data(json.utf8))
        XCTAssertEqual(p.style, .engi); XCTAssertEqual(p.look, HullLook())
        let crew = try JSONDecoder().decode(CrewEntry.self, from: Data(#"{"id":"\#(UUID())","species":"human","count":2}"#.utf8))
        XCTAssertNil(crew.station)
    }

    func testEveryFlairOptionRendersAndCoversRooms() {
        var s = sampleShip()
        var look = HullLook()
        look.render = .pixel2; look.greebles = .heavy; look.windows = .heavy; look.weathering = .heavy
        look.panelLines = .heavy; look.emblem = .skull; look.registration = "D-761"; look.outline = 3
        look.primaryHex = "#3366AA"; look.accentHex = "#FFCC00"; look.glowHex = "#FF00FF"; look.stripe = .double
        for render in HullRender.allCases {   // includes legacy .smooth
            for emblem in Emblem.allCases {
                look.render = render; look.emblem = emblem
                s.art = .generated(HullParams(style: .pirate, nose: 1, tail: 1, fins: 1, pods: 2, look: look))
                guard let h = HullGenerator.generate(s) else { return XCTFail("no hull \(render) \(emblem)") }
                let cv = Canvas(image: h.image)
                for r in s.rooms { for tx in r.x..<(r.x + r.w) { for ty in r.y..<(r.y + r.h) {
                    XCTAssertEqual(cv.alpha(tx * tileSize + 17 - h.x, ty * tileSize + 17 - h.y), 255, "\(render) hole at \(tx),\(ty)")
                } } }
            }
        }
    }

    func testColourOverridesChangeTheHull() {
        var s = sampleShip()
        s.art = .generated(HullParams(style: .federation))
        let a = HullGenerator.generate(s)!
        var look = HullLook(); look.primaryHex = "#204080"
        s.art = .generated(HullParams(style: .federation, look: look))
        let b = HullGenerator.generate(s)!
        XCTAssertNotEqual(PNG.encode(a.image), PNG.encode(b.image))
        XCTAssertEqual(RGB(hex: "#204080")?.hex, "#204080")
        XCTAssertNil(RGB(hex: "nope"))
    }

    func testMountLayoutsPlaceEverySlot() {
        var s = sampleShip()
        for layout in MountLayout.allCases {
            for n in 1...4 {
                s.weaponSlots = n
                s.autoPlaceMounts(layout)
                XCTAssertEqual(s.mounts.count, n, "\(layout)")
                XCTAssertEqual(Set(s.mounts.map { "\($0.x),\($0.y)" }).count, n, "\(layout) stacked mounts")
            }
        }
        s.weaponSlots = 2; s.autoPlaceMounts(.sides)
        XCTAssertEqual(s.mounts[0].side, .top); XCTAssertEqual(s.mounts[1].side, .bottom)
        // top mounts hug the hull: weapon footprint bottom sits at/above the room edge
        let fp = HullGenerator.defaultFootprint(s.mounts[0])
        XCTAssertLessThanOrEqual(fp.maxY, 0)
        XCTAssertGreaterThan(fp.maxY, -20)
    }

    func testCrewStationOrdering() {
        var s = sampleShip()   // engines, oxygen, shields, weapons, pilot (all start)
        s.crew = [CrewEntry(species: "engi", count: 1, station: .weapons),
                  CrewEntry(species: "rock", count: 1, station: .pilot),
                  CrewEntry(species: "human", count: 2)]
        let r = CrewPlacement.resolve(s)
        // pilot, engines, shields, weapons
        XCTAssertEqual(r.order, ["rock", "human", "human", "engi"])
        XCTAssertEqual(r.landsAt, [.pilot, .engines, .shields, .weapons])
        XCTAssertTrue(r.unmet.isEmpty)
        XCTAssertEqual(CrewPlacement.crewCountLines(s).map(\.amount), [1, 2, 1])

        // not enough crew to reach weapons → it slides forward and the validator says so
        s.crew = [CrewEntry(species: "engi", count: 1, station: .weapons)]
        XCTAssertEqual(CrewPlacement.resolve(s).landsAt, [.pilot])
        XCTAssertTrue(Validator.check(s).contains { $0.message.contains("start somewhere else") })
    }

    func testBlueprintUsesVanillaSystemOrderAndCrewOrder() throws {
        var s = sampleShip()
        s.crew = [CrewEntry(species: "engi", count: 1, station: .engines), CrewEntry(species: "rock", count: 1, station: .pilot)]
        let bp = ModExporter.blueprintAppend(s, assetName: "x")
        let names = try FTLXML.parse(bp).descendants(named: "systemList").first!.children!.compactMap(\.name)
        XCTAssertEqual(names.first, "pilot")
        XCTAssertEqual(names, names.sorted { SystemKind(rawValue: $0)!.vanillaOrder < SystemKind(rawValue: $1)!.vanillaOrder })
        XCTAssertLessThan(bp.range(of: "class=\"rock\"")!.lowerBound, bp.range(of: "class=\"engi\"")!.lowerBound)
    }

    func testValidatorBlocksUnpowerableAndBossWeapons() throws {
        let c = try Fixture.requireCatalog()
        var s = sampleShip()
        s.weapons = ["LASER_BURST_5"]                     // 4 power; sample Weapons is level 2
        XCTAssertTrue(Validator.check(s, catalog: c).contains { $0.severity == .error && $0.message.contains("never be powered") })
        s.weapons = ["ARTILLERY_BOSS_2"]
        XCTAssertTrue(Validator.check(s, catalog: c).contains { $0.severity == .error && $0.message.contains("enemy") })
        XCTAssertTrue(c.weapons.contains { $0.name == "ARTILLERY_BOSS_2" && $0.enemyOnly })
    }

    func testFootprintsUseRealWeaponArt() throws {
        let c = try Fixture.requireCatalog()
        var s = sampleShip()
        s.weapons = ["MISSILES_2_PLAYER", "LASER_BURST_3"].filter { c.weapon($0) != nil }
        let fps = ArtRenderer.footprints(s, catalog: c)
        XCTAssertEqual(fps.count, s.mounts.count)
        XCTAssertNotNil(HullGenerator.generate(s, footprints: fps))
    }
}
