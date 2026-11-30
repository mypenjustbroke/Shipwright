import XCTest
import CoreGraphics
@testable import ShipwrightCore

final class SceneTests: XCTestCase {
    func scene() throws -> ShipScene {
        let c = try Fixture.requireCatalog()
        var s = sampleShip(); s.weapons = ["LASER_BURST_3", "BOMB_BREACH_1"]
        return try XCTUnwrap(ShipScene(ship: s, catalog: c))
    }

    func testExteriorAndAnimationFrames() throws {
        let sc = try scene()
        XCTAssertEqual(sc.weapons.count, 2)
        let still = sc.exterior()
        XCTAssertEqual(still.width, Int(sc.frame.width))
        let steps = sc.weaponAnimation()
        XCTAssertGreaterThan(steps.count, 30)
        XCTAssertTrue(steps.allSatisfy { $0.count == 2 })
        XCTAssertEqual(steps.first!.map(\.slide), [0, 0]); XCTAssertEqual(steps.last!.map(\.slide), [0, 0])
        XCTAssertTrue(steps.contains { $0.allSatisfy { $0.slide == 1 } })
        XCTAssertNotEqual(PNG.encode(sc.exterior(weapons: steps[0])), PNG.encode(sc.exterior(weapons: steps[14])))
        XCTAssertNotEqual(PNG.encode(sc.exterior(shield: true)), PNG.encode(still))
    }

    func testDestructionSplitsTheHullOverTime() throws {
        let sc = try scene()
        let a = sc.destruction(at: 0), b = sc.destruction(at: ShipScene.breakDelay + 1.5)
        XCTAssertEqual(a.width, b.width)
        XCTAssertNotEqual(PNG.encode(a), PNG.encode(b))
        XCTAssertEqual(sc.destructionFrames(fps: 10).count, 50)
    }

    func testWriteScenePreviews() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_PREVIEW_DIR"] else { throw XCTSkip("no preview dir") }
        let sc = try scene()
        let shots = [sc.exterior(), sc.exterior(weapons: sc.weaponAnimation()[22], shield: true),
                     sc.destruction(at: 0.5), sc.destruction(at: 1.6), sc.destruction(at: 3.0)]
        let w = shots[0].width, h = shots[0].height
        let cv = Canvas(w: w, h: h * shots.count)
        for (i, s) in shots.enumerated() { cv.draw(s, x: 0, y: i * h) }
        try PNG.encode(cv.image()).write(to: URL(fileURLWithPath: dir).appendingPathComponent("scene.png"))
    }
}

final class ThrustTests: XCTestCase {
    func testThrustAnimatesAndScalesWithPower() throws {
        var s = sampleShip()
        var p = HullParams(style: .federation, tail: 4); p.plume = .light
        s.art = .generated(p)
        let sc = try XCTUnwrap(ShipScene(ship: s, catalog: Fixture.catalog))
        XCTAssertTrue(sc.canAnimateThrust)
        XCTAssertFalse(sc.nozzles.isEmpty)
        let f0 = sc.exterior(thrust: .init(power: 3, phase: 0)), f1 = sc.exterior(thrust: .init(power: 3, phase: 5))
        XCTAssertNotEqual(PNG.encode(f0), PNG.encode(f1))                      // flickers
        func plumePixels(_ img: CGImage) -> Int {
            let cv = Canvas(image: img); var n = 0
            let glow = sc.glow
            for i in 0..<(cv.w * cv.h) {
                let r = Int(cv.pixels[i * 4]), g = Int(cv.pixels[i * 4 + 1]), b = Int(cv.pixels[i * 4 + 2])
                if abs(r - Int(glow.r)) + abs(g - Int(glow.g)) + abs(b - Int(glow.b)) < 120 && r + g + b > 300 { n += 1 }
            }
            return n
        }
        XCTAssertGreaterThan(plumePixels(sc.exterior(thrust: .init(power: 8, phase: 0))),
                             plumePixels(sc.exterior(thrust: .init(power: 1, phase: 0))))   // more power → bigger plume
    }

    func testWriteThrustPreview() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_PREVIEW_DIR"] else { throw XCTSkip("no preview dir") }
        var s = sampleShip()
        var imgs: [CGImage] = []
        for (tail, plume) in [(0, Amount.light), (4, .heavy), (3, .light), (5, .heavy)] {
            var p = HullParams(style: .rock, tail: tail); p.plume = plume; s.art = .generated(p)
            let sc = ShipScene(ship: s, catalog: Fixture.catalog)!
            for power in [1, 4, 8] { imgs.append(sc.exterior(thrust: .init(power: power, phase: 2), background: true)) }
        }
        let w = imgs.map(\.width).max()!, h = imgs.map(\.height).max()!
        let cv = Canvas(w: w * 3, h: h * 4)
        for (i, im) in imgs.enumerated() { cv.draw(im, x: (i % 3) * w, y: (i / 3) * h) }
        try PNG.encode(cv.image()).write(to: URL(fileURLWithPath: dir).appendingPathComponent("thrust.png"))
    }
}

final class WreckageTests: XCTestCase {
    func testEveryBreakStyleMakesSixPieces() throws {
        var s = sampleShip()
        var last: [Data] = []
        for style in BreakStyle.allCases {
            var w = WreckSettings(); w.style = style
            s.wreck = w
            let b = try XCTUnwrap(ArtRenderer.render(s))
            XCTAssertEqual(b.gibs.count, 6, "\(style)")
            XCTAssertTrue(b.gibs.allSatisfy { PNG.image($0.png) != nil })
            let sig = b.gibs.map(\.png)
            XCTAssertNotEqual(sig, last, "\(style) should differ from the previous style")
            last = sig
        }
        // reshuffle changes the break
        var w = WreckSettings(); w.seed = 1; s.wreck = w
        let a = ArtRenderer.render(s)!.gibs.map(\.png)
        w.seed = 2; s.wreck = w
        XCTAssertNotEqual(a, ArtRenderer.render(s)!.gibs.map(\.png))
        // older files decode without the field
        XCTAssertNil(try JSONDecoder().decode(Ship.self, from: JSONEncoder().encode(sampleShip())).wreck)
    }

    func testWriteWreckPreview() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_PREVIEW_DIR"] else { throw XCTSkip("no preview dir") }
        var s = sampleShip()
        s.weapons = ["LASER_BURST_3"]
        var frames: [CGImage] = []
        for style in BreakStyle.allCases {
            var w = WreckSettings(); w.style = style; s.wreck = w
            let sc = ShipScene(ship: s, catalog: Fixture.catalog)!
            frames.append(sc.destruction(at: ShipScene.breakDelay + 0.7))
        }
        let w = frames.map(\.width).max()!, h = frames.map(\.height).max()!
        let cv = Canvas(w: w, h: h * frames.count)
        for (i, f) in frames.enumerated() { cv.draw(f, x: 0, y: i * h) }
        try PNG.encode(cv.image()).write(to: URL(fileURLWithPath: dir).appendingPathComponent("wreck.png"))
    }
}
