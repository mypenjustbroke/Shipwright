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

final class WeaponPreviewTests: XCTestCase {
    func testSlideOffsetsAndExtendedRect() throws {
        let c = try Fixture.requireCatalog()
        let art = try XCTUnwrap(c.weaponArt(forWeapon: "LASER_BURST_3"))
        XCTAssertNotNil(art.chargedImage)
        let top = WeaponMount(x: 100, y: -12, rotate: true, mirror: true, slide: .up)
        let a = WeaponPreview.weaponRect(art, mount: top, extended: false, slideDistance: 15)
        let b = WeaponPreview.weaponRect(art, mount: top, extended: true, slideDistance: 15)
        XCTAssertEqual(b.minY, a.minY - 15); XCTAssertEqual(b.minX, a.minX)
        var none = top; none.slide = .no
        XCTAssertEqual(WeaponPreview.weaponRect(art, mount: none, extended: true, slideDistance: 15), a)
    }

    func testRendersBothStates() throws {
        let c = try Fixture.requireCatalog()
        var s = sampleShip()
        s.weapons = ["LASER_BURST_3", "BOMB_BREACH_1"]
        let h = try XCTUnwrap(ArtRenderer.preview(s, catalog: c))
        let hull = (image: h.hull, x: h.x, y: h.y, floor: h.floor, fx: h.fx, fy: h.fy)
        let r = try XCTUnwrap(WeaponPreview.render(ship: s, catalog: c, index: 0, extended: false, hull: hull))
        let e = try XCTUnwrap(WeaponPreview.render(ship: s, catalog: c, index: 0, extended: true, hull: hull))
        XCTAssertEqual(r.width, e.width); XCTAssertEqual(r.height, e.height)     // same frame → comparable
        XCTAssertNotEqual(PNG.encode(r), PNG.encode(e))
        XCTAssertNil(WeaponPreview.render(ship: s, catalog: c, index: 2, extended: true, hull: hull)) // no weapon
    }
}

final class WeaponAnimationTests: XCTestCase {
    func testAnimationLoopCoversSlideChargeAndFire() throws {
        let c = try Fixture.requireCatalog()
        let art = try XCTUnwrap(c.weaponArt(forWeapon: "BOMB_BREACH_1"))
        XCTAssertGreaterThan(art.frames.count, 5)
        XCTAssertGreaterThan(art.chargedFrame, 0)
        var s = sampleShip(); s.weapons = ["BOMB_BREACH_1"]
        let h = try XCTUnwrap(ArtRenderer.preview(s, catalog: c))
        let frames = WeaponPreview.animationFrames(ship: s, catalog: c, index: 0,
                                                   hull: (h.hull, h.x, h.y, h.floor, h.fx, h.fy))
        // rest 6 + out 6 + charge (charged+1) + hold 6 + fire (rest of strip) + cool 4 + back 6
        XCTAssertEqual(frames.count, 6 + 6 + (art.chargedFrame + 1) + 6 + (art.frames.count - art.chargedFrame - 1) + 4 + 6)
        XCTAssertEqual(Set(frames.map { $0.width }).count, 1)   // all the same size
        XCTAssertNotEqual(PNG.encode(frames.first!), PNG.encode(frames[11]))   // slid out
    }
}

final class WeaponAnimationStripTests: XCTestCase {
    func testWriteAnimationStrip() throws {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_PREVIEW_DIR"] else { throw XCTSkip("no preview dir") }
        let c = try Fixture.requireCatalog()
        var s = sampleShip(); s.weapons = ["LASER_BURST_3"]
        let h = try XCTUnwrap(ArtRenderer.preview(s, catalog: c))
        let frames = WeaponPreview.animationFrames(ship: s, catalog: c, index: 0, hull: (h.hull, h.x, h.y, h.floor, h.fx, h.fy), zoom: 1)
        let fw = frames[0].width, fh = frames[0].height, cols = 8
        let cv = Canvas(w: fw * cols, h: fh * ((frames.count + cols - 1) / cols))
        for (i, f) in frames.enumerated() { cv.draw(f, x: (i % cols) * fw, y: (i / cols) * fh) }
        try PNG.encode(cv.image()).write(to: URL(fileURLWithPath: dir).appendingPathComponent("anim_strip.png"))
    }
}

final class HiddenWeaponTests: XCTestCase {
    func testDetectsAWeaponBuriedUnderTheHull() throws {
        let c = try Fixture.requireCatalog()
        var s = sampleShip(); s.weapons = ["MISSILES_2_PLAYER"]
        s.mounts = [WeaponMount(x: 120, y: 35, rotate: true, mirror: true, slide: .up)]   // middle of the hull
        let art = try XCTUnwrap(c.weaponArt(forWeapon: "MISSILES_2_PLAYER"))
        let h = try XCTUnwrap(ArtRenderer.preview(s, catalog: c))
        XCTAssertGreaterThan(WeaponPreview.hiddenFraction(art, mount: s.mounts[0], hull: h.hull, hullX: h.x, hullY: h.y), 0.8)
        s.autoPlaceMounts(.sides)
        let h2 = try XCTUnwrap(ArtRenderer.preview(s, catalog: c))
        XCTAssertLessThan(WeaponPreview.hiddenFraction(art, mount: s.mounts[0], hull: h2.hull, hullX: h2.x, hullY: h2.y), 0.5)
    }
}
