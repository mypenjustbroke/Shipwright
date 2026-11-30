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

    /// Share (0…1) of the weapon's visible pixels covered by the hull when fully extended.
    /// FTL draws weapons under the hull, so a high value means the gun is effectively invisible.
    public static func hiddenFraction(_ art: WeaponArt, mount: WeaponMount, hull: CGImage, hullX: Int, hullY: Int,
                                      slideDistance: Int = defaultSlideDistance) -> Double {
        let r = weaponRect(art, mount: mount, extended: true, slideDistance: slideDistance)
        let w = Canvas(image: art.transformed(for: mount, charged: true))
        let h = Canvas(image: hull)
        var shown = 0, covered = 0
        for y in 0..<w.h { for x in 0..<w.w where w.alpha(x, y) > 40 {
            shown += 1
            let hx = Int(r.minX) + x - hullX, hy = Int(r.minY) + y - hullY
            if h.alpha(hx, hy) > 200 { covered += 1 }
        } }
        return shown == 0 ? 0 : Double(covered) / Double(shown)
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
        render(ship: ship, catalog: catalog, index: index, slide: extended ? 1 : 0, frame: nil, charged: extended,
               hull: hull, slideDistance: slideDistance, zoom: zoom)
    }

    /// General form: `slide` 0 = retracted … 1 = fully out; `frame` picks an animation frame.
    public static func render(ship: Ship, catalog: GameCatalog, index: Int, slide: Double, frame: Int?, charged: Bool,
                              hull: (image: CGImage, x: Int, y: Int, floor: CGImage?, fx: Int, fy: Int),
                              slideDistance: Int = defaultSlideDistance, zoom: Int = 2) -> CGImage? {
        guard ship.mounts.indices.contains(index), index < ship.weapons.count,
              let art = catalog.weaponArt(forWeapon: ship.weapons[index]) else { return nil }
        let mount = ship.mounts[index]
        let retracted = weaponRect(art, mount: mount, extended: false, slideDistance: slideDistance)
        let out = weaponRect(art, mount: mount, extended: true, slideDistance: slideDistance)
        // frame both states so every image lines up
        let box = retracted.union(out).insetBy(dx: -28, dy: -22).integral
        let W = Int(box.width), H = Int(box.height)
        let cv = Canvas(w: W, h: H)
        cv.ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.08, blue: 0.12, alpha: 1))
        cv.ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        cv.ctx.interpolationQuality = .none
        let ox = Int(box.minX), oy = Int(box.minY)
        // FTL draws weapons UNDER the hull: retracted guns tuck beneath it and slide out when powered.
        let t = max(0, min(1, slide))
        let x = Double(retracted.minX) + (Double(out.minX) - Double(retracted.minX)) * t
        let y = Double(retracted.minY) + (Double(out.minY) - Double(retracted.minY)) * t
        cv.draw(art.transformed(for: mount, charged: charged, frame: frame), x: Int(x.rounded()) - ox, y: Int(y.rounded()) - oy)
        cv.draw(hull.image, x: hull.x - ox, y: hull.y - oy)
        if let f = hull.floor { cv.draw(f, x: hull.fx - ox, y: hull.fy - oy) }
        let big = Canvas(w: W * zoom, h: H * zoom)
        big.ctx.interpolationQuality = .none
        big.draw(cv.image(), x: 0, y: 0, w: W * zoom, h: H * zoom)
        return big.image()
    }

    /// One loop at ~12 fps: rest → slide out → charge up → fire → slide back.
    public static func animationFrames(ship: Ship, catalog: GameCatalog, index: Int,
                                       hull: (image: CGImage, x: Int, y: Int, floor: CGImage?, fx: Int, fy: Int),
                                       slideDistance: Int = defaultSlideDistance, zoom: Int = 2) -> [CGImage] {
        guard index < ship.weapons.count, let art = catalog.weaponArt(forWeapon: ship.weapons[index]) else { return [] }
        let n = max(1, art.frames.count)
        let charged = min(max(0, art.chargedFrame), n - 1)
        var steps: [(slide: Double, frame: Int)] = []
        steps += Array(repeating: (0, 0), count: 6)                                  // resting, unpowered
        steps += (1...6).map { (Double($0) / 6, 0) }                                 // powering up: slide out
        steps += (0...charged).map { (1, $0) }                                       // charging
        steps += Array(repeating: (1, charged), count: 6)                            // charged, ready
        if charged + 1 < n { steps += ((charged + 1)..<n).map { (1, $0) } }          // firing
        steps += Array(repeating: (1, 0), count: 4)                                  // cooling down
        steps += (0..<6).reversed().map { (Double($0) / 6, 0) }                      // depowered: slide back
        return steps.compactMap {
            render(ship: ship, catalog: catalog, index: index, slide: $0.slide, frame: $0.frame, charged: false,
                   hull: hull, slideDistance: slideDistance, zoom: zoom)
        }
    }
}
