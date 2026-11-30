import Foundation
import CoreGraphics

/// Art derived from a hull image + the room layout; works for generated or imported hulls.
public enum DerivedArt {
    /// Dark floor plate under the rooms. Returns image + its top-left in grid pixel space.
    public static func floor(_ ship: Ship) -> (CGImage, Int, Int)? {
        guard let gb = ship.gridBounds else { return nil }
        let T = tileSize, m = 7, pad = 12
        let ox = gb.minX * T - m - pad, oy = gb.minY * T - m - pad
        let W = (gb.maxX - gb.minX) * T + 2 * (m + pad), H = (gb.maxY - gb.minY) * T + 2 * (m + pad)
        var raw = Mask(w: W, h: H)
        for r in ship.rooms {
            raw.fillRect(r.x * T - m - ox, r.y * T - m - oy, (r.x + r.w) * T + m - ox, (r.y + r.h) * T + m - oy)
        }
        let field = raw.blurred(3)
        let inner = field.thresholded(128), outer = field.thresholded(60)
        let cv = Canvas(w: W, h: H)
        for y in 0..<H { for x in 0..<W {
            if inner.on(x, y) { cv.set(x, y, RGB(92, 97, 107)) } else if outer.on(x, y) { cv.set(x, y, RGB(20, 22, 26)) }
        } }
        guard let bb = outer.bbox else { return nil }
        let img = cv.cropped(bb.minX, bb.minY, bb.maxX - bb.minX + 1, bb.maxY - bb.minY + 1)
        return (img, ox + bb.minX, oy + bb.minY)
    }

    /// FTL-style cloak image: clean 1-px cyan lines tracing the hull's outline and its main structural
    /// edges, with a soft glow — like the stock `*_cloak.png` files. Grime, weathering and fine texture
    /// are ignored (edges are found on a smoothed copy and thinned to single pixels).
    public static func cloak(_ hull: CGImage) -> CGImage {
        let src = Canvas(image: hull)
        let W = src.w, H = src.h
        let p = src.pixels
        // smoothed luminance (3×3 box) so texture/weathering doesn't register as structure
        var lum = [Double](repeating: 0, count: W * H)
        for y in 0..<H { for x in 0..<W {
            var s = 0.0, n = 0.0
            for dy in -1...1 { for dx in -1...1 {
                let xx = x + dx, yy = y + dy
                guard xx >= 0, yy >= 0, xx < W, yy < H, src.alpha(xx, yy) > 40 else { continue }
                let i = (yy * W + xx) * 4
                s += Double(p[i]) * 0.3 + Double(p[i + 1]) * 0.59 + Double(p[i + 2]) * 0.11; n += 1
            } }
            lum[y * W + x] = n > 0 ? s / n : 0
        } }
        func L(_ x: Int, _ y: Int) -> Double { (x < 0 || y < 0 || x >= W || y >= H) ? 0 : lum[y * W + x] }
        var line = Mask(w: W, h: H)
        for y in 1..<(H - 1) { for x in 1..<(W - 1) {
            let solid = src.alpha(x, y) > 40
            guard solid else { continue }
            // silhouette
            if src.alpha(x - 1, y) <= 40 || src.alpha(x + 1, y) <= 40 || src.alpha(x, y - 1) <= 40 || src.alpha(x, y + 1) <= 40 {
                line.px[y * W + x] = 255; continue
            }
            // strong structural edges, thinned along the gradient direction
            let gx = L(x + 1, y) - L(x - 1, y), gy = L(x, y + 1) - L(x, y - 1)
            let g = abs(gx) + abs(gy)
            guard g > 70 else { continue }
            let horizontalEdge = abs(gy) > abs(gx)
            let n1 = horizontalEdge ? abs(L(x, y + 2) - L(x, y)) + abs(L(x + 1, y + 1) - L(x - 1, y + 1)) : abs(L(x + 2, y) - L(x, y)) + abs(L(x + 1, y + 1) - L(x + 1, y - 1))
            let n0 = horizontalEdge ? abs(L(x, y) - L(x, y - 2)) + abs(L(x + 1, y - 1) - L(x - 1, y - 1)) : abs(L(x, y) - L(x - 2, y)) + abs(L(x - 1, y + 1) - L(x - 1, y - 1))
            if g >= n0 && g >= n1 { line.px[y * W + x] = 255 }
        } }
        let glow = line.blurred(2)
        let out = Canvas(w: W, h: H)
        let core = RGB(190, 245, 255), rim = RGB(90, 200, 255)
        for i in 0..<(W * H) {
            if line.px[i] > 0 { out.set(i % W, i / W, core, 255) }
            else if glow.px[i] > 4 { out.set(i % W, i / W, rim, UInt8(min(170, Int(glow.px[i]) * 3))) }
        }
        return out.image()
    }

    /// Hexagonal shield bubble, 2a × 2b.
    public static func shield(a: Int, b: Int) -> CGImage {
        let W = max(2, 2 * a), H = max(2, 2 * b)
        let cv = Canvas(w: W, h: H)
        for y in 0..<H { for x in 0..<W {
            let r = hypot(Double(x - a) / Double(a), Double(y - b) / Double(b))
            if r <= 1 { cv.set(x, y, RGB(60, 150, 210), UInt8(25 + 150 * pow(r, 4))) }
        } }
        let c = cv.ctx
        c.saveGState()
        c.addEllipse(in: CGRect(x: 0, y: 0, width: W, height: H)); c.clip()
        let R = 11.0, dx = R * 1.5, dy = R * 3.0.squareRoot()
        var col = 0
        var x = 0.0
        while x < Double(W) + R {
            var y = col % 2 == 1 ? dy / 2 : 0
            while y < Double(H) + R {
                let pts = (0...6).map { k -> CGPoint in
                    let t = Double(k) * .pi / 3
                    return CGPoint(x: x + R * cos(t), y: y + R * sin(t))
                }
                c.strokeLine(pts, CGColor(srgbRed: 0.55, green: 0.82, blue: 1, alpha: 0.24), width: 1)
                y += dy
            }
            x += dx; col += 1
        }
        c.restoreGState()
        return cv.image()
    }

    /// Slice the hull into 6 jagged vertical chunks.
    public static func gibs(_ hull: CGImage) -> [GibPiece] {
        let W = hull.width, H = hull.height
        let cuts = (0...6).map { $0 * W / 6 }
        let dirs: [(Double, Double)] = [(150, 210), (100, 260), (80, 280), (260, 280), (280, 340), (340, 380)]
        var out: [GibPiece] = []
        for i in 0..<6 {
            let cv = Canvas(w: W, h: H)
            let c = cv.ctx
            func edge(_ x: Int, _ flip: Int) -> [CGPoint] {
                stride(from: 0, through: H, by: 15).enumerated().map { k, y in
                    let off = (x > 0 && x < W) ? ((k + i + flip) % 2 == 0 ? 6 : -6) : 0
                    return CGPoint(x: x + off, y: y)
                }
            }
            let shape = edge(cuts[i], 0) + edge(cuts[i + 1], 1).reversed()
            c.saveGState()
            c.beginPath(); c.addLines(between: shape); c.closePath(); c.clip()
            cv.draw(hull, x: 0, y: 0)
            c.restoreGState()
            guard let bb = cv.alphaMask().thresholded(1).bbox else { continue }
            let img = cv.cropped(bb.minX, bb.minY, bb.maxX - bb.minX + 1, bb.maxY - bb.minY + 1)
            let (dmin, dmax) = dirs[i]
            out.append(GibPiece(png: PNG.encode(img), x: bb.minX, y: bb.minY, velocity: Range2(0.2, 0.6),
                                direction: Range2(dmin, dmax), angular: Range2(-0.4, 0.4)))
        }
        return out
    }

    /// Hangar list thumbnail (191 × 121).
    public static func miniship(_ hull: CGImage) -> CGImage {
        let cv = Canvas(w: 191, h: 121)
        let s = min(183.0 / Double(hull.width), 113.0 / Double(hull.height), 1)
        let w = Int(Double(hull.width) * s), h = Int(Double(hull.height) * s)
        cv.draw(hull, x: (191 - w) / 2, y: (121 - h) / 2, w: w, h: h)
        return cv.image()
    }

    /// Shield ellipse that encloses the hull; offset is relative to the room-grid centre.
    public static func autoEllipse(hullX: Int, hullY: Int, hullW: Int, hullH: Int, ship: Ship) -> ShieldEllipse {
        let gb = ship.gridBounds ?? (0, 0, 1, 1)
        let gcx = Double(gb.minX + gb.maxX) * Double(tileSize) / 2
        let gcy = Double(gb.minY + gb.maxY) * Double(tileSize) / 2
        let hcx = Double(hullX) + Double(hullW) / 2, hcy = Double(hullY) + Double(hullH) / 2
        return ShieldEllipse(a: hullW / 2 + 45, b: hullH / 2 + 40, x: Int(hcx - gcx), y: Int(hcy - gcy))
    }

    /// Centre the ship in the player-ship area (game area ≈ 18 × 11 tiles).
    public static func autoOffsets(_ ship: Ship) -> ScreenOffsets {
        let gb = ship.gridBounds ?? (0, 0, 1, 1)
        let cols = gb.maxX - gb.minX, rows = gb.maxY - gb.minY
        let x = max(0, (17 - cols) / 2), yTwice = max(0, 11 - rows)
        return ScreenOffsets(x: x, y: yTwice / 2, vertical: (yTwice % 2) * tileSize / 2)
    }
}

/// Everything visual a ship needs, resolved for whichever art mode it uses.
public struct ArtBundle {
    public var hull: CGImage
    public var hullX: Int, hullY: Int                // grid pixel space
    public var floor: CGImage
    public var floorX: Int, floorY: Int              // relative to hull
    public var cloak: CGImage
    public var cloakX: Int, cloakY: Int              // relative to hull
    public var shield: CGImage
    public var ellipse: ShieldEllipse
    public var gibs: [GibPiece]
    public var miniship: CGImage
}

public enum ArtRenderer {
    /// Where each mount's weapon will be drawn (grid space), using real art when the catalog has it.
    public static func footprints(_ ship: Ship, catalog: GameCatalog?) -> [CGRect] {
        ship.mounts.enumerated().map { i, m in
            if i < ship.weapons.count, let art = catalog?.weaponArt(forWeapon: ship.weapons[i]) { return art.placement(for: m).rect }
            return HullGenerator.defaultFootprint(m)
        }
    }

    /// Just the hull + floor (fast path for live editor previews).
    public static func preview(_ ship: Ship, catalog: GameCatalog? = nil) -> (hull: CGImage, x: Int, y: Int, floor: CGImage?, fx: Int, fy: Int)? {
        switch ship.art {
        case .generated:
            guard let h = HullGenerator.generate(ship, footprints: footprints(ship, catalog: catalog)) else { return nil }
            let f = DerivedArt.floor(ship)
            return (h.image, h.x, h.y, f?.0, f?.1 ?? 0, f?.2 ?? 0)
        case .imported(let a):
            guard let img = PNG.image(a.base) else { return nil }
            if let fd = a.floor, let f = PNG.image(fd) {
                return (img, a.x, a.y, f, a.x + a.floorX, a.y + a.floorY)
            }
            let f = DerivedArt.floor(ship)
            return (img, a.x, a.y, f?.0, f?.1 ?? 0, f?.2 ?? 0)
        }
    }

    public static func render(_ ship: Ship, catalog: GameCatalog? = nil) -> ArtBundle? {
        let hull: CGImage, hx: Int, hy: Int
        var floorImg: CGImage?, fx = 0, fy = 0
        var cloakImg: CGImage?, cx = 0, cy = 0
        var shieldImg: CGImage?
        var gibs: [GibPiece] = []
        var mini: CGImage?
        switch ship.art {
        case .generated:
            guard let h = HullGenerator.generate(ship, footprints: footprints(ship, catalog: catalog)) else { return nil }
            hull = h.image; hx = h.x; hy = h.y
        case .imported(let a):
            guard let img = PNG.image(a.base) else { return nil }
            hull = img; hx = a.x; hy = a.y
            if let d = a.floor, let f = PNG.image(d) { floorImg = f; fx = a.floorX; fy = a.floorY }
            if let d = a.cloak, let f = PNG.image(d) { cloakImg = f; cx = a.cloakX; cy = a.cloakY }
            if let d = a.shield { shieldImg = PNG.image(d) }
            gibs = a.gibs
            if let d = a.miniship { mini = PNG.image(d) }
        }
        if floorImg == nil, let f = DerivedArt.floor(ship) { floorImg = f.0; fx = f.1 - hx; fy = f.2 - hy }
        let ellipse = ship.ellipse ?? DerivedArt.autoEllipse(hullX: hx, hullY: hy, hullW: hull.width, hullH: hull.height, ship: ship)
        // Imported ships keep their own shield art; everything else gets a bubble sized to the ellipse.
        if shieldImg == nil { shieldImg = DerivedArt.shield(a: ellipse.a, b: ellipse.b) }
        if gibs.count < 6 {
            // structural seams = room column boundaries, in hull-image px
            let seams = Set(ship.rooms.flatMap { [($0.x) * tileSize - hx, ($0.x + $0.w) * tileSize - hx] }).filter { $0 > 0 && $0 < hull.width }
            gibs = Wreckage.gibs(hull, settings: ship.wreckSettings, seams: Array(seams))
        }
        return ArtBundle(hull: hull, hullX: hx, hullY: hy,
                         floor: floorImg ?? Canvas(w: 1, h: 1).image(), floorX: fx, floorY: fy,
                         cloak: cloakImg ?? DerivedArt.cloak(hull), cloakX: cx, cloakY: cy,
                         shield: shieldImg!, ellipse: ellipse, gibs: gibs,
                         miniship: mini ?? DerivedArt.miniship(hull))
    }
}
