import Foundation
import CoreGraphics

/// Close-up renders of one weapon on the hull, retracted (unpowered) or extended (powered + charged).
public enum WeaponPreview {
    /// FTL doesn't document how far a powered weapon slides; this is an eyeballed default.
    public static let defaultSlideDistance = 15

    public static func slideOffset(_ slide: MountSlide, distance: Int) -> (dx: Int, dy: Int) {
        switch slide {
        case .up: return (0, -distance)
        case .down: return (0, distance)
        case .left: return (-distance, 0)
        case .right: return (distance, 0)
        case .no: return (0, 0)
        }
    }

    /// Where the weapon is drawn for a state (grid space).
    public static func weaponRect(_ art: WeaponArt, mount: WeaponMount, extended: Bool, slideDistance: Int) -> CGRect {
        let r = art.placement(for: mount).rect
        guard extended else { return r }
        let o = slideOffset(mount.slide, distance: slideDistance)
        return r.offsetBy(dx: CGFloat(o.dx), dy: CGFloat(o.dy))
    }

    /// A framed close-up around mount `index`, scaled up `zoom`× with crisp pixels.
    /// - Parameter hull: the hull image + its top-left in grid space (pass the editor's cached preview).
    public static func render(ship: Ship, catalog: GameCatalog, index: Int, extended: Bool,
                              hull: (image: CGImage, x: Int, y: Int, floor: CGImage?, fx: Int, fy: Int),
                              slideDistance: Int = defaultSlideDistance, zoom: Int = 2) -> CGImage? {
        guard ship.mounts.indices.contains(index), index < ship.weapons.count,
              let art = catalog.weaponArt(forWeapon: ship.weapons[index]) else { return nil }
        let mount = ship.mounts[index]
        let retracted = weaponRect(art, mount: mount, extended: false, slideDistance: slideDistance)
        let out = weaponRect(art, mount: mount, extended: true, slideDistance: slideDistance)
        // frame both states so the two views line up when compared
        let frame = retracted.union(out).insetBy(dx: -28, dy: -22).integral
        let W = Int(frame.width), H = Int(frame.height)
        let cv = Canvas(w: W, h: H)
        cv.ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.08, blue: 0.12, alpha: 1))
        cv.ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        cv.ctx.interpolationQuality = .none
        let ox = Int(frame.minX), oy = Int(frame.minY)
        cv.draw(hull.image, x: hull.x - ox, y: hull.y - oy)
        if let f = hull.floor { cv.draw(f, x: hull.fx - ox, y: hull.fy - oy) }
        let r = extended ? out : retracted
        cv.draw(art.transformed(for: mount, charged: extended), x: Int(r.minX) - ox, y: Int(r.minY) - oy)
        // up-scale with nearest neighbour
        let big = Canvas(w: W * zoom, h: H * zoom)
        big.ctx.interpolationQuality = .none
        big.draw(cv.image(), x: 0, y: 0, w: W * zoom, h: H * zoom)
        return big.image()
    }
}
