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

final class WeatheringTests: XCTestCase {
    func testWeatheringIsSmoothNotSpeckled() {
        var s = sampleShip()
        var look = HullLook(); look.weathering = .heavy; look.render = .pixel
        look.roomDetail = false   // measure weathering alone (hardware has intentional 1-px rivets/grilles)
        s.art = .generated(HullParams(style: .pirate, look: look))
        let h = HullGenerator.generate(s)!
        let cv = Canvas(image: h.image)
        // speckle measure: share of interior pixels that differ a lot from both horizontal neighbours
        var spikes = 0, n = 0
        for y in stride(from: 2, to: cv.h - 2, by: 1) { for x in 2..<(cv.w - 2) where cv.alpha(x, y) == 255 && cv.alpha(x - 2, y) == 255 && cv.alpha(x + 2, y) == 255 {
            func lum(_ x: Int) -> Int { let p = (y * cv.w + x) * 4; return Int(cv.pixels[p]) + Int(cv.pixels[p + 1]) + Int(cv.pixels[p + 2]) }
            let c = lum(x), l = lum(x - 1), r = lum(x + 1)
            if abs(c - l) > 90 && abs(c - r) > 90 && (c - l) * (c - r) > 0 { spikes += 1 }
            n += 1
        } }
        XCTAssertLessThan(Double(spikes) / Double(max(1, n)), 0.01, "weathering should be gradual, not dotted")
    }

    func testWriteWeatheringPreview() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_PREVIEW_DIR"] else { throw XCTSkip("no preview dir") }
        var s = sampleShip()
        var imgs: [CGImage] = []
        for (style, amount) in [(HullStyle.pirate, Amount.heavy), (.federation, .light), (.rock, .heavy), (.engi, .none)] {
            var look = HullLook(); look.weathering = amount
            s.art = .generated(HullParams(style: style, look: look))
            imgs.append(HullGenerator.generate(s)!.image)
        }
        let w = imgs.map(\.width).max()!, h = imgs.map(\.height).reduce(0, +)
        let cv = Canvas(w: w, h: h); var y = 0
        for i in imgs { cv.draw(i, x: 0, y: y); y += i.height }
        try PNG.encode(cv.image()).write(to: URL(fileURLWithPath: dir).appendingPathComponent("weathering.png"))
    }
}

final class PixelEmblemTests: XCTestCase {
    func testFillAndPresetsAndRendering() throws {
        var e = PixelEmblem()
        e.fill(x: 0, y: 0, with: .accent)
        XCTAssertEqual(e.pixels.filter { $0 == PixelEmblem.Token.accent.rawValue }.count, 256)
        let star = HullGenerator.pixelEmblem(from: .star, style: .federation)
        XCTAssertFalse(star.isEmpty)
        XCTAssertTrue(star.pixels.contains(PixelEmblem.Token.outline.rawValue))
        // decodes old looks without the field
        let old = try JSONDecoder().decode(HullLook.self, from: Data(#"{"emblem":"star"}"#.utf8))
        XCTAssertNil(old.customEmblem)
        // renders onto the fins and changes the hull
        var s = sampleShip()
        var look = HullLook(); look.emblem = .custom
        look.customEmblem = star
        s.art = .generated(HullParams(style: .federation, look: look))
        let a = HullGenerator.generate(s)!
        look.customEmblem!.custom1 = "#00FF00"; look.customEmblem!.fill(x: 0, y: 0, with: .custom1)
        s.art = .generated(HullParams(style: .federation, look: look))
        let b = HullGenerator.generate(s)!
        XCTAssertNotEqual(PNG.encode(a.image), PNG.encode(b.image))
        XCTAssertEqual(HullGenerator.emblemColor(.custom1, emblem: look.customEmblem!, style: .federation, look: look), RGB(0, 255, 0))
    }
}
