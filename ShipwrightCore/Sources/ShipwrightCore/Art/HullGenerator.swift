import Foundation
import CoreGraphics

struct StylePalette {
    var light: RGB, mid: RGB, dark: RGB, outline: RGB
    var accent: RGB, accentDark: RGB, glow: RGB, glass: RGB
    enum Pattern { case solid, dashed, chevron, segmented }
    var pattern: Pattern
    var margin: Int        // body margin around rooms (px)
    var seamSpacing: Int   // panel seam spacing (px)

    static func of(_ s: HullStyle) -> StylePalette {
        switch s {
        case .federation:
            return StylePalette(light: RGB(218, 216, 206), mid: RGB(178, 176, 166), dark: RGB(122, 120, 112),
                                outline: RGB(30, 30, 32), accent: RGB(214, 112, 72), accentDark: RGB(150, 70, 44),
                                glow: RGB(255, 186, 96), glass: RGB(40, 64, 84), pattern: .solid, margin: 16, seamSpacing: 70)
        case .engi:
            return StylePalette(light: RGB(198, 212, 216), mid: RGB(150, 166, 172), dark: RGB(96, 110, 118),
                                outline: RGB(22, 28, 34), accent: RGB(40, 190, 170), accentDark: RGB(24, 120, 110),
                                glow: RGB(96, 230, 255), glass: RGB(28, 60, 80), pattern: .dashed, margin: 14, seamSpacing: 35)
        case .zoltan:
            return StylePalette(light: RGB(228, 218, 172), mid: RGB(192, 178, 122), dark: RGB(132, 120, 80),
                                outline: RGB(42, 36, 22), accent: RGB(126, 228, 96), accentDark: RGB(70, 150, 50),
                                glow: RGB(160, 255, 130), glass: RGB(50, 80, 40), pattern: .chevron, margin: 18, seamSpacing: 52)
        case .rebel:
            return StylePalette(light: RGB(152, 142, 140), mid: RGB(112, 102, 100), dark: RGB(72, 64, 62),
                                outline: RGB(18, 14, 14), accent: RGB(204, 44, 40), accentDark: RGB(130, 24, 22),
                                glow: RGB(255, 96, 60), glass: RGB(60, 30, 30), pattern: .segmented, margin: 15, seamSpacing: 44)
        }
    }
}

public struct HullArt {
    public var image: CGImage
    /// Hull image top-left, in room-grid pixel space.
    public var x: Int, y: Int
}

/// Builds hull art that wraps the ship's room layout, from the fixed parts kit.
public enum HullGenerator {
    public static func generate(_ ship: Ship) -> HullArt? {
        guard case .generated(let params) = ship.art, let gb = ship.gridBounds else { return nil }
        let pal = StylePalette.of(params.style)
        let T = tileSize
        let padL = 170, padR = 190, padT = 120, padB = 120
        let gx0 = gb.minX * T, gy0 = gb.minY * T
        let W = (gb.maxX - gb.minX) * T + padL + padR
        let H = (gb.maxY - gb.minY) * T + padT + padB
        // canvas pixel = grid pixel - origin
        let ox = gx0 - padL, oy = gy0 - padT
        func cx(_ gx: Int) -> Int { gx - ox }
        func cy(_ gy: Int) -> Int { gy - oy }

        // ---- body silhouette: rooms + margin, smoothed
        var raw = Mask(w: W, h: H)
        let m = pal.margin
        for r in ship.rooms {
            raw.fillRect(cx(r.x * T) - m, cy(r.y * T) - m, cx((r.x + r.w) * T) + m, cy((r.y + r.h) * T) + m)
        }
        let field = raw.blurred(6)
        let body = field.thresholded(110)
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
        let ol = pal.outline.cg
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

        // ---- fins (behind body)
        let finX = backX + bodyLen * 0.12
        let finExtent = columnExtent(Int(finX + bodyLen * 0.12)) ?? (bb.minY, bb.maxY)
        let topY = Double(finExtent.top) + 4, botY = Double(finExtent.bottom) - 4
        let finLen = min(bodyLen * 0.34, 190)
        for side in [-1.0, 1.0] {
            let edge = side < 0 ? topY : botY
            func fy(_ d: Double) -> Double { edge + side * d }   // d > 0 = outward
            var pts: [CGPoint]
            switch params.fins {
            case 0: // swept
                pts = [P(finX, fy(-8)), P(finX + finLen, fy(-8)), P(finX + finLen * 0.45, fy(52)), P(finX + finLen * 0.18, fy(52)), P(finX - 6, fy(20))]
            case 1: // stubby wings
                pts = [P(finX, fy(-8)), P(finX + finLen * 0.9, fy(-8)), P(finX + finLen * 0.8, fy(30)), P(finX + finLen * 0.1, fy(34))]
            default: // forward-swept
                pts = [P(finX, fy(-8)), P(finX + finLen * 0.85, fy(-8)), P(finX + finLen * 1.05, fy(46)), P(finX + finLen * 0.78, fy(50)), P(finX + 10, fy(14))]
            }
            c.fillPolygon(pts, pal.dark.cg, stroke: ol)
            // accent edge on the fin
            let a = pts[2], b = pts[3]
            c.strokeLine([P(a.x, a.y - side * 4), P(b.x, b.y - side * 4)], pal.accent.cg, width: 3)
        }

        // ---- tail / engines (behind body)
        let tx = backX + 16
        switch params.tail {
        case 0: // triple nozzles
            let r = CGRect(x: tx - 58, y: backCY - backHH * 0.95, width: 74, height: backHH * 1.9)
            c.fillRounded(r, radius: 8, pal.dark.cg, stroke: ol)
            for k in 0..<3 {
                let ny = backCY + (Double(k) - 1) * backHH * 0.6
                let rr = min(14, backHH * 0.26)
                c.fillEllipse(CGRect(x: tx - 74, y: ny - rr * 1.6, width: 18, height: rr * 3.2), pal.glow.cg(alpha: 0.35))
                c.fillEllipse(CGRect(x: tx - 66, y: ny - rr, width: 22, height: rr * 2), pal.dark.mix(.init(0, 0, 0), 0.3).cg, stroke: ol)
                c.fillEllipse(CGRect(x: tx - 63, y: ny - rr * 0.6, width: 10, height: rr * 1.2), pal.glow.cg)
            }
        case 1: // twin nacelles
            for side in [-1.0, 1.0] {
                let ny = backCY + side * backHH * 0.85
                let r = CGRect(x: tx - 80, y: ny - 16, width: 150, height: 32)
                c.fillRounded(r, radius: 14, pal.mid.cg, stroke: ol)
                c.strokeLine([P(tx - 40, ny - 9), P(tx + 50, ny - 9)], pal.light.cg, width: 2)
                c.fillEllipse(CGRect(x: tx - 92, y: ny - 12, width: 16, height: 24), pal.glow.cg(alpha: 0.4))
                c.fillEllipse(CGRect(x: tx - 86, y: ny - 9, width: 10, height: 18), pal.glow.cg, stroke: ol)
            }
        default: // ring drive
            let ry = max(30, backHH * 1.05)
            let r = CGRect(x: tx - 62, y: backCY - ry, width: 50, height: ry * 2)
            c.fillEllipse(r.insetBy(dx: -6, dy: -6), pal.glow.cg(alpha: 0.25))
            c.fillEllipse(r, pal.dark.cg, stroke: ol, width: 2)
            c.fillEllipse(r.insetBy(dx: 10, dy: 12), pal.glow.cg, stroke: ol, width: 2)
            c.fillRounded(CGRect(x: tx - 40, y: backCY - 10, width: 60, height: 20), radius: 4, pal.mid.cg, stroke: ol)
        }

        // ---- nose (behind body edge, overlapping it)
        let nx = frontX - 14
        switch params.nose {
        case 0: // spike
            let len = frontHH * 1.4 + 34
            c.fillPolygon([P(nx, frontCY - frontHH * 0.85), P(nx + len, frontCY), P(nx, frontCY + frontHH * 0.85)], pal.mid.cg, stroke: ol)
            c.strokeLine([P(nx + 10, frontCY - frontHH * 0.55), P(nx + len - 8, frontCY)], pal.accent.cg, width: 2)
        case 1: // blunt armoured prow
            let len = frontHH * 0.9 + 22
            c.fillPolygon([P(nx, frontCY - frontHH * 0.95), P(nx + len * 0.6, frontCY - frontHH * 0.75),
                           P(nx + len, frontCY - frontHH * 0.3), P(nx + len, frontCY + frontHH * 0.3),
                           P(nx + len * 0.6, frontCY + frontHH * 0.75), P(nx, frontCY + frontHH * 0.95)], pal.mid.cg, stroke: ol)
            c.strokeLine([P(nx + len * 0.6, frontCY - frontHH * 0.75), P(nx + len * 0.6, frontCY + frontHH * 0.75)], pal.dark.cg, width: 2)
        default: // split mandibles
            let len = frontHH * 1.2 + 40
            for side in [-1.0, 1.0] {
                c.fillPolygon([P(nx, frontCY + side * frontHH), P(nx + len, frontCY + side * frontHH * 0.5),
                               P(nx + len * 0.85, frontCY + side * frontHH * 0.2), P(nx, frontCY + side * frontHH * 0.15)],
                              pal.mid.cg, stroke: ol)
            }
            c.fillEllipse(CGRect(x: nx + len * 0.3, y: frontCY - 9, width: 18, height: 18), pal.glow.cg(alpha: 0.8), stroke: ol)
        }

        // ---- body fill, shading, bevel, accents
        let parts = canvas.alphaMask().thresholded(1)
        canvas.clip(to: body)
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [pal.light.cg, pal.mid.cg, pal.dark.cg] as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(grad, start: P(0, Double(bb.minY)), end: P(0, Double(bb.maxY)), options: [])
        canvas.unclip()

        let dist = body.insideDistance()
        let band = Double(m) - 3   // keep accents in the visible margin around rooms
        for y in 0..<H {
            for x in 0..<W {
                let d = dist[y * W + x]
                guard d > 0 else { continue }
                if d < 2.2 { canvas.set(x, y, pal.outline); continue }
                if d < 5 {
                    let up = !body.on(x, y - 6), down = !body.on(x, y + 6)
                    let col = up ? pal.light.mix(RGB(255, 255, 255), 0.25) : down ? pal.dark.mix(RGB(0, 0, 0), 0.2) : pal.mid
                    canvas.set(x, y, col); continue
                }
                if Double(d) > band - 4, Double(d) < band - 1 {
                    let on: Bool
                    switch pal.pattern {
                    case .solid: on = true
                    case .dashed: on = (x / 14) % 2 == 0
                    case .chevron: on = ((x + (y % 12)) / 10) % 3 != 0
                    case .segmented: on = (x / 40) % 3 != 2
                    }
                    if on { canvas.set(x, y, pal.accent) }
                } else if d >= 5, Double(d) < band - 4, (x + ox) % pal.seamSpacing == 0 {
                    canvas.set(x, y, pal.dark)
                }
            }
        }
        // outline just outside the body where it isn't covered by parts
        for y in 0..<H { for x in 0..<W where !body.on(x, y) && field.at(x, y) >= 70 && !parts.on(x, y) {
            canvas.set(x, y, pal.outline)
        } }

        // ---- cockpit canopy on the nose
        if params.nose != 2 {   // the mandible nose has its own sensor dish
            let cpx = frontX + 16
            c.fillPolygon([P(cpx - 22, frontCY - 10), P(cpx + 2, frontCY - 6), P(cpx + 10, frontCY),
                           P(cpx + 2, frontCY + 6), P(cpx - 22, frontCY + 10)], pal.glass.cg, stroke: ol, width: 1.5)
            c.strokeLine([P(cpx - 18, frontCY - 6), P(cpx, frontCY - 3)], pal.light.cg(alpha: 0.8), width: 1.5)
        }

        // ---- weapon pods at mounts
        for mnt in ship.mounts {
            let mx = Double(cx(mnt.x)), my = Double(cy(mnt.y))
            switch params.pods {
            case 0:
                c.fillRounded(CGRect(x: mx - 22, y: my - 8, width: 40, height: 16), radius: 4, pal.dark.cg, stroke: ol)
                c.strokeLine([P(mx - 16, my), P(mx + 12, my)], pal.accentDark.cg, width: 2)
            default:
                // pylon toward the body centre line
                let toward = my < Double(bb.minY + bb.maxY) / 2 ? 1.0 : -1.0
                c.strokeLine([P(mx - 4, my), P(mx - 4, my + toward * 22)], pal.dark.cg, width: 6)
                c.strokeLine([P(mx - 4, my), P(mx - 4, my + toward * 22)], ol, width: 1)
                c.fillRounded(CGRect(x: mx - 26, y: my - 9, width: 46, height: 18), radius: 9, pal.mid.cg, stroke: ol)
                c.strokeLine([P(mx - 18, my - 3), P(mx + 10, my - 3)], pal.light.cg, width: 2)
            }
        }

        // ---- crop to content
        let alpha = canvas.alphaMask().thresholded(1)
        guard let ab = alpha.bbox else { return nil }
        let pad = 4
        let x0 = max(0, ab.minX - pad), y0 = max(0, ab.minY - pad)
        let x1 = min(W, ab.maxX + pad + 1), y1 = min(H, ab.maxY + pad + 1)
        let img = canvas.cropped(x0, y0, x1 - x0, y1 - y0)
        return HullArt(image: img, x: x0 + ox, y: y0 + oy)
    }
}
