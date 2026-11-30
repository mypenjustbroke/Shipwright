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
