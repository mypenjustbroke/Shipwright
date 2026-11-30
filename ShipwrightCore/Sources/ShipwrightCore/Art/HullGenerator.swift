import Foundation
import CoreGraphics
import CoreText

struct StylePalette {
    var light: RGB, mid: RGB, dark: RGB, outline: RGB
    var accent: RGB, accentDark: RGB, glow: RGB, glass: RGB
    var pattern: StripeStyle
    var margin: Int        // body margin around rooms (px)
    var seamSpacing: Int   // panel seam spacing (px)
    var rust: Bool = false

    static func of(_ s: HullStyle) -> StylePalette {
        func p(_ l: RGB, _ m: RGB, _ d: RGB, _ o: RGB, _ a: RGB, _ ad: RGB, _ g: RGB, _ gl: RGB,
               _ pat: StripeStyle, _ margin: Int, _ seam: Int, rust: Bool = false) -> StylePalette {
            StylePalette(light: l, mid: m, dark: d, outline: o, accent: a, accentDark: ad, glow: g, glass: gl,
                         pattern: pat, margin: margin, seamSpacing: seam, rust: rust)
        }
        switch s {
        case .federation: return p(RGB(218, 216, 206), RGB(178, 176, 166), RGB(122, 120, 112), RGB(30, 30, 32), RGB(214, 112, 72), RGB(150, 70, 44), RGB(255, 186, 96), RGB(40, 64, 84), .solid, 16, 70)
        case .engi:       return p(RGB(198, 212, 216), RGB(150, 166, 172), RGB(96, 110, 118), RGB(22, 28, 34), RGB(40, 190, 170), RGB(24, 120, 110), RGB(96, 230, 255), RGB(28, 60, 80), .dashed, 14, 35)
        case .zoltan:     return p(RGB(228, 218, 172), RGB(192, 178, 122), RGB(132, 120, 80), RGB(42, 36, 22), RGB(126, 228, 96), RGB(70, 150, 50), RGB(160, 255, 130), RGB(50, 80, 40), .chevron, 18, 52)
        case .rebel:      return p(RGB(152, 142, 140), RGB(112, 102, 100), RGB(72, 64, 62), RGB(18, 14, 14), RGB(204, 44, 40), RGB(130, 24, 22), RGB(255, 96, 60), RGB(60, 30, 30), .segmented, 15, 44)
        case .mantis:     return p(RGB(200, 210, 124), RGB(152, 168, 82), RGB(98, 112, 52), RGB(30, 36, 14), RGB(232, 200, 60), RGB(160, 130, 30), RGB(255, 230, 120), RGB(60, 80, 30), .chevron, 16, 40)
        case .rock:       return p(RGB(198, 152, 112), RGB(160, 112, 76), RGB(104, 70, 46), RGB(40, 24, 14), RGB(240, 140, 50), RGB(170, 90, 30), RGB(255, 170, 80), RGB(70, 40, 20), .segmented, 18, 56, rust: true)
        case .slug:       return p(RGB(188, 162, 202), RGB(142, 114, 162), RGB(92, 68, 110), RGB(32, 20, 40), RGB(124, 222, 124), RGB(70, 150, 70), RGB(180, 255, 160), RGB(50, 30, 60), .dashed, 17, 46)
        case .crystal:    return p(RGB(208, 236, 242), RGB(152, 202, 216), RGB(92, 142, 162), RGB(20, 40, 50), RGB(164, 124, 255), RGB(100, 70, 190), RGB(200, 180, 255), RGB(40, 40, 90), .chevron, 16, 30)
        case .lanius:     return p(RGB(132, 136, 142), RGB(94, 98, 106), RGB(58, 60, 66), RGB(12, 12, 16), RGB(90, 222, 200), RGB(40, 140, 130), RGB(120, 255, 220), RGB(20, 40, 40), .solid, 15, 38)
        case .pirate:     return p(RGB(172, 152, 122), RGB(130, 112, 88), RGB(86, 72, 56), RGB(26, 20, 14), RGB(212, 182, 62), RGB(140, 110, 30), RGB(255, 140, 40), RGB(50, 40, 20), .segmented, 15, 42, rust: true)
        case .auto:       return p(RGB(152, 152, 158), RGB(112, 112, 118), RGB(72, 72, 78), RGB(16, 16, 18), RGB(232, 52, 52), RGB(150, 24, 24), RGB(255, 64, 40), RGB(80, 10, 10), .solid, 14, 35)
        }
    }

    /// Apply Customization colour overrides.
    func applying(_ look: HullLook) -> StylePalette {
        var p = self
        if let c = RGB(hex: look.primaryHex) {
            p.mid = c; p.light = c.mix(RGB(255, 255, 255), 0.32); p.dark = c.mix(RGB(0, 0, 0), 0.36)
        }
        if let c = RGB(hex: look.accentHex) { p.accent = c; p.accentDark = c.mix(RGB(0, 0, 0), 0.35) }
        if let c = RGB(hex: look.glowHex) { p.glow = c }
        if look.stripe != .styleDefault { p.pattern = look.stripe }
        return p
    }
}

public extension RGB {
    init?(hex: String?) {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF))
    }
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
}

public struct HullArt {
    public var image: CGImage
    /// Hull image top-left, in room-grid pixel space.
    public var x: Int, y: Int
    /// Engine nozzle mouths (grid space), for animated exhaust.
    public var nozzles: [(x: Double, y: Double, r: Double)] = []
}

/// Deterministic PRNG so flair (weathering) doesn't flicker between renders.
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state
    }
}

/// Builds hull art that wraps the ship's room layout, from the fixed parts kit plus flair.
public enum HullGenerator {
    /// Default weapon footprint (a basic laser) used where a mount has no weapon art.
    public static func defaultFootprint(_ m: WeaponMount) -> CGRect {
        WeaponPlacement(mount: m, frameW: 16, frameH: 60, anchorX: 2, anchorY: 44).rect
    }

    /// Palette for a style with Customization overrides (used by the UI for swatches).
    public static func paletteHexes(_ style: HullStyle) -> (hull: String, accent: String, glow: String) {
        let p = StylePalette.of(style)
        return (p.mid.hex, p.accent.hex, p.glow.hex)
    }

    /// - Parameter footprints: per mount, where the weapon sprite will be drawn (grid space).
    public static func generate(_ ship: Ship, footprints: [CGRect]? = nil) -> HullArt? {
        guard case .generated(let params) = ship.art, let gb = ship.gridBounds else { return nil }
        let look = params.look
        let pal = StylePalette.of(params.style).applying(look)
        let T = tileSize
        let grow = max(0, min(150, look.fillGaps))
        let padL = 170 + grow, padR = 190 + grow, padT = 130 + grow, padB = 130 + grow
        let gx0 = gb.minX * T, gy0 = gb.minY * T
        let W = (gb.maxX - gb.minX) * T + padL + padR
        let H = (gb.maxY - gb.minY) * T + padT + padB
        let ox = gx0 - padL, oy = gy0 - padT
        func cx(_ gx: Int) -> Int { gx - ox }
        func cy(_ gy: Int) -> Int { gy - oy }
        var seed: UInt64 = 1469598103934665603
        for r in ship.rooms { for v in [r.x, r.y, r.w, r.h] { seed = (seed ^ UInt64(bitPattern: Int64(v))) &* 1099511628211 } }
        var rng = SeededRNG(seed: seed)

        // ---- body silhouette: rooms + margin, shaped by the chosen contour
        var raw = Mask(w: W, h: H), roomsMask = Mask(w: W, h: H)
        let m = max(8, min(36, look.margin ?? pal.margin))
        for r in ship.rooms {
            raw.fillRect(cx(r.x * T) - m, cy(r.y * T) - m, cx((r.x + r.w) * T) + m, cy((r.y + r.h) * T) + m)
            roomsMask.fillRect(cx(r.x * T) - 3, cy(r.y * T) - 3, cx((r.x + r.w) * T) + 3, cy((r.y + r.h) * T) + 3)
        }
        let fill = grow
        let slope = max(0, min(2 * m - 4, look.slope))   // never cut into the rooms
        var body: Mask
        let plated = raw.bridged(fill * 2)          // plate over notches/gaps up to 2×fill wide
        switch look.contour {
        case .rounded:
            body = plated.blurred(6).thresholded(110)
        case .sloped:
            body = plated.closed(slope, .diamond).opened(slope, .diamond)
        case .blocky:
            body = plated
        }
        // soften: round off the hard corners where slopes meet the straight hull, so bevels read as
        // natural curves instead of sharp facets (blur + threshold keeps the area, rounds every kink)
        if look.contour != .rounded, look.softness > 0 {
            let r = max(1, min(20, look.softness))
            body = body.blurred(r / 2 + 1).thresholded(128)
        }
        body = body.union(roomsMask)   // guarantee every room tile sits on hull
        let field = body.blurred(2)
        guard let bb = body.bbox else { return nil }
        let bodyLen = Double(bb.maxX - bb.minX)

        func columnExtent(_ x: Int) -> (top: Int, bottom: Int)? {
            var t: Int?, b: Int?
            for y in 0..<H where body.on(x, y) { if t == nil { t = y }; b = y }
            guard let tt = t, let bbm = b else { return nil }
            return (tt, bbm)
        }
        let frontCol = columnExtent(bb.maxX - 6) ?? (bb.minY, bb.maxY)
        let backCol = columnExtent(bb.minX + 6) ?? (bb.minY, bb.maxY)
        let frontX = Double(bb.maxX), backX = Double(bb.minX)
        let frontCY = Double(frontCol.top + frontCol.bottom) / 2
        let frontHH = min(Double(frontCol.bottom - frontCol.top) / 2, 62)
        let backCY = Double(backCol.top + backCol.bottom) / 2
        let backHH = min(Double(backCol.bottom - backCol.top) / 2, 70)

        let canvas = Canvas(w: W, h: H)
        let c = canvas.ctx
        c.setShouldAntialias(false)          // FTL art is hard-edged pixel art
        c.interpolationQuality = .none
        let ol = pal.outline.cg
        let lw = CGFloat(max(1, min(3, look.outline)))
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

        // ---- fins (behind body)
        let paint = Painter(c: c, pal: pal, lw: lw)
        let finX = backX + bodyLen * max(0, min(0.85, params.finPosition))
        let finLen = min(bodyLen * 0.34, 190) * max(0.4, min(2.0, params.finLength))
        var finCenters: [CGPoint] = []
        for side in [-1.0, 1.0] {
            // the wing root sits on this side's hull edge where it starts…
            guard let ext = columnExtent(Int(finX + 8)) else { continue }
            let edgeY = side < 0 ? ext.top : ext.bottom
            // …and may only run as far as that edge stays level (so it never overhangs a notch or open space)
            var runEnd = Int(finX + 8)
            while runEnd < bb.maxX, let e = columnExtent(runEnd + 1), abs((side < 0 ? e.top : e.bottom) - edgeY) <= 3 { runEnd += 1 }
            let available = Double(runEnd) - finX
            let fitted = min(finLen, available / Self.finRootFactor(params.fins))
            guard fitted >= 14 else { continue }
            let edge = Double(edgeY) - side * 4
            finCenters.append(drawFins(params.fins, finX: finX, finLen: fitted, edge: edge, side: side,
                                       span: max(0.4, min(2.5, params.finSpan)), look: look, paint: paint))
        }

        // ---- engines (behind body): single / one per prong / custom placements
        var engineBlock = CGRect.zero
        var nozzleOut: [(x: Double, y: Double, r: Double)] = []
        let thrust = Exhaust.intensity(for: ship)
        let escale = max(0.5, min(1.8, params.engineScale))
        var anchors: [(x: Double, cy: Double, hh: Double)] = []
        switch params.engineLayout {
        case .single:
            anchors = [(backX, backCY, backHH * escale)]
        case .perProng:
            anchors = rearProngs(body, W: W, H: H).map { ($0.x, $0.cy, min($0.hh, 70) * escale) }
            if anchors.isEmpty { anchors = [(backX, backCY, backHH * escale)] }
        case .custom:
            let midY = Double(bb.minY + bb.maxY) / 2
            for e in params.customEngines {
                let ex = Double(e.x - ox), ey = Double(e.y - oy), hh = Double(max(8, e.size)) * escale
                anchors.append((ex, ey, hh))
                if params.symmetricEngines {
                    let my = 2 * midY - ey
                    if abs(my - ey) > 6 { anchors.append((ex, my, hh)) }
                }
            }
        }
        for (k, a) in anchors.enumerated() {
            let r = drawEngine(params.tail, backX: a.x, cy: a.cy, hh: a.hh, plume: params.plume, look: look, pal: pal,
                               intensity: thrust, in: c)
            if k == 0 { engineBlock = r.bounds }
            nozzleOut += r.nozzles.map { ($0.x + Double(ox), $0.y + Double(oy), $0.r) }
        }

        // ---- nose
        drawNose(params.nose, nx: frontX - 14, cy: frontCY, hh: frontHH, paint: paint)

        // ---- body fill, shading, bevel, accents, seams
        let parts = canvas.alphaMask().thresholded(1)
        // flat, top-lit shading bands (FTL-style) instead of a gradient
        let bandColors = [pal.light, pal.light.mix(pal.mid, 0.5), pal.mid, pal.mid.mix(pal.dark, 0.5), pal.dark]
        let bandStops = [0.0, 0.18, 0.42, 0.68, 0.86, 1.01]
        let bodyH = Double(max(1, bb.maxY - bb.minY))
        for y in bb.minY...bb.maxY {
            let t = Double(y - bb.minY) / bodyH
            let k = (0..<5).first { t >= bandStops[$0] && t < bandStops[$0 + 1] } ?? 4
            for x in bb.minX...bb.maxX where body.on(x, y) { canvas.set(x, y, bandColors[k]) }
        }

        let dist = body.insideDistance()
        let band = Double(m) - 3
        let outlineW = Float(Double(max(1, min(3, look.outline))) + 0.2)
        let seam = look.panelLines == .heavy ? max(14, pal.seamSpacing / 2) : pal.seamSpacing
        for y in 0..<H {
            for x in 0..<W {
                let d = dist[y * W + x]
                guard d > 0 else { continue }
                if d < outlineW { canvas.set(x, y, pal.outline); continue }
                if d < outlineW + 3 {
                    let up = !body.on(x, y - 6), down = !body.on(x, y + 6)
                    let col = up ? pal.light.mix(RGB(255, 255, 255), 0.25) : down ? pal.dark.mix(RGB(0, 0, 0), 0.2) : pal.mid
                    canvas.set(x, y, col); continue
                }
                let dd = Double(d)
                let inBand = dd > band - 4 && dd < band - 1
                var stripe = false
                switch pal.pattern {
                case .none, .styleDefault: stripe = false
                case .solid: stripe = inBand
                case .double: stripe = (dd > band - 5.5 && dd < band - 4) || (dd > band - 2.5 && dd < band - 1)
                case .dashed: stripe = inBand && ((x + ox) / 14) % 2 == 0
                case .chevron: stripe = inBand && (((x + ox) + ((y + oy) % 12)) / 10) % 3 != 0
                case .segmented: stripe = inBand && ((x + ox) / 40) % 3 != 2
                }
                if stripe { canvas.set(x, y, pal.accent); continue }
                if look.panelLines != .none, dd < band - 4 {
                    let sx = (x + ox) % seam
                    if sx == 0 { canvas.set(x, y, pal.dark.mix(RGB(0, 0, 0), 0.15)) }
                    else if sx == 1 { canvas.set(x, y, pal.light.mix(RGB(255, 255, 255), 0.15)) }
                }
                if look.panelLines == .heavy, dd > 6.5, dd < 7.5 { canvas.set(x, y, pal.dark.mix(pal.mid, 0.4)) }
            }
        }
        // deck plating + system hardware over each room, conduits through empty rooms
        if look.roomDetail {
            // the deck follows the hull's own contour, inset by the hull margin: rounded hulls get
            // rounded deck corners, sloped hulls get sloped ones — no square plates poking at curves
            var deck = Mask(w: W, h: H)
            let inset = Float(max(4, m - 3))
            for i in 0..<(W * H) where dist[i] > inset { deck.px[i] = 255 }
            canvas.clip(to: deck)
            RoomDetail.draw(ship: ship, origin: (ox, oy), paint: Painter(c: c, pal: pal, lw: 1))
            canvas.unclip()
            RoomDetail.bevel(deck, canvas: canvas, pal: pal)
        }

        // rivets along the bevel
        if look.greebles != .none {
            let step = look.greebles == .heavy ? 9 : 17
            for y in 0..<H {
                for x in stride(from: ((y + oy) * 7 - ox) % step + (((y + oy) * 7 - ox) % step < 0 ? step : 0), to: W, by: step) {
                    let d = dist[y * W + x]
                    if d > outlineW + 3.5 && d < outlineW + 4.5 { canvas.set(x, y, pal.dark.mix(RGB(0, 0, 0), 0.25)) }
                }
            }
        }
        // lit windows in the top/bottom margins
        if look.windows != .none {
            let step = look.windows == .heavy ? 24 : 48
            let lit = pal.glow.mix(RGB(255, 255, 230), 0.4)
            for x in stride(from: bb.minX + 40, to: bb.maxX - 40, by: step) {
                guard let ext = columnExtent(x) else { continue }
                for y in [ext.top + Int(band) - 6, ext.bottom - Int(band) + 4] {
                    guard dist[y * W + x] > outlineW + 3 else { continue }
                    for dx in 0..<5 { for dy in 0...1 { canvas.set(x + dx, y + dy, lit) } }
                }
            }
        }
        // weathering: smooth, gradual wear built from fractal noise (no dots)
        if look.weathering != .none {
            Weathering.apply(to: canvas, body: body, dist: dist, outlineW: outlineW, origin: (ox, oy),
                             heavy: look.weathering == .heavy, rust: pal.rust, pal: pal, seed: seed)
        }
        // outline just outside the body where it isn't covered by parts
        let ring = body.dilated(max(1, look.outline - 1), look.contour == .blocky ? .square : look.contour == .sloped ? .diamond : .round)
        for y in 0..<H { for x in 0..<W where !body.on(x, y) && ring.on(x, y) && !parts.on(x, y) {
            canvas.set(x, y, pal.outline)
        } }
        _ = field

        // ---- canopy (noses 0–1; the others carry their own sensors/glazing)
        if params.nose == 0 || params.nose == 1 {
            let cpx = frontX + 16
            c.fillPolygon([P(cpx - 22, frontCY - 10), P(cpx + 2, frontCY - 6), P(cpx + 10, frontCY),
                           P(cpx + 2, frontCY + 6), P(cpx - 22, frontCY + 10)], pal.glass.cg, stroke: ol, width: 1.5)
            c.strokeLine([P(cpx - 18, frontCY - 6), P(cpx, frontCY - 3)], pal.light.cg(alpha: 0.8), width: 1.5)
        }
        // antenna (heavy greebles)
        if look.greebles == .heavy {
            let ax = frontX - 70, ay = Double(columnExtent(Int(ax))?.top ?? bb.minY)
            c.strokeLine([P(ax, ay + 2), P(ax - 10, ay - 22)], ol, width: 1.5)
            c.fillEllipse(CGRect(x: ax - 13, y: ay - 26, width: 6, height: 6), pal.glow.cg, stroke: ol, width: 1)
        }

        // ---- emblem on the fins, registration on the engines
        if look.emblem != .none {
            for f in finCenters {
                if look.emblem == .custom, let e = look.customEmblem { drawPixelEmblem(e, at: f, in: c, pal: pal) }
                else { drawEmblem(look.emblem, at: f, size: 18, in: c, pal: pal) }
            }
        }
        if !look.registration.isEmpty {
            let at = engineBlock == .zero ? CGPoint(x: backX + 30, y: backCY) : CGPoint(x: engineBlock.midX, y: engineBlock.midY)
            drawText(String(look.registration.prefix(10)).uppercased(), at: at, in: c, color: pal.light, shadow: pal.outline,
                     vertical: engineBlock.height > engineBlock.width)
        }

        // ---- weapon cradles sized to each weapon's real footprint
        let mid = Double(bb.minY + bb.maxY) / 2
        for (i, mnt) in ship.mounts.enumerated() {
            let fp = (footprints?.indices.contains(i) == true ? footprints![i] : defaultFootprint(mnt))
                .offsetBy(dx: CGFloat(-ox), dy: CGFloat(-oy))
            let my = Double(cy(mnt.y))
            let up = my < mid   // top-half mount → weapon sits above it
            let len = max(20, fp.width * 0.7)
            let hullSide = up ? 1.0 : -1.0
            drawPod(params.pods, footprint: fp, mountY: my, up: up, len: len, hullSide: hullSide, paint: paint)
        }

        // ---- pixel-art pass
        let finalCanvas = pixelate(canvas, k: look.render.scale, outline: pal.outline)

        // ---- crop to content
        let alpha = finalCanvas.alphaMask().thresholded(1)
        guard let ab = alpha.bbox else { return nil }
        let pad = 4
        let x0 = max(0, ab.minX - pad), y0 = max(0, ab.minY - pad)
        let x1 = min(W, ab.maxX + pad + 1), y1 = min(H, ab.maxY + pad + 1)
        let img = finalCanvas.cropped(x0, y0, x1 - x0, y1 - y0)
        return HullArt(image: img, x: x0 + ox, y: y0 + oy, nozzles: nozzleOut)
    }



    // MARK: shaded parts

    /// Small toolkit for detailed, top-lit pixel-art parts.
    struct Painter {
        let c: CGContext
        let pal: StylePalette
        let lw: CGFloat
        var ol: CGColor { pal.outline.cg }

        func path(_ pts: [CGPoint]) -> CGPath {
            let p = CGMutablePath(); p.addLines(between: pts); p.closeSubpath(); return p
        }

        /// Fill a shape with lit top band, base, shadowed bottom band, then outline.
        func shaded(_ shape: CGPath, base: RGB) {
            let bb = shape.boundingBox
            c.saveGState(); c.addPath(shape); c.clip()
            c.setFillColor(base.cg); c.fill(bb)
            c.setFillColor(base.mix(RGB(255, 255, 255), 0.3).cg)
            c.fill(CGRect(x: bb.minX, y: bb.minY, width: bb.width, height: max(2, bb.height * 0.22)))
            c.setFillColor(base.mix(RGB(0, 0, 0), 0.3).cg)
            c.fill(CGRect(x: bb.minX, y: bb.maxY - max(2, bb.height * 0.25), width: bb.width, height: max(2, bb.height * 0.25)))
            c.restoreGState()
            c.addPath(shape); c.setStrokeColor(ol); c.setLineWidth(lw); c.setLineJoin(.round); c.strokePath()
        }
        func shaded(_ pts: [CGPoint], base: RGB) { shaded(path(pts), base: base) }
        func shaded(_ r: CGRect, radius: CGFloat, base: RGB) {
            shaded(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil), base: base)
        }

        /// A plate seam: dark line with a 1-px highlight beside it, clipped to a shape.
        func seam(_ a: CGPoint, _ b: CGPoint, base: RGB, clip: CGPath? = nil) {
            c.saveGState()
            if let clip { c.addPath(clip); c.clip() }
            c.strokeLine([a, b], base.mix(RGB(0, 0, 0), 0.4).cg, width: 1)
            c.strokeLine([CGPoint(x: a.x + 1, y: a.y + 1), CGPoint(x: b.x + 1, y: b.y + 1)], base.mix(RGB(255, 255, 255), 0.3).cg, width: 1)
            c.restoreGState()
        }

        /// A row of 1-px rivets between two points.
        func rivets(_ a: CGPoint, _ b: CGPoint, every: Double = 7, base: RGB) {
            let d = hypot(b.x - a.x, b.y - a.y)
            guard d > 2 else { return }
            c.setFillColor(base.mix(RGB(0, 0, 0), 0.5).cg)
            var t = every / 2
            while t < Double(d) {
                let x = a.x + (b.x - a.x) * t / d, y = a.y + (b.y - a.y) * t / d
                c.fill(CGRect(x: x.rounded(), y: y.rounded(), width: 1, height: 1))
                t += every
            }
        }

        /// A small glowing light (nav light / sensor).
        func light(_ p: CGPoint, _ col: RGB, size: Double = 3) {
            c.setFillColor(col.mix(RGB(0, 0, 0), 0.3).cg)
            c.fill(CGRect(x: p.x - size / 2 - 1, y: p.y - size / 2 - 1, width: size + 2, height: size + 2))
            c.setFillColor(col.mix(RGB(255, 255, 255), 0.4).cg)
            c.fill(CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size))
        }
    }

    /// Fins on one side (side −1 = top, +1 = bottom). Returns the emblem position.
    /// How far each wing's root runs along the hull, as a multiple of its length.
    static func finRootFactor(_ style: Int) -> Double {
        switch style { case 3: return 1.25; case 1, 4: return 0.92; case 2: return 1.08; default: return 1.0 }   // full reach (tip included)
    }

    static func drawFins(_ style: Int, finX: Double, finLen: Double, edge: Double, side: Double, span: Double = 1,
                         look: HullLook, paint: Painter) -> CGPoint {
        let pal = paint.pal, c = paint.c
        // d > 0 = outward; outward distances scale with span, the overlap into the hull (d < 0) doesn't
        func P(_ x: Double, _ d: Double) -> CGPoint { CGPoint(x: x, y: edge + side * (d > 0 ? d * span : d)) }
        var center = P(finX + finLen * 0.32, 24)
        func vent(_ x: Double, _ d: Double) {
            guard look.greebles != .none else { return }
            let p = P(x, d)
            c.fillRounded(CGRect(x: p.x, y: p.y - 4, width: 22, height: 8), radius: 1, pal.dark.mix(RGB(0, 0, 0), 0.35).cg)
            for k in 0..<4 { c.strokeLine([CGPoint(x: p.x + 3 + Double(k) * 5, y: p.y - 3), CGPoint(x: p.x + 3 + Double(k) * 5, y: p.y + 3)], pal.mid.cg, width: 1) }
        }
        switch style {
        case 0: // swept
            let pts = [P(finX, -8), P(finX + finLen, -8), P(finX + finLen * 0.45, 52), P(finX + finLen * 0.18, 52), P(finX - 6, 20)]
            paint.shaded(pts, base: pal.dark)
            paint.seam(P(finX + finLen * 0.1, 8), P(finX + finLen * 0.78, 8), base: pal.dark, clip: paint.path(pts))
            paint.rivets(P(finX + 4, 2), P(finX + finLen * 0.85, 2), base: pal.dark)
            c.strokeLine([P(finX + finLen * 0.45, 48), P(finX + finLen * 0.18, 48)], pal.accent.cg, width: 3)
            vent(finX + finLen * 0.05, look.greebles == .heavy ? 34 : 18)
        case 1: // stubby wings with nav lights
            let pts = [P(finX, -8), P(finX + finLen * 0.9, -8), P(finX + finLen * 0.8, 30), P(finX + finLen * 0.1, 34)]
            paint.shaded(pts, base: pal.dark)
            paint.seam(P(finX + finLen * 0.45, -6), P(finX + finLen * 0.42, 32), base: pal.dark, clip: paint.path(pts))
            paint.rivets(P(finX + 6, 4), P(finX + finLen * 0.8, 4), base: pal.dark)
            c.strokeLine([P(finX + finLen * 0.12, 30), P(finX + finLen * 0.78, 27)], pal.accent.cg, width: 3)
            paint.light(P(finX + finLen * 0.8, 24), pal.glow)
            center = P(finX + finLen * 0.25, 16)
            vent(finX + finLen * 0.5, 12)
        case 2: // forward-swept
            let pts = [P(finX, -8), P(finX + finLen * 0.85, -8), P(finX + finLen * 1.05, 46), P(finX + finLen * 0.78, 50), P(finX + 10, 14)]
            paint.shaded(pts, base: pal.dark)
            paint.seam(P(finX + finLen * 0.3, 4), P(finX + finLen * 0.92, 36), base: pal.dark, clip: paint.path(pts))
            paint.rivets(P(finX + 10, 2), P(finX + finLen * 0.8, 2), base: pal.dark)
            c.strokeLine([P(finX + finLen * 1.02, 43), P(finX + finLen * 0.8, 46)], pal.accent.cg, width: 3)
            center = P(finX + finLen * 0.5, 20)
            vent(finX + finLen * 0.1, 8)
        case 3: // delta wing
            let pts = [P(finX - 6, -8), P(finX + finLen * 1.25, -8), P(finX + finLen * 0.12, 64), P(finX - 12, 44)]
            paint.shaded(pts, base: pal.dark)
            paint.seam(P(finX + finLen * 0.15, 6), P(finX + finLen * 0.95, 6), base: pal.dark, clip: paint.path(pts))
            paint.seam(P(finX + finLen * 0.1, 22), P(finX + finLen * 0.6, 22), base: pal.dark, clip: paint.path(pts))
            c.strokeLine([P(finX + finLen * 1.2, -4), P(finX + finLen * 0.14, 60)], pal.accent.cg, width: 2)   // leading edge
            paint.rivets(P(finX, 2), P(finX + finLen * 1.1, 2), base: pal.dark)
            paint.light(P(finX + finLen * 0.12, 58), pal.glow)
            center = P(finX + finLen * 0.3, 30)
            vent(finX + finLen * 0.5, 12)
        case 4: // radiator panels on struts
            let strut = CGRect(x: finX + finLen * 0.38, y: min(P(0, -6).y, P(0, 24).y), width: 10, height: abs(P(0, 24).y - P(0, -6).y))
            paint.shaded(strut, radius: 2, base: pal.dark)
            let pr = CGRect(x: finX + finLen * 0.05, y: min(P(0, 20).y, P(0, 52).y), width: finLen * 0.85, height: abs(P(0, 52).y - P(0, 20).y))
            paint.shaded(pr, radius: 3, base: pal.mid)
            c.saveGState(); c.clip(to: pr.insetBy(dx: 3, dy: 3))
            var x = pr.minX + 5
            while x < pr.maxX - 3 {   // fin grille: dark slats with faint heat glow every third
                c.setFillColor(pal.dark.cg); c.fill(CGRect(x: x, y: pr.minY + 3, width: 2, height: pr.height - 6))
                if Int(x) % 3 == 0 { c.setFillColor(pal.glow.mix(pal.dark, 0.6).cg); c.fill(CGRect(x: x + 2, y: pr.minY + 5, width: 1, height: pr.height - 10)) }
                x += 5
            }
            c.restoreGState()
            paint.rivets(CGPoint(x: pr.minX + 3, y: pr.minY + 2), CGPoint(x: pr.maxX - 3, y: pr.minY + 2), base: pal.mid)
            center = CGPoint(x: strut.midX, y: strut.midY)
        default: // twin stabilisers
            for (k, scale) in [(0.0, 1.0), (0.48, 0.75)] {
                let x0 = finX + finLen * k, L = finLen * 0.42, h = 50 * scale
                let pts = [P(x0, -8), P(x0 + L, -8), P(x0 + L * 0.55, h), P(x0 + L * 0.3, h), P(x0 - 4, h * 0.4)]
                paint.shaded(pts, base: pal.dark)
                paint.seam(P(x0 + L * 0.15, 6), P(x0 + L * 0.8, 6), base: pal.dark, clip: paint.path(pts))
                c.strokeLine([P(x0 + L * 0.55, h - 3), P(x0 + L * 0.3, h - 3)], pal.accent.cg, width: 2)
            }
            center = P(finX + finLen * 0.18, 22)
            vent(finX + finLen * 0.55, 6)
        }
        return center
    }

    static func drawNose(_ style: Int, nx: Double, cy: Double, hh: Double, paint: Painter) {
        let pal = paint.pal, c = paint.c
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        switch style {
        case 0: // spike
            let len = hh * 1.4 + 34
            let pts = [P(nx, cy - hh * 0.85), P(nx + len, cy), P(nx, cy + hh * 0.85)]
            paint.shaded(pts, base: pal.mid)
            let path = paint.path(pts)
            paint.seam(P(nx + len * 0.32, cy - hh), P(nx + len * 0.32, cy + hh), base: pal.mid, clip: path)
            paint.rivets(P(nx + len * 0.32 - 3, cy - hh * 0.5), P(nx + len * 0.32 - 3, cy + hh * 0.5), every: 6, base: pal.mid)
            c.strokeLine([P(nx + 10, cy - hh * 0.55), P(nx + len - 8, cy)], pal.accent.cg, width: 2)
        case 1: // armoured prow: layered plates
            let len = hh * 0.9 + 22
            let outer = [P(nx, cy - hh * 0.95), P(nx + len * 0.6, cy - hh * 0.75), P(nx + len, cy - hh * 0.3),
                         P(nx + len, cy + hh * 0.3), P(nx + len * 0.6, cy + hh * 0.75), P(nx, cy + hh * 0.95)]
            paint.shaded(outer, base: pal.mid)
            let inner = [P(nx + len * 0.62, cy - hh * 0.66), P(nx + len * 0.94, cy - hh * 0.26), P(nx + len * 0.94, cy + hh * 0.26), P(nx + len * 0.62, cy + hh * 0.66)]
            paint.shaded(inner, base: pal.mid.mix(pal.dark, 0.35))
            paint.rivets(P(nx + len * 0.66, cy - hh * 0.5), P(nx + len * 0.66, cy + hh * 0.5), every: 6, base: pal.mid)
            paint.seam(P(nx + len * 0.3, cy - hh * 0.9), P(nx + len * 0.3, cy + hh * 0.9), base: pal.mid, clip: paint.path(outer))
        case 2: // split mandibles with sensor dish
            let len = hh * 1.2 + 40
            for side in [-1.0, 1.0] {
                let pts = [P(nx, cy + side * hh), P(nx + len, cy + side * hh * 0.5), P(nx + len * 0.85, cy + side * hh * 0.2), P(nx, cy + side * hh * 0.15)]
                paint.shaded(pts, base: pal.mid)
                paint.seam(P(nx + len * 0.4, cy + side * hh), P(nx + len * 0.4, cy + side * hh * 0.1), base: pal.mid, clip: paint.path(pts))
                paint.rivets(P(nx + 6, cy + side * hh * 0.6), P(nx + len * 0.75, cy + side * hh * 0.45), base: pal.mid)
                c.strokeLine([P(nx + len * 0.6, cy + side * hh * 0.62), P(nx + len * 0.95, cy + side * hh * 0.5)], pal.accent.cg, width: 2)
            }
            let dish = CGRect(x: nx + len * 0.3, y: cy - 10, width: 20, height: 20)
            paint.shaded(CGPath(ellipseIn: dish, transform: nil), base: pal.dark)
            c.fillEllipse(dish.insetBy(dx: 5, dy: 5), pal.glow.cg)
            c.strokeLine([P(dish.midX, dish.midY), P(dish.maxX + 10, dish.midY)], paint.ol, width: 1)
            paint.light(P(dish.maxX + 11, dish.midY), pal.glow, size: 2)
        case 3: // hammerhead: neck + wide sensor head with window strip
            let len = hh * 1.1 + 30
            let neck = CGRect(x: nx, y: cy - hh * 0.5, width: len * 0.5, height: hh)
            paint.shaded(neck, radius: 3, base: pal.mid)
            paint.rivets(P(neck.minX + 4, neck.minY + 3), P(neck.maxX - 4, neck.minY + 3), base: pal.mid)
            let head = CGRect(x: nx + len * 0.45, y: cy - hh * 1.25, width: len * 0.5, height: hh * 2.5)
            paint.shaded(head, radius: 8, base: pal.mid)
            let strip = CGRect(x: head.maxX - 10, y: head.minY + 8, width: 5, height: head.height - 16)
            c.fillRounded(strip, radius: 2, pal.glass.cg, stroke: paint.ol, width: 1)
            c.setFillColor(pal.light.cg); c.fill(CGRect(x: strip.minX + 1, y: strip.minY + 2, width: 1, height: strip.height * 0.4))
            paint.seam(P(head.minX + 6, head.midY), P(head.maxX - 14, head.midY), base: pal.mid)
            paint.light(P(head.midX, head.minY + 5), pal.glow); paint.light(P(head.midX, head.maxY - 5), pal.glow)
        case 4: // lance: collar + long needle with sensor tip
            let collar = CGRect(x: nx, y: cy - hh * 0.65, width: 20, height: hh * 1.3)
            paint.shaded(collar, radius: 3, base: pal.dark)
            paint.rivets(P(collar.midX, collar.minY + 3), P(collar.midX, collar.maxY - 3), every: 6, base: pal.dark)
            let len = hh * 1.6 + 70
            let pts = [P(nx + 18, cy - hh * 0.38), P(nx + 18 + len, cy), P(nx + 18, cy + hh * 0.38)]
            paint.shaded(pts, base: pal.mid)
            for k in 1...3 { paint.seam(P(nx + 18 + len * Double(k) / 5, cy - hh), P(nx + 18 + len * Double(k) / 5, cy + hh), base: pal.mid, clip: paint.path(pts)) }
            c.strokeLine([P(nx + 22, cy - hh * 0.2), P(nx + 18 + len * 0.8, cy - 1)], pal.accent.cg, width: 1)
            paint.light(P(nx + 18 + len + 2, cy), pal.glow, size: 3)
        default: // bridge dome with window band
            let len = hh * 1.1 + 26
            let dome = CGRect(x: nx - len * 0.6, y: cy - hh * 0.95, width: len * 1.6, height: hh * 1.9)
            c.saveGState(); c.clip(to: CGRect(x: nx, y: dome.minY - 2, width: dome.width, height: dome.height + 4))
            paint.shaded(CGPath(ellipseIn: dome, transform: nil), base: pal.mid)
            c.restoreGState()
            // window band following the dome's curve
            for k in -3...3 {
                let a = Double(k) * 0.22
                let wx = dome.midX + cos(a) * dome.width * 0.4, wy = dome.midY + sin(a) * dome.height * 0.4
                c.fillRounded(CGRect(x: wx - 3, y: wy - 3, width: 6, height: 6), radius: 1, pal.glass.cg, stroke: paint.ol, width: 1)
                c.setFillColor(pal.light.cg); c.fill(CGRect(x: wx - 2, y: wy - 2, width: 1, height: 1))
            }
            paint.seam(P(nx + len * 0.25, cy - hh * 0.85), P(nx + len * 0.25, cy + hh * 0.85), base: pal.mid)
            paint.light(P(dome.maxX - 3, cy), pal.glow, size: 2)
        }
    }

    /// The cradle a weapon sits in (fp = weapon footprint, canvas space).
    static func drawPod(_ style: Int, footprint fp: CGRect, mountY my: Double, up: Bool, len: Double, hullSide: Double, paint: Painter) {
        let pal = paint.pal, c = paint.c
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        switch style {
        case 0: // turret pad
            let r = CGRect(x: fp.minX + 2, y: my - 4, width: len, height: 9)
            paint.shaded(r, radius: 3, base: pal.dark)
            c.strokeLine([P(r.minX + 4, r.midY), P(r.maxX - 4, r.midY)], pal.accentDark.cg, width: 2)
            paint.rivets(P(r.minX + 2, r.minY + 2), P(r.maxX - 2, r.minY + 2), every: 5, base: pal.dark)
        case 1: // pylon pod
            let r = CGRect(x: fp.minX, y: up ? my - 2 : my - 7, width: len + 6, height: 9)
            let pylon = CGRect(x: r.midX - 3, y: min(r.midY, r.midY + hullSide * 16), width: 6, height: 16)
            paint.shaded(pylon, radius: 1, base: pal.dark)
            paint.shaded(r, radius: 4.5, base: pal.mid)
            c.strokeLine([P(r.minX + 5, r.midY - 1.5), P(r.maxX - 5, r.midY - 1.5)], pal.light.cg, width: 1)
            paint.light(P(r.maxX - 3, r.midY), pal.glow, size: 2)
        case 2: // rail cradle
            let r = CGRect(x: fp.minX - 4, y: fp.minY - 3, width: fp.width * 0.55, height: fp.height + 6)
            paint.shaded(r, radius: 3, base: pal.dark)
            let ly = up ? r.maxY - 3 : r.minY + 3
            c.strokeLine([P(r.minX + 3, ly), P(r.maxX - 3, ly)], pal.accent.cg, width: 2)
            paint.rivets(P(r.minX + 3, r.midY), P(r.maxX - 3, r.midY), every: 6, base: pal.dark)
        case 3: // armoured turret housing
            let w = max(22, len * 0.6), h = 18.0
            let dome = CGRect(x: fp.minX, y: my - h / 2, width: w, height: h)
            paint.shaded(CGPath(ellipseIn: dome, transform: nil), base: pal.mid)
            c.setFillColor(pal.dark.mix(RGB(0, 0, 0), 0.4).cg)
            c.fill(CGRect(x: dome.minX + 4, y: my - 1, width: w - 8, height: 2))          // gun slot
            paint.rivets(P(dome.minX + 4, dome.midY + hullSide * 5), P(dome.maxX - 4, dome.midY + hullSide * 5), every: 5, base: pal.mid)
        case 4: // hardpoint clamps
            let strip = CGRect(x: fp.minX, y: my - 2, width: len + 4, height: 4)
            paint.shaded(strip, radius: 1, base: pal.dark)
            for x in [fp.minX + 2, fp.minX + len - 4] {
                let clamp = CGRect(x: x, y: my - 8, width: 7, height: 16)
                paint.shaded(clamp, radius: 2, base: pal.mid)
                c.setFillColor(pal.dark.cg); c.fill(CGRect(x: clamp.midX, y: clamp.minY + 3, width: 1, height: clamp.height - 6))
            }
        default: // recessed bay with hatch doors
            let bay = CGRect(x: fp.minX - 2, y: up ? my - 1 : my - 11, width: len + 8, height: 12)
            c.fillRounded(bay, radius: 2, pal.dark.mix(RGB(0, 0, 0), 0.55).cg, stroke: paint.ol, width: paint.lw)
            c.setFillColor(pal.dark.mix(RGB(0, 0, 0), 0.25).cg)
            c.fill(CGRect(x: bay.minX + 2, y: up ? bay.maxY - 3 : bay.minY + 1, width: bay.width - 4, height: 2))
            for (x, dir) in [(bay.minX - 6, -1.0), (bay.maxX, 1.0)] {   // opened hatch doors
                let door = CGRect(x: x, y: up ? my - 6 : my - 4, width: 6, height: 10)
                paint.shaded(door, radius: 1, base: pal.mid)
                _ = dir
            }
        }
    }

    // MARK: engines

    /// Rear-facing prongs: groups of rows whose rear edge reaches (near) the back of the ship.
    static func rearProngs(_ body: Mask, W: Int, H: Int) -> [(x: Double, cy: Double, hh: Double)] {
        var lx = [Int?](repeating: nil, count: H)
        for y in 0..<H { for x in 0..<W where body.on(x, y) { lx[y] = x; break } }
        guard let minX = lx.compactMap({ $0 }).min() else { return [] }
        let tol = 22
        var out: [(Double, Double, Double)] = []
        var start: Int?
        func close(_ end: Int) {
            guard let s = start else { return }
            let h = end - s
            if h >= 18 {
                let rx = (s..<end).compactMap { lx[$0] }.min() ?? minX
                out.append((Double(rx), Double(s + end) / 2, Double(h) / 2))
            }
            start = nil
        }
        for y in 0..<H {
            if let x = lx[y], x <= minX + tol { if start == nil { start = y } } else { close(y) }
        }
        close(H)
        return out
    }

    /// Draws one engine joined to the hull at `backX`, centred on `cy`, `hh` = half-height. Returns its bounds.
    @discardableResult
    static func drawEngine(_ style: Int, backX: Double, cy: Double, hh: Double, plume: Amount,
                           look: HullLook, pal: StylePalette, intensity: Double = 0.45,
                           in c: CGContext) -> (bounds: CGRect, nozzles: [(x: Double, y: Double, r: Double)]) {
        func throat(_ r: CGRect, outline: Bool = true) {
            Exhaust.throat(r, glow: pal.glow, outline: outline ? pal.outline : nil, lineWidth: CGFloat(max(1, min(3, look.outline))),
                           intensity: intensity, in: c)
        }
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        let ol = pal.outline.cg
        let lw = CGFloat(max(1, min(3, look.outline)))
        let tx = backX + 16
        var nozzles: [(x: Double, y: Double, r: Double)] = []   // rear nozzle mouths, for plumes
        var bounds = CGRect.zero
        let heat = pal.dark.mix(RGB(70, 62, 120), 0.35)          // heat-blued metal near the nozzle
        let heat2 = pal.dark.mix(RGB(150, 90, 60), 0.3)           // scorched band

        /// A shaded metal block: lit top band, mid, shadowed bottom, outline, optional rivets.
        func plate(_ r: CGRect, radius: CGFloat, base: RGB, rivets: Bool = true) {
            c.fillRounded(r, radius: radius, base.cg, stroke: ol, width: lw)
            c.saveGState()
            c.addPath(CGPath(roundedRect: r.insetBy(dx: lw, dy: lw), cornerWidth: max(0, radius - lw), cornerHeight: max(0, radius - lw), transform: nil))
            c.clip()
            c.setFillColor(base.mix(RGB(255, 255, 255), 0.28).cg)
            c.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: max(2, r.height * 0.22)))
            c.setFillColor(base.mix(RGB(0, 0, 0), 0.3).cg)
            c.fill(CGRect(x: r.minX, y: r.maxY - max(2, r.height * 0.24), width: r.width, height: max(2, r.height * 0.24)))
            c.restoreGState()
            if rivets && r.width > 16 && r.height > 12 {
                c.setFillColor(base.mix(RGB(0, 0, 0), 0.45).cg)
                var x = r.minX + 5
                while x < r.maxX - 4 {
                    c.fill(CGRect(x: x.rounded(), y: (r.minY + 3).rounded(), width: 1, height: 1))
                    c.fill(CGRect(x: x.rounded(), y: (r.maxY - 4).rounded(), width: 1, height: 1))
                    x += 7
                }
            }
        }
        /// Vertical ring band (a seam or coil) across a horizontal cylinder.
        func ring(_ x: Double, _ r: CGRect, _ col: RGB, width: CGFloat = 3) {
            c.fillRounded(CGRect(x: x, y: r.minY - 1, width: width, height: r.height + 2), radius: 1, col.cg, stroke: ol, width: 1)
        }
        /// A flared bell nozzle opening backwards (left) from x0, with ribs and heat tint.
        func bell(_ x0: Double, _ cy: Double, inner: Double, outer: Double, len: Double) {
            let pts = [P(x0, cy - inner), P(x0 - len, cy - outer), P(x0 - len, cy + outer), P(x0, cy + inner)]
            c.fillPolygon(pts, heat.cg, stroke: ol, width: lw)
            c.saveGState(); c.beginPath(); c.addLines(between: pts); c.closePath(); c.clip()
            c.setFillColor(heat.mix(RGB(255, 255, 255), 0.18).cg)
            c.fill(CGRect(x: x0 - len, y: cy - outer, width: len, height: outer * 0.45))
            for k in 1...3 {   // ribs
                let x = x0 - len * Double(k) / 4
                c.setFillColor(heat.mix(RGB(0, 0, 0), 0.35).cg)
                c.fill(CGRect(x: x.rounded(), y: cy - outer, width: 1, height: outer * 2))
            }
            c.restoreGState()
        }

        switch style {
        case 0: // triple nozzles in a bolted housing with side vents
            let r = CGRect(x: tx - 50, y: cy - hh * 0.95, width: 66, height: hh * 1.9)
            plate(r, radius: 6, base: pal.dark)
            for k in 0..<3 {   // vent slats on the housing
                let vy = r.minY + 6 + Double(k) * 4
                c.setFillColor(pal.dark.mix(RGB(0, 0, 0), 0.5).cg)
                c.fill(CGRect(x: r.maxX - 18, y: vy, width: 12, height: 2))
            }
            for k in 0..<3 {
                let ny = cy + (Double(k) - 1) * hh * 0.6, rr = min(14, hh * 0.27)
                bell(r.minX + 2, ny, inner: rr * 0.7, outer: rr, len: 14)
                ring(r.minX - 2, CGRect(x: 0, y: ny - rr * 0.75, width: 0, height: rr * 1.5), heat2, width: 3)
                throat(CGRect(x: r.minX - 17, y: ny - rr * 0.8, width: 8, height: rr * 1.6), outline: false)
                nozzles.append((r.minX - 16, ny, rr * 0.85))
            }
            bounds = r.union(CGRect(x: r.minX - 18, y: r.minY, width: 18, height: r.height))
        case 1: // twin nacelles: intake, banded cylinder, heat-blued tail, flared nozzle, pylon
            for side in [-1.0, 1.0] {
                let ny = cy + side * hh * 0.85
                let r = CGRect(x: tx - 74, y: ny - 15, width: 140, height: 30)
                c.fillRounded(CGRect(x: r.midX - 6, y: min(ny, cy) , width: 12, height: abs(ny - cy)), radius: 2, pal.dark.cg, stroke: ol, width: 1)   // pylon
                plate(r, radius: 13, base: pal.mid)
                c.fillRounded(CGRect(x: r.maxX - 10, y: ny - 9, width: 8, height: 18), radius: 3, pal.dark.mix(RGB(0, 0, 0), 0.5).cg)  // intake
                for x in [r.minX + 26, r.minX + 50, r.minX + 90] { ring(x, r, pal.dark) }
                c.setFillColor(heat.cg); c.fill(CGRect(x: r.minX + 4, y: ny - 12, width: 20, height: 24))   // heat-blued tail
                bell(r.minX + 4, ny, inner: 9, outer: 13, len: 12)
                throat(CGRect(x: r.minX - 13, y: ny - 10, width: 8, height: 20), outline: false)
                bounds = bounds == .zero ? r : bounds.union(r)
                nozzles.append((r.minX - 12, ny, 10))
            }
        case 2: // ring drive: torus with spokes around a glowing core
            let ry = max(24, hh * 1.05)
            let r = CGRect(x: tx - 62, y: cy - ry, width: 50, height: ry * 2)
            bounds = r
            c.fillRounded(CGRect(x: tx - 40, y: cy - 11, width: 62, height: 22), radius: 4, pal.mid.cg, stroke: ol, width: lw)  // spindle
            c.setFillColor(pal.light.cg); c.fill(CGRect(x: tx - 36, y: cy - 9, width: 54, height: 3))
            c.fillEllipse(r, pal.dark.cg, stroke: ol, width: lw)
            c.fillEllipse(r.insetBy(dx: 3, dy: 3), pal.mid.cg)
            c.fillEllipse(CGRect(x: r.minX + 3, y: r.minY + 3, width: r.width - 6, height: (r.height - 6) * 0.5), pal.light.mix(pal.mid, 0.4).cg)
            let core = r.insetBy(dx: 10, dy: 12)
            throat(core)
            for a in stride(from: 0.0, to: 360.0, by: 90.0) {   // spokes
                let rad = a * .pi / 180
                c.strokeLine([P(core.midX + cos(rad) * core.width * 0.5, core.midY + sin(rad) * core.height * 0.5),
                              P(r.midX + cos(rad) * r.width * 0.47, r.midY + sin(rad) * r.height * 0.47)], ol, width: 2)
            }
            nozzles.append((r.minX, cy, ry * 0.6))
        case 3: // bell thruster: bolted housing, gimbal ring, big ribbed bell
            let h = hh * 0.85
            let housing = CGRect(x: tx - 26, y: cy - h * 0.7, width: 46, height: h * 1.4)
            plate(housing, radius: 4, base: pal.mid)
            c.setFillColor(pal.dark.cg); c.fill(CGRect(x: housing.minX + 14, y: housing.minY + 2, width: 1, height: housing.height - 4))
            ring(tx - 30, CGRect(x: 0, y: cy - h * 0.55, width: 0, height: h * 1.1), heat2, width: 4)   // gimbal ring
            bell(tx - 30, cy, inner: h * 0.5, outer: h * 0.95, len: 30)
            throat(CGRect(x: tx - 66, y: cy - h * 0.88, width: 10, height: h * 1.76))
            bounds = housing.union(CGRect(x: tx - 66, y: cy - h * 0.95, width: 40, height: h * 1.9))
            nozzles.append((tx - 64, cy, h * 0.8))
        case 4: // ion drive: long cylinder with glowing coil rings on brackets and a grilled end cap
            let h = max(10, hh * 0.6)
            let r = CGRect(x: tx - 96, y: cy - h, width: 120, height: h * 2)
            bounds = r
            plate(r, radius: h * 0.6, base: pal.mid)
            for k in 0..<3 {
                let x = r.minX + 22 + Double(k) * 26
                c.fillRounded(CGRect(x: x - 2, y: cy - h - 3, width: 10, height: h * 2 + 6), radius: 2, pal.dark.cg, stroke: ol, width: 1)  // bracket
                c.fillRounded(CGRect(x: x + 2, y: cy - h + 1, width: 2, height: h * 2 - 2), radius: 1, pal.glow.cg)                         // coil glow
                c.setFillColor(pal.glow.mix(RGB(255, 255, 255), 0.6).cg); c.fill(CGRect(x: x + 2, y: cy - h * 0.4, width: 2, height: h * 0.5))
            }
            c.fillRounded(CGRect(x: r.minX - 6, y: cy - h * 0.95, width: 10, height: h * 1.9), radius: 3, pal.dark.cg, stroke: ol, width: lw)  // end cap
            for k in 0..<3 { c.setFillColor(pal.dark.mix(RGB(0, 0, 0), 0.5).cg); c.fill(CGRect(x: r.minX - 4, y: cy - h * 0.6 + Double(k) * h * 0.5, width: 6, height: 1)) }
            throat(CGRect(x: r.minX - 12, y: cy - h * 0.7, width: 9, height: h * 1.4), outline: false)
            nozzles.append((r.minX - 11, cy, h * 0.7))
        default: // quad cluster: armoured block with four gimballed bells and a cross brace
            let r = CGRect(x: tx - 44, y: cy - hh * 0.9, width: 60, height: hh * 1.8)
            bounds = r
            plate(r, radius: 5, base: pal.dark)
            c.setFillColor(pal.dark.mix(RGB(0, 0, 0), 0.45).cg)
            c.fill(CGRect(x: r.minX + 4, y: cy - 1, width: r.width - 8, height: 2))                 // cross brace
            c.fill(CGRect(x: r.midX - 1, y: r.minY + 4, width: 2, height: r.height - 8))
            let rr = min(11, hh * 0.32)
            for row in [-1.0, 1.0] { for col in [0.0, 1.0] {
                let ny = cy + row * hh * 0.45
                let bx = r.minX + 2 - col * 4
                if col == 0 {
                    bell(bx, ny, inner: rr * 0.6, outer: rr * 0.95, len: 11)
                    throat(CGRect(x: bx - 16, y: ny - rr * 0.75, width: 7, height: rr * 1.5), outline: false)
                    nozzles.append((bx - 15, ny, rr * 0.8))
                }
            } }
            bounds = bounds.union(CGRect(x: r.minX - 16, y: r.minY, width: 16, height: r.height))
        }
        // exhaust plumes (static, baked into the hull image)
        if plume != .none {
            for n in nozzles {
                Exhaust.plume(at: n.x + 2, n.y, radius: n.r, length: Exhaust.baseLength(plume), intensity: intensity,
                              phase: 0, glow: pal.glow, in: c)
                let len = Exhaust.baseLength(plume) * 1.4
                bounds = bounds.union(CGRect(x: n.x - len, y: n.y - n.r * 1.2, width: len, height: n.r * 2.4))
            }
        }
        return (bounds, nozzles)
    }

    // MARK: flair helpers

    static func drawEmblem(_ e: Emblem, at p: CGPoint, size s: CGFloat, in c: CGContext, pal: StylePalette) {
        let fill = pal.accent.cg, ol = pal.outline.cg
        let r = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
        switch e {
        case .none, .custom: return
        case .star:
            let pts = (0..<10).map { i -> CGPoint in
                let a = Double(i) * .pi / 5 - .pi / 2, rr = i % 2 == 0 ? s / 2 : s / 4.5
                return CGPoint(x: p.x + rr * cos(a), y: p.y + rr * sin(a))
            }
            c.fillPolygon(pts, fill, stroke: ol, width: 1)
        case .ring:
            c.fillEllipse(r, ol); c.fillEllipse(r.insetBy(dx: 1.5, dy: 1.5), fill); c.fillEllipse(r.insetBy(dx: s * 0.28, dy: s * 0.28), ol)
        case .chevron:
            c.fillPolygon([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.midY - 2), CGPoint(x: r.maxX, y: r.minY),
                           CGPoint(x: r.maxX, y: r.minY + 6), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + 6)], fill, stroke: ol, width: 1)
        case .skull:
            c.fillEllipse(CGRect(x: r.minX + 1, y: r.minY, width: s - 2, height: s * 0.75), fill, stroke: ol, width: 1)
            c.fillRounded(CGRect(x: r.minX + s * 0.25, y: r.minY + s * 0.6, width: s * 0.5, height: s * 0.35), radius: 2, fill, stroke: ol, width: 1)
            c.fillEllipse(CGRect(x: r.minX + s * 0.22, y: r.minY + s * 0.28, width: s * 0.2, height: s * 0.2), ol)
            c.fillEllipse(CGRect(x: r.minX + s * 0.58, y: r.minY + s * 0.28, width: s * 0.2, height: s * 0.2), ol)
        case .gear:
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                c.fillRounded(CGRect(x: p.x + cos(a) * s * 0.42 - 2.5, y: p.y + sin(a) * s * 0.42 - 2.5, width: 5, height: 5), radius: 1, fill, stroke: ol, width: 1)
            }
            c.fillEllipse(r.insetBy(dx: s * 0.14, dy: s * 0.14), fill, stroke: ol, width: 1)
            c.fillEllipse(r.insetBy(dx: s * 0.36, dy: s * 0.36), ol)
        case .wings:
            for side in [-1.0, 1.0] {
                c.fillPolygon([CGPoint(x: p.x, y: p.y), CGPoint(x: p.x + side * s * 0.6, y: p.y - s * 0.35),
                               CGPoint(x: p.x + side * s * 0.5, y: p.y), CGPoint(x: p.x + side * s * 0.6, y: p.y + s * 0.1)], fill, stroke: ol, width: 1)
            }
            c.fillEllipse(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6), ol)
        case .bolt:
            c.fillPolygon([CGPoint(x: p.x + 2, y: r.minY), CGPoint(x: p.x - 5, y: p.y + 1), CGPoint(x: p.x, y: p.y + 1),
                           CGPoint(x: p.x - 2, y: r.maxY), CGPoint(x: p.x + 6, y: p.y - 2), CGPoint(x: p.x + 1, y: p.y - 2)], fill, stroke: ol, width: 1)
        }
    }

    static func tokenColor(_ t: PixelEmblem.Token, emblem e: PixelEmblem, pal: StylePalette) -> RGB? {
        switch t {
        case .clear: return nil
        case .accent: return pal.accent
        case .accentDark: return pal.accentDark
        case .outline: return pal.outline
        case .light: return pal.light
        case .mid: return pal.mid
        case .dark: return pal.dark
        case .glow: return pal.glow
        case .custom1: return RGB(hex: e.custom1) ?? RGB(255, 255, 255)
        case .custom2: return RGB(hex: e.custom2) ?? RGB(0, 0, 0)
        }
    }

    /// Public colour lookup for editors: what a token looks like on a given style + look.
    public static func emblemColor(_ t: PixelEmblem.Token, emblem: PixelEmblem, style: HullStyle, look: HullLook) -> RGB? {
        tokenColor(t, emblem: emblem, pal: StylePalette.of(style).applying(look))
    }

    static func drawPixelEmblem(_ e: PixelEmblem, at p: CGPoint, in c: CGContext, pal: StylePalette) {
        let n = PixelEmblem.gridSize, k = CGFloat(max(1, min(2, e.scale)))
        let x0 = (p.x - CGFloat(n) * k / 2).rounded(), y0 = (p.y - CGFloat(n) * k / 2).rounded()
        for y in 0..<n { for x in 0..<n {
            guard let col = tokenColor(e[x, y], emblem: e, pal: pal) else { continue }
            c.setFillColor(col.cg)
            c.fill(CGRect(x: x0 + CGFloat(x) * k, y: y0 + CGFloat(y) * k, width: k, height: k))
        } }
    }

    /// Turn a built-in emblem into an editable pixel emblem (accent fill + outline).
    public static func pixelEmblem(from builtIn: Emblem, style: HullStyle) -> PixelEmblem {
        var e = PixelEmblem()
        guard builtIn != .none, builtIn != .custom else { return e }
        let pal = StylePalette.of(style)
        let n = PixelEmblem.gridSize
        let cv = Canvas(w: n, h: n)
        cv.ctx.setShouldAntialias(false)
        drawEmblem(builtIn, at: CGPoint(x: Double(n) / 2, y: Double(n) / 2), size: CGFloat(n) - 1, in: cv.ctx, pal: pal)
        for y in 0..<n { for x in 0..<n {
            let i = (y * n + x) * 4
            guard cv.pixels[i + 3] >= 128 else { continue }
            let r = Int(cv.pixels[i]), g = Int(cv.pixels[i + 1]), b = Int(cv.pixels[i + 2])
            func d(_ c: RGB) -> Int { abs(r - Int(c.r)) + abs(g - Int(c.g)) + abs(b - Int(c.b)) }
            e[x, y] = d(pal.accent) <= d(pal.outline) ? .accent : .outline
        } }
        return e
    }

    static func drawText(_ text: String, at p: CGPoint, in c: CGContext, color: RGB, shadow: RGB, vertical: Bool) {
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, 9, nil)
        func line(_ col: RGB) -> CTLine {
            let attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font,
                                                         NSAttributedString.Key(kCTForegroundColorAttributeName as String): col.cg]
            return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        }
        let l = line(color)
        let w = CTLineGetTypographicBounds(l, nil, nil, nil)
        c.saveGState()
        c.translateBy(x: p.x, y: p.y)
        if vertical { c.rotate(by: -.pi / 2) }
        c.scaleBy(x: 1, y: -1)   // canvas is flipped; text must draw upright
        c.textPosition = CGPoint(x: -w / 2 + 1, y: -4)
        CTLineDraw(line(shadow), c)
        c.textPosition = CGPoint(x: -w / 2, y: -3)
        CTLineDraw(l, c)
        c.restoreGState()
    }

    /// Down-sample by k, posterise with a 4×4 Bayer dither, hard-threshold alpha, re-outline, up-sample nearest.
    static func pixelate(_ src: Canvas, k: Int, outline: RGB) -> Canvas {
        let W = src.w, H = src.h, w = W / k, h = H / k
        let sp = src.pixels
        var small = [UInt8](repeating: 0, count: w * h * 4)
        let bayer: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map { $0 / 16 - 0.5 }
        let levels = k == 1 ? 24.0 : 9.0
        let ditherAmount = k == 1 ? 0.0 : 0.9
        for y in 0..<h { for x in 0..<w {
            var r = 0.0, g = 0.0, b = 0.0, a = 0.0
            for yy in 0..<k { for xx in 0..<k {
                let i = ((y * k + yy) * W + (x * k + xx)) * 4
                r += Double(sp[i]); g += Double(sp[i + 1]); b += Double(sp[i + 2]); a += Double(sp[i + 3])
            } }
            let n = Double(k * k)
            guard a / n >= 128 else { continue }
            let t = bayer[(y % 4) * 4 + (x % 4)]
            func q(_ v: Double) -> UInt8 {
                let un = min(255, v / a * 255)          // un-premultiply (sum/sum)
                let s = (un / 255 * (levels - 1) + t * ditherAmount).rounded()
                return UInt8(max(0, min(255, s / (levels - 1) * 255)))
            }
            let o = (y * w + x) * 4
            small[o] = q(r); small[o + 1] = q(g); small[o + 2] = q(b); small[o + 3] = 255
        } }
        var outlined = small
        for y in 0..<h { for x in 0..<w where small[(y * w + x) * 4 + 3] == 255 {
            let edge = [(-1, 0), (1, 0), (0, -1), (0, 1)].contains { dx, dy in
                let nx = x + dx, ny = y + dy
                return nx < 0 || ny < 0 || nx >= w || ny >= h || small[(ny * w + nx) * 4 + 3] == 0
            }
            if edge { let o = (y * w + x) * 4; outlined[o] = outline.r; outlined[o + 1] = outline.g; outlined[o + 2] = outline.b }
        } }
        let out = Canvas(w: W, h: H)
        let dp = out.pixels
        for y in 0..<(h * k) { for x in 0..<(w * k) {
            let s = ((y / k) * w + (x / k)) * 4, d = (y * W + x) * 4
            dp[d] = outlined[s]; dp[d + 1] = outlined[s + 1]; dp[d + 2] = outlined[s + 2]; dp[d + 3] = outlined[s + 3]
        } }
        return out
    }
}
