import XCTest
import CoreGraphics
@testable import ShipwrightCore

final class WeaponArtTests: XCTestCase {
    func testPlacementMath() {
        // 16x60 sprite pointing up, anchor (2,44): rotated it is 60x16
        let m = WeaponMount(x: 100, y: 50, rotate: true, mirror: false, slide: .down)
        let p = WeaponPlacement(mount: m, frameW: 16, frameH: 60, anchorX: 2, anchorY: 44)
        XCTAssertEqual(p.w, 60); XCTAssertEqual(p.h, 16)
        XCTAssertEqual(p.x, 100 - 15); XCTAssertEqual(p.y, 50 - 2)     // hangs below the mount
        var mm = m; mm.mirror = true
        let q = WeaponPlacement(mount: mm, frameW: 16, frameH: 60, anchorX: 2, anchorY: 44)
        XCTAssertEqual(q.y, 50 - 13)                                     // sits above the mount
    }

    func testLoadsWeaponArt() throws {
        let c = try Fixture.requireCatalog()
        let a = try XCTUnwrap(c.weaponArt(forWeapon: "LASER_BURST_3"))
        XCTAssertGreaterThan(a.image.height, a.image.width)              // native art points up
        XCTAssertNotNil(c.weaponArt(forWeapon: "BOMB_BREACH_1"))
    }

    /// Renders game ships with their real weapons for eyeballing placement.
    func testWriteWeaponPreviews() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_PREVIEW_DIR"] else { throw XCTSkip("no preview dir") }
        let c = try Fixture.requireCatalog()
        for slot in ["PLAYER_SHIP_HARD", "PLAYER_SHIP_CIRCLE", "PLAYER_SHIP_FED", "PLAYER_SHIP_MANTIS"] {
            let s = try ShipImporter.importShip(slot, from: c)
            guard case .imported(let a) = s.art, let hull = PNG.image(a.base) else { continue }
            let cv = Canvas(w: hull.width + 200, h: hull.height + 200)
            cv.ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.15, alpha: 1)); cv.ctx.fill(CGRect(x: 0, y: 0, width: cv.w, height: cv.h))
            cv.draw(hull, x: 100, y: 100)
            for (i, m) in s.mounts.enumerated() where i < s.weapons.count {
                guard let art = c.weaponArt(forWeapon: s.weapons[i]) else { continue }
                let p = art.placement(for: m)
                cv.draw(art.transformed(for: m), x: p.x - a.x + 100, y: p.y - a.y + 100)
                cv.set(m.x - a.x + 100, m.y - a.y + 100, RGB(255, 0, 255))
            }
            try PNG.encode(cv.image()).write(to: URL(fileURLWithPath: dir).appendingPathComponent("weapons_\(slot).png"))
        }
    }
}
