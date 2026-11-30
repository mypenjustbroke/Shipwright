import XCTest
import CoreGraphics
@testable import ShipwrightCore

final class EngineTests: XCTestCase {
    /// Y-wing-ish: two long nacelle prongs top and bottom, short central body.
    func yWing() -> Ship {
        var s = Ship()
        for (x, y, w, h) in [(0, 0, 6, 1), (0, 4, 6, 1), (4, 1, 3, 3), (7, 2, 1, 1)] { s.rooms.append(Room(x: x, y: y, w: w, h: h)) }
        s.doors = [Door(x: 4, y: 1, vertical: false), Door(x: 4, y: 4, vertical: false), Door(x: 7, y: 2, vertical: true)]
        return s
    }

    func testPerProngFindsBothNacelles() {
        var s = yWing()
        s.art = .generated(HullParams())
        let p = HullParams()
        XCTAssertEqual(p.engineLayout, .perProng)
        // detect prongs on the body mask the generator builds
        var raw = Mask(w: 600, h: 400)
        for r in s.rooms { raw.fillRect(100 + r.x * 35 - 14, 100 + r.y * 35 - 14, 100 + (r.x + r.w) * 35 + 14, 100 + (r.y + r.h) * 35 + 14) }
        let prongs = HullGenerator.rearProngs(raw, W: 600, H: 400)
        XCTAssertEqual(prongs.count, 2)
        XCTAssertLessThan(prongs[0].cy, prongs[1].cy)
        XCTAssertNotNil(HullGenerator.generate(s))
    }

    func testPlainShipStillGetsOneEngine() {
        var raw = Mask(w: 500, h: 300)
        raw.fillRect(100, 100, 380, 170)
        XCTAssertEqual(HullGenerator.rearProngs(raw, W: 500, H: 300).count, 1)
    }

    func testOldFilesKeepSingleEngine() throws {
        let p = try JSONDecoder().decode(HullParams.self, from: Data(#"{"style":"engi","nose":0,"tail":1,"fins":0,"pods":0}"#.utf8))
        XCTAssertEqual(p.engineLayout, .single)
        XCTAssertEqual(p.engineScale, 1.0)
    }

    func testCustomSymmetricEnginesAndEveryStyleRender() {
        var s = yWing()
        for style in 0..<HullParams.tailCount {
            for plume in Amount.allCases {
                var p = HullParams(style: .rebel, tail: style)
                p.engineLayout = .custom
                p.customEngines = [EnginePlacement(x: -14, y: 17, size: 20)]
                p.plume = plume
                s.art = .generated(p)
                guard let h = HullGenerator.generate(s) else { return XCTFail("style \(style)") }
                // mirrored engine exists: something is drawn behind the bottom nacelle too
                let cv = Canvas(image: h.image)
                let midY = (0 + 5) * tileSize / 2
                let mirroredY = 2 * midY - 17
                var found = false
                for dy in -26...26 { for dx in -60...0 where cv.alpha(dx - h.x, mirroredY + dy - h.y) > 0 { found = true } }
                XCTAssertTrue(found, "style \(style) mirror")
            }
        }
    }
}
