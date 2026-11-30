import XCTest
@testable import ShipwrightCore

final class WingFitTests: XCTestCase {
    /// The user's Asym layout: short top prong, long bottom hull.
    func asym() -> Ship {
        var s = Ship()
        for (x, y, w, h) in [(0, 0, 4, 2), (4, 0, 1, 6), (0, 4, 4, 2), (5, 4, 6, 2), (11, 4, 1, 2)] { s.rooms.append(Room(x: x, y: y, w: w, h: h)) }
        return s
    }

    /// No wing pixel may sit over open space beside the hull's notch: above the top prong's end
    /// there must be nothing beyond the prong's length.
    func testWingsNeverOverhangTheirHullEdge() {
        var s = asym()
        for fins in 0..<HullParams.finCount {
            for length in [1.0, 2.0] {
                var p = HullParams(style: .federation, fins: fins); p.finLength = length
                s.art = .generated(p)
                guard let h = HullGenerator.generate(s) else { return XCTFail() }
                let cv = Canvas(image: h.image)
                // region above the top prong but past its end (x beyond 5 tiles), above the room grid
                let x0 = 5 * tileSize + 20 - h.x, x1 = 7 * tileSize - h.x
                var hit = 0
                for y in 0..<max(0, -20 - h.y) { for x in x0..<x1 where cv.alpha(x, y) > 0 { hit += 1 } }
                XCTAssertEqual(hit, 0, "fins \(fins) length \(length) overhang")
            }
        }
    }

    func testSpanAndPositionChangeTheWings() {
        var s = sampleShip()
        var p = HullParams(style: .federation, fins: 0)
        s.art = .generated(p); let a = HullGenerator.generate(s)!
        p.finSpan = 1.8; s.art = .generated(p); let b = HullGenerator.generate(s)!
        XCTAssertGreaterThan(b.image.height, a.image.height)
        p.finSpan = 1; p.finPosition = 0.5; s.art = .generated(p); let c = HullGenerator.generate(s)!
        XCTAssertNotEqual(PNG.encode(a.image), PNG.encode(c.image))
        // old files keep the original wing geometry
        let old = try! JSONDecoder().decode(HullParams.self, from: Data(#"{"style":"engi"}"#.utf8))
        XCTAssertEqual(old.finLength, 1); XCTAssertEqual(old.finSpan, 1); XCTAssertEqual(old.finPosition, 0.12)
    }
}
