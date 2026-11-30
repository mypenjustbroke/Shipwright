import Foundation
import CoreGraphics

/// Everything needed to draw the finished ship as the game would: hull, weapons (under the hull),
/// shield bubble, cloak, and the six wreckage pieces. Coordinates are room-grid pixels.
public struct ShipScene {
    public let art: ArtBundle
    public let weapons: [(art: WeaponArt, mount: WeaponMount)]
    public let ellipseCenter: CGPoint
    public let slideDistance: Int
    /// Fixed frame that fits the ship, extended weapons and shield bubble.
    public let frame: CGRect
    /// For animated thrust: the hull without baked plumes, plus nozzle mouths and glow colour.
    public let thrustHull: (image: CGImage, x: Int, y: Int)?
    public let nozzles: [(x: Double, y: Double, r: Double)]
    public let glow: RGB
    public let enginesPower: Int
    public let plumeLength: Double

    /// How visible the hull stays while cloaked (FTL fades it and overlays the cloak lines).
    public static let cloakedHullAlpha: CGFloat = 0.3

    public struct Thrust: Equatable {
        public var power: Int      // Engines level 1…8 (drives length + brightness)
        public var phase: Int      // animation frame
        public init(power: Int, phase: Int) { self.power = power; self.phase = phase }
    }

    public init?(ship: Ship, catalog: GameCatalog?, slideDistance: Int = WeaponPreview.defaultSlideDistance) {
        guard let art = ArtRenderer.render(ship, catalog: catalog) else { return nil }
        self.art = art
        self.slideDistance = slideDistance
        var ws: [(WeaponArt, WeaponMount)] = []
        if let catalog {
            for (i, m) in ship.mounts.enumerated() where i < ship.weapons.count {
                if let a = catalog.weaponArt(forWeapon: ship.weapons[i]) { ws.append((a, m)) }
            }
        }
        weapons = ws
        let gb = ship.gridBounds ?? (0, 0, 1, 1)
        ellipseCenter = CGPoint(x: Double(gb.minX + gb.maxX) * Double(tileSize) / 2 + Double(art.ellipse.x),
                                y: Double(gb.minY + gb.maxY) * Double(tileSize) / 2 + Double(art.ellipse.y))
        var f = CGRect(x: art.hullX, y: art.hullY, width: art.hull.width, height: art.hull.height)
        for (a, m) in ws { f = f.union(WeaponPreview.weaponRect(a, mount: m, extended: true, slideDistance: slideDistance)) }
        f = f.union(CGRect(x: ellipseCenter.x - CGFloat(art.ellipse.a), y: ellipseCenter.y - CGFloat(art.ellipse.b),
                           width: CGFloat(art.ellipse.a * 2), height: CGFloat(art.ellipse.b * 2)))
        // animated-thrust variant (generated hulls only)
        enginesPower = ship.systems.first { $0.kind == .engines }?.power ?? 2
        if case .generated(var p) = ship.art {
            plumeLength = Exhaust.baseLength(p.plume == .none ? .light : p.plume)
            var g = RGB(hex: HullGenerator.paletteHexes(p.style).glow) ?? RGB(255, 180, 90)
            if let o = RGB(hex: p.look.glowHex) { g = o }
            glow = g
            p.plume = .none
            var t = ship; t.art = .generated(p)
            if let h = HullGenerator.generate(t, footprints: ArtRenderer.footprints(t, catalog: catalog)) {
                thrustHull = (h.image, h.x, h.y); nozzles = h.nozzles
            } else { thrustHull = nil; nozzles = [] }
        } else {
            thrustHull = nil; nozzles = []; glow = RGB(255, 180, 90); plumeLength = 0
        }
        for n in nozzles {   // room for the longest plume (max power, flicker)
            let len = plumeLength * 1.45 + 6
            f = f.union(CGRect(x: n.x - len, y: n.y - n.r * 1.4, width: len, height: n.r * 2.8))
        }
        frame = f.insetBy(dx: -24, dy: -24).integral
    }

    public var canAnimateThrust: Bool { thrustHull != nil && !nozzles.isEmpty }

    // MARK: exterior

    public struct WeaponState: Equatable { public var slide: Double; public var frame: Int }

    /// The ship from outside: no rooms or floor, weapons under the hull.
    public func exterior(weapons states: [WeaponState]? = nil, shield: Bool = false, cloak: Bool = false,
                         thrust: Thrust? = nil, background: Bool = true) -> CGImage {
        let W = Int(frame.width), H = Int(frame.height)
        let cv = Canvas(w: W, h: H)
        cv.ctx.interpolationQuality = .none
        if background { paintSpace(cv) }
        let ox = Int(frame.minX), oy = Int(frame.minY)
        if cloak { cv.ctx.saveGState(); cv.ctx.setAlpha(Self.cloakedHullAlpha) }   // weapons + hull fade together
        for (i, w) in weapons.enumerated() {
            let st = states?.indices.contains(i) == true ? states![i] : WeaponState(slide: 0, frame: 0)
            let r0 = WeaponPreview.weaponRect(w.art, mount: w.mount, extended: false, slideDistance: slideDistance)
            let r1 = WeaponPreview.weaponRect(w.art, mount: w.mount, extended: true, slideDistance: slideDistance)
            let t = max(0, min(1, st.slide))
            let x = Double(r0.minX) + Double(r1.minX - r0.minX) * t, y = Double(r0.minY) + Double(r1.minY - r0.minY) * t
            cv.draw(w.art.transformed(for: w.mount, frame: st.frame), x: Int(x.rounded()) - ox, y: Int(y.rounded()) - oy)
        }
        if let thrust, let th = thrustHull {
            cv.draw(th.image, x: th.x - ox, y: th.y - oy)
            let c = cv.ctx
            c.saveGState(); c.setShouldAntialias(false)
            let k = Exhaust.intensity(enginesPower: thrust.power)
            for n in nozzles {
                Exhaust.plume(at: n.x - Double(ox) + 2, n.y - Double(oy), radius: n.r, length: plumeLength,
                              intensity: k, phase: thrust.phase, glow: glow, in: c)
            }
            c.restoreGState()
        } else {
            cv.draw(art.hull, x: art.hullX - ox, y: art.hullY - oy)
        }
        if cloak {
            cv.ctx.restoreGState()
            cv.draw(art.cloak, x: art.hullX + art.cloakX - ox, y: art.hullY + art.cloakY - oy)
        }
        if shield {
            let sx = Int(ellipseCenter.x) - art.ellipse.a - ox, sy = Int(ellipseCenter.y) - art.ellipse.b - oy
            cv.draw(art.shield, x: sx, y: sy, w: art.ellipse.a * 2, h: art.ellipse.b * 2)
        }
        return cv.image()
    }

    /// One loop of every weapon at once: rest → slide out → charge → fire → cool → slide back.
    public func weaponAnimation() -> [[WeaponState]] {
        let charge = 12, fire = 6
        var steps: [[WeaponState]] = []
        func all(_ f: (WeaponArt) -> WeaponState) { steps.append(weapons.map { f($0.art) }) }
        for _ in 0..<6 { all { _ in .init(slide: 0, frame: 0) } }
        for k in 1...6 { all { _ in .init(slide: Double(k) / 6, frame: 0) } }
        for k in 0..<charge { all { a in .init(slide: 1, frame: min(a.chargedFrame, a.chargedFrame * k / max(1, charge - 1))) } }
        for _ in 0..<6 { all { a in .init(slide: 1, frame: a.chargedFrame) } }
        for k in 0..<fire {
            all { a in
                let n = max(1, a.frames.count), c = min(a.chargedFrame, n - 1)
                let rest = max(1, n - c - 1)
                return .init(slide: 1, frame: c + 1 < n ? c + 1 + (rest - 1) * k / max(1, fire - 1) : c)
            }
        }
        for _ in 0..<4 { all { _ in .init(slide: 1, frame: 0) } }
        for k in (0..<6).reversed() { all { _ in .init(slide: Double(k) / 6, frame: 0) } }
        return steps
    }

    // MARK: destruction

    /// Seconds before the hull splits (explosions flash over the intact ship first).
    public static let breakDelay = 0.9
    public static let destructionLength = 5.0

    /// The ship at `t` seconds into its destruction.
    ///
    /// Gib motion uses the layout's explosion data: velocity (px per 1/60 s), direction (degrees,
    /// 0 = right, 90 = down) and angular (degrees per 1/60 s). FTL doesn't document these units, so
    /// this is a close approximation of the game.
    public func destruction(at t: Double, background: Bool = true) -> CGImage {
        let W = Int(frame.width), H = Int(frame.height)
        let cv = Canvas(w: W, h: H)
        let c = cv.ctx
        c.interpolationQuality = .none
        if background { paintSpace(cv) }
        let ox = Int(frame.minX), oy = Int(frame.minY)
        let after = max(0, t - Self.breakDelay)
        let fade = after > 2.5 ? max(0, 1 - (after - 2.5) / 1.5) : 1

        if after == 0 {
            for w in weapons {
                let r = WeaponPreview.weaponRect(w.art, mount: w.mount, extended: true, slideDistance: slideDistance)
                cv.draw(w.art.transformed(for: w.mount), x: Int(r.minX) - ox, y: Int(r.minY) - oy)
            }
            cv.draw(art.hull, x: art.hullX - ox, y: art.hullY - oy)
        } else {
            var rng = SeededRNG(seed: 0xF7)
            let gibs = Array(art.gibs.prefix(6))
            var motion: [(dx: Double, dy: Double, angle: Double, cx: Double, cy: Double)] = []
            for g in gibs {
                let v = Double.random(in: g.velocity.min...max(g.velocity.min, g.velocity.max), using: &rng)
                let dir = Double.random(in: g.direction.min...max(g.direction.min, g.direction.max), using: &rng) * .pi / 180
                let ang = Double.random(in: g.angular.min...max(g.angular.min, g.angular.max), using: &rng)
                let ticks = after * 60
                let size = PNG.size(g.png) ?? (0, 0)
                motion.append((cos(dir) * v * ticks, sin(dir) * v * ticks, ang * ticks * .pi / 180,
                               Double(art.hullX + g.x) + Double(size.w) / 2, Double(art.hullY + g.y) + Double(size.h) / 2))
            }
            // weapons ride along with the gib they're mounted on
            for w in weapons {
                let gi = max(0, min(gibs.count - 1, (w.mount.gib ?? 1) - 1))
                guard gibs.indices.contains(gi) else { continue }
                let mo = motion[gi]
                let r = WeaponPreview.weaponRect(w.art, mount: w.mount, extended: true, slideDistance: slideDistance)
                c.saveGState()
                c.setAlpha(fade)
                c.translateBy(x: mo.cx + mo.dx - Double(ox), y: mo.cy + mo.dy - Double(oy))
                c.rotate(by: mo.angle)
                c.translateBy(x: -mo.cx, y: -mo.cy)
                cv.draw(w.art.transformed(for: w.mount), x: Int(r.minX), y: Int(r.minY))
                c.restoreGState()
            }
            for (i, g) in gibs.enumerated() {
                guard let img = PNG.image(g.png) else { continue }
                let mo = motion[i]
                c.saveGState()
                c.setAlpha(fade)
                c.translateBy(x: mo.cx + mo.dx - Double(ox), y: mo.cy + mo.dy - Double(oy))
                c.rotate(by: mo.angle)
                cv.draw(img, x: -img.width / 2, y: -img.height / 2)
                c.restoreGState()
            }
        }
        // explosions: chunky pixel bursts over the hull, densest just before the break
        var rng = SeededRNG(seed: 0xB00)
        let hullRect = CGRect(x: art.hullX, y: art.hullY, width: art.hull.width, height: art.hull.height)
        for k in 0..<18 {
            let start = Double(k) * 0.08
            let life = 0.45
            let p = (t - start) / life
            let x = Double.random(in: Double(hullRect.minX)...Double(hullRect.maxX), using: &rng)
            let y = Double.random(in: Double(hullRect.minY)...Double(hullRect.maxY), using: &rng)
            let size = Double.random(in: 14...34, using: &rng)
            guard p > 0, p < 1 else { continue }
            let r = size * (0.4 + 0.6 * p)
            let a = 1 - p
            let cx = x - Double(ox), cy = y - Double(oy)
            c.setFillColor(CGColor(srgbRed: 1, green: 0.55, blue: 0.15, alpha: a))
            c.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
            c.setFillColor(CGColor(srgbRed: 1, green: 0.9, blue: 0.5, alpha: a))
            c.fillEllipse(in: CGRect(x: cx - r * 0.55, y: cy - r * 0.55, width: r * 1.1, height: r * 1.1))
        }
        return cv.image()
    }

    public func destructionFrames(fps: Double = 20) -> [CGImage] {
        stride(from: 0.0, to: Self.destructionLength, by: 1 / fps).map { destruction(at: $0) }
    }

    // MARK: helpers

    private func paintSpace(_ cv: Canvas) {
        cv.ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.06, blue: 0.1, alpha: 1))
        cv.ctx.fill(CGRect(x: 0, y: 0, width: cv.w, height: cv.h))
        var rng = SeededRNG(seed: 0x5747)
        for _ in 0..<(cv.w * cv.h / 900) {
            let x = Int.random(in: 0..<cv.w, using: &rng), y = Int.random(in: 0..<cv.h, using: &rng)
            let b = UInt8.random(in: 90...230, using: &rng)
            cv.set(x, y, RGB(b, b, min(255, b + 20)))
        }
    }
}
