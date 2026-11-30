import Foundation
import CoreGraphics

/// Hull-surface detail that reflects what's inside: each room gets its own bevelled deck plate,
/// rooms with a starting system get that system's hardware, and empty rooms get a junction hub
/// with conduits running out through the doorways to their neighbours.
enum RoomDetail {
    typealias Painter = HullGenerator.Painter

    static func draw(ship: Ship, origin: (Int, Int), paint: Painter) {
        let T = Double(tileSize)
        let (ox, oy) = (Double(origin.0), Double(origin.1))
        func rect(_ r: Room) -> CGRect { CGRect(x: Double(r.x) * T - ox, y: Double(r.y) * T - oy, width: Double(r.w) * T, height: Double(r.h) * T) }
        let started = Dictionary(ship.systems.filter(\.start).map { ($0.roomID, $0.kind) }, uniquingKeysWith: { a, _ in a })
        let pal = paint.pal

        // 1) deck plates with bevels and seams, tone varies a little per room
        func tone(_ i: Int) -> RGB { i % 3 == 0 ? pal.mid : (i % 3 == 1 ? pal.mid.mix(pal.light, 0.15) : pal.mid.mix(pal.dark, 0.12)) }
        for (i, r) in ship.rooms.enumerated() {       // fills first (grown; the curved deck clip shapes them)
            paint.c.setFillColor(tone(i).cg); paint.c.fill(rect(r).insetBy(dx: -8, dy: -8))
        }
        for (i, r) in ship.rooms.enumerated() {       // then seams + rivets, so no plate covers another's seam
            plate(rect(r).insetBy(dx: 1, dy: 1), tone(i), paint)
        }

        // 2) conduits from empty rooms to their neighbours (drawn under the hardware)
        let empty = Set(ship.rooms.indices.filter { started[ship.rooms[$0].id] == nil })
        for d in ship.doors {
            guard case let (a?, b?) = ship.doorRooms(d), a != b, empty.contains(a) || empty.contains(b) else { continue }
            let ca = center(rect(ship.rooms[a])), cb = center(rect(ship.rooms[b]))
            let dp = d.vertical ? CGPoint(x: Double(d.x) * T - ox, y: (Double(d.y) + 0.5) * T - oy)
                                : CGPoint(x: (Double(d.x) + 0.5) * T - ox, y: Double(d.y) * T - oy)
            pipe([ca, d.vertical ? CGPoint(x: ca.x, y: dp.y) : CGPoint(x: dp.x, y: ca.y), dp,
                  d.vertical ? CGPoint(x: cb.x, y: dp.y) : CGPoint(x: dp.x, y: cb.y), cb], paint)
        }

        // 3) system hardware, or a junction hub for empty rooms
        for (i, r) in ship.rooms.enumerated() {
            let rr = rect(r)
            if let k = started[r.id] { system(k, in: rr, paint) } else { hub(at: center(rr), paint); _ = i }
        }
    }

    // MARK: building blocks

    static func center(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    /// A 1-px bevel that follows the deck's curved outline: lit on top/left edges, shadowed bottom/right.
    static func bevel(_ deck: Mask, canvas: Canvas, pal: StylePalette) {
        let W = deck.w, H = deck.h
        let lit = pal.light.mix(RGB(255, 255, 255), 0.25), shade = pal.dark.mix(RGB(0, 0, 0), 0.25), line = pal.outline
        for y in 0..<H { for x in 0..<W where deck.on(x, y) {
            let up = !deck.on(x, y - 1), down = !deck.on(x, y + 1), left = !deck.on(x - 1, y), right = !deck.on(x + 1, y)
            guard up || down || left || right else { continue }
            canvas.set(x, y, line)                                   // crisp outline around the deck
            if up || left { canvas.set(x + (left ? 1 : 0), y + (up ? 1 : 0), lit) }
            if down || right { canvas.set(x - (right ? 1 : 0), y - (down ? 1 : 0), shade) }
        } }
    }

    static func plate(_ r: CGRect, _ base: RGB, _ p: Painter) {
        let c = p.c
        // seams only on interior room boundaries (light/dark pair); the deck clip hides the outer ones
        c.setFillColor(base.mix(RGB(255, 255, 255), 0.22).cg)
        c.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 1)); c.fill(CGRect(x: r.minX, y: r.minY, width: 1, height: r.height))
        c.setFillColor(base.mix(RGB(0, 0, 0), 0.28).cg)
        c.fill(CGRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1)); c.fill(CGRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height))
        // tile seams inside big plates, plus corner rivets
        var x = r.minX + 35
        while x < r.maxX - 4 { p.seam(CGPoint(x: x, y: r.minY + 2), CGPoint(x: x, y: r.maxY - 2), base: base); x += 35 }
        for q in [CGPoint(x: r.minX + 3, y: r.minY + 3), CGPoint(x: r.maxX - 4, y: r.minY + 3),
                  CGPoint(x: r.minX + 3, y: r.maxY - 4), CGPoint(x: r.maxX - 4, y: r.maxY - 4)] {
            c.setFillColor(base.mix(RGB(0, 0, 0), 0.45).cg); c.fill(CGRect(x: q.x, y: q.y, width: 1, height: 1))
        }
    }

    static func pipe(_ pts: [CGPoint], _ p: Painter) {
        let c = p.c, pal = p.pal
        c.strokeLine(pts, pal.outline.cg, width: 6)
        c.strokeLine(pts, pal.dark.cg, width: 4)
        c.strokeLine(pts.map { CGPoint(x: $0.x, y: $0.y - 1) }, pal.mid.mix(pal.light, 0.4).cg, width: 1)
        // elbow joints only where the pipe actually turns
        for i in 1..<max(1, pts.count - 1) {
            let a = pts[i - 1], q = pts[i], b = pts[i + 1]
            let turns = (abs(a.x - q.x) < 0.5) != (abs(q.x - b.x) < 0.5)
            if turns && hypot(a.x - q.x, a.y - q.y) > 1 && hypot(b.x - q.x, b.y - q.y) > 1 {
                p.shaded(CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8), radius: 1, base: pal.dark)
            }
        }
    }

    static func hub(at q: CGPoint, _ p: Painter) {
        let r = CGRect(x: q.x - 8, y: q.y - 8, width: 16, height: 16)
        p.shaded(r, radius: 2, base: p.pal.dark)
        p.c.setFillColor(p.pal.dark.mix(RGB(0, 0, 0), 0.5).cg)
        p.c.fill(CGRect(x: r.minX + 4, y: r.midY - 1, width: 8, height: 2))
        p.light(CGPoint(x: r.maxX - 4, y: r.minY + 4), p.pal.glow, size: 1)
    }

    /// Repeat a module across a long room so custom sizes stay detailed.
    static func modules(_ r: CGRect, size: Double) -> [CGRect] {
        let n = max(1, Int((max(r.width, r.height)) / max(size, 35)))
        let horizontal = r.width >= r.height
        return (0..<n).map { k in
            horizontal ? CGRect(x: r.minX + r.width * Double(k) / Double(n), y: r.minY, width: r.width / Double(n), height: r.height)
                       : CGRect(x: r.minX, y: r.minY + r.height * Double(k) / Double(n), width: r.width, height: r.height / Double(n))
        }
    }

    // MARK: per-system hardware

    static func system(_ k: SystemKind, in room: CGRect, _ p: Painter) {
        let c = p.c, pal = p.pal
        let r = room.insetBy(dx: 5, dy: 5)
        let dark = pal.dark, mid = pal.mid, glow = pal.glow
        switch k {
        case .pilot:   // cockpit window band
            let w = CGRect(x: r.midX - min(10, r.width * 0.3), y: r.minY + 2, width: min(20, r.width * 0.6), height: r.height - 4)
            p.shaded(w, radius: 4, base: dark)
            c.fillRounded(w.insetBy(dx: 3, dy: 3), radius: 2, pal.glass.cg)
            c.setFillColor(pal.light.cg); c.fill(CGRect(x: w.minX + 4, y: w.minY + 4, width: 2, height: w.height * 0.35))
        case .shields: // emitter dome with glowing ring
            for m in modules(r, size: 70) {
                let d = min(m.width, m.height) * 0.8
                let e = CGRect(x: m.midX - d / 2, y: m.midY - d / 2, width: d, height: d)
                c.fillEllipse(e.insetBy(dx: -2, dy: -2), glow.mix(dark, 0.5).cg)
                p.shaded(CGPath(ellipseIn: e, transform: nil), base: mid)
                c.fillEllipse(e.insetBy(dx: d * 0.3, dy: d * 0.3), glow.mix(RGB(150, 220, 255), 0.5).cg, stroke: pal.outline.cg, width: 1)
            }
        case .engines: // heat-vent grille + ducts toward the stern
            for m in modules(r, size: 70) {
                let g = m.insetBy(dx: 3, dy: m.height * 0.2)
                p.shaded(g, radius: 2, base: dark)
                var y = g.minY + 3
                while y < g.maxY - 2 { c.setFillColor(dark.mix(RGB(0, 0, 0), 0.5).cg); c.fill(CGRect(x: g.minX + 3, y: y, width: g.width - 6, height: 1)); y += 3 }
                c.setFillColor(glow.mix(dark, 0.55).cg); c.fill(CGRect(x: g.minX + 3, y: g.midY, width: g.width - 6, height: 1))
            }
        case .weapons: // turret ring hatch + ammo feeds
            for m in modules(r, size: 70) {
                let d = min(m.width, m.height) * 0.75
                let e = CGRect(x: m.midX - d / 2, y: m.midY - d / 2, width: d, height: d)
                p.shaded(CGPath(ellipseIn: e, transform: nil), base: dark)
                c.fillEllipse(e.insetBy(dx: d * 0.22, dy: d * 0.22), mid.cg, stroke: pal.outline.cg, width: 1)
                c.strokeLine([CGPoint(x: e.midX, y: e.minY + 3), CGPoint(x: e.midX, y: e.maxY - 3)], pal.outline.cg, width: 1)
                c.strokeLine([CGPoint(x: e.minX + 3, y: e.midY), CGPoint(x: e.maxX - 3, y: e.midY)], pal.outline.cg, width: 1)
                c.strokeLine([CGPoint(x: m.minX + 2, y: m.maxY - 4), CGPoint(x: m.maxX - 2, y: m.maxY - 4)], pal.accentDark.cg, width: 2)
            }
        case .oxygen:  // pressure tanks
            for m in modules(r, size: 35) {
                let t = CGRect(x: m.midX - min(9, m.width * 0.35), y: m.minY + 2, width: min(18, m.width * 0.7), height: m.height - 4)
                p.shaded(t, radius: min(t.width, t.height) / 2, base: mid.mix(RGB(120, 170, 210), 0.25))
                c.setFillColor(dark.cg); c.fill(CGRect(x: t.minX + 2, y: t.midY - 1, width: t.width - 4, height: 2))
            }
        case .medbay:  // hatch with a cross
            let h = r.insetBy(dx: r.width * 0.2, dy: r.height * 0.2)
            p.shaded(h, radius: 3, base: mid)
            let s = min(h.width, h.height) * 0.5
            c.setFillColor(RGB(200, 60, 60).cg)
            c.fill(CGRect(x: h.midX - s / 2, y: h.midY - s / 6, width: s, height: s / 3))
            c.fill(CGRect(x: h.midX - s / 6, y: h.midY - s / 2, width: s / 3, height: s))
        case .clonebay: // vat
            let v = r.insetBy(dx: r.width * 0.25, dy: r.height * 0.1)
            p.shaded(v, radius: v.width / 2, base: dark)
            c.fillRounded(v.insetBy(dx: 3, dy: 4), radius: v.width / 2 - 3, RGB(110, 200, 140).cg)
        case .sensors: // signal dish: mount, parabolic bowl with rings, feed-horn struts, receiver
            let d = min(r.width, r.height) * 0.92
            let e = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
            // mount plate under the dish
            p.shaded(CGRect(x: e.midX - d * 0.18, y: e.maxY - d * 0.22, width: d * 0.36, height: d * 0.22), radius: 2, base: dark)
            // bowl: lit rim, darker inner bowl, concentric rings
            p.shaded(CGPath(ellipseIn: e, transform: nil), base: pal.light.mix(mid, 0.4))
            c.fillEllipse(e.insetBy(dx: d * 0.08, dy: d * 0.08), mid.cg)
            c.fillEllipse(e.insetBy(dx: d * 0.08, dy: d * 0.08).offsetBy(dx: d * 0.04, dy: d * 0.04), mid.mix(dark, 0.35).cg)
            for k in [0.2, 0.32] {
                c.setStrokeColor(dark.mix(RGB(0, 0, 0), 0.2).cg); c.setLineWidth(1)
                c.strokeEllipse(in: e.insetBy(dx: d * k, dy: d * k))
            }
            // three feed-horn struts converging on the receiver at the focus
            let f = CGPoint(x: e.midX - d * 0.05, y: e.midY - d * 0.05)
            for a in [-0.5 * .pi, 0.17 * .pi, 0.83 * .pi] {
                let rim = CGPoint(x: e.midX + cos(a) * d * 0.42, y: e.midY + sin(a) * d * 0.42)
                c.strokeLine([rim, f], pal.outline.cg, width: 1)
            }
            p.shaded(CGRect(x: f.x - 3, y: f.y - 3, width: 6, height: 6), radius: 1, base: dark)
            p.light(CGPoint(x: f.x, y: f.y), glow, size: 1)
        case .doors:   // access hatches
            for m in modules(r, size: 35) {
                let h = m.insetBy(dx: 4, dy: 4)
                p.shaded(h, radius: 2, base: mid)
                c.setFillColor(dark.cg); c.fill(CGRect(x: h.midX, y: h.minY + 2, width: 1, height: h.height - 4))
                c.setFillColor(pal.accent.cg); c.fill(CGRect(x: h.minX + 2, y: h.minY + 2, width: 2, height: 2))
            }
        case .cloaking: // emitter vanes
            var x = r.minX + 4
            while x < r.maxX - 4 {
                c.fillRounded(CGRect(x: x, y: r.minY + 3, width: 3, height: r.height - 6), radius: 1, dark.cg, stroke: pal.outline.cg, width: 1)
                c.setFillColor(RGB(160, 200, 255).cg); c.fill(CGRect(x: x + 1, y: r.minY + 6, width: 1, height: r.height - 12))
                x += 7
            }
        case .drones:  // launch bay doors with hazard stripes
            for m in modules(r, size: 70) {
                let b = m.insetBy(dx: 3, dy: 3)
                p.shaded(b, radius: 2, base: dark)
                c.saveGState(); c.clip(to: b.insetBy(dx: 2, dy: 2))
                var x = b.minX - b.height
                while x < b.maxX { c.strokeLine([CGPoint(x: x, y: b.maxY), CGPoint(x: x + b.height, y: b.minY)], RGB(210, 180, 40).cg, width: 2); x += 7 }
                c.restoreGState()
                c.fillRounded(b.insetBy(dx: 6, dy: 6), radius: 1, dark.mix(RGB(0, 0, 0), 0.3).cg)
                c.setFillColor(pal.outline.cg); c.fill(CGRect(x: b.midX, y: b.minY + 6, width: 1, height: b.height - 12))
            }
        case .teleporter: // pad hatch
            for m in modules(r, size: 35) {
                let d = min(m.width, m.height) * 0.7
                let e = CGRect(x: m.midX - d / 2, y: m.midY - d / 2, width: d, height: d)
                p.shaded(CGPath(ellipseIn: e, transform: nil), base: dark)
                c.fillEllipse(e.insetBy(dx: d * 0.3, dy: d * 0.3), glow.mix(RGB(255, 120, 255), 0.4).cg)
            }
        case .battery: // cell banks
            for m in modules(r, size: 35) {
                for k in 0..<2 {
                    let cell = CGRect(x: m.minX + 4 + Double(k) * (m.width - 8) / 2, y: m.minY + 4, width: (m.width - 8) / 2 - 2, height: m.height - 8)
                    p.shaded(cell, radius: 2, base: dark)
                    c.setFillColor(RGB(255, 210, 60).cg); c.fill(CGRect(x: cell.midX - 1, y: cell.minY + 3, width: 2, height: cell.height * 0.5))
                }
            }
        case .mind:    // crystal antenna array
            for m in modules(r, size: 35) {
                let base = CGRect(x: m.midX - 7, y: m.maxY - 10, width: 14, height: 6)
                p.shaded(base, radius: 1, base: dark)
                c.fillPolygon([CGPoint(x: m.midX, y: m.minY + 3), CGPoint(x: m.midX + 5, y: base.minY), CGPoint(x: m.midX - 5, y: base.minY)],
                              RGB(200, 120, 230).cg, stroke: pal.outline.cg, width: 1)
            }
        case .hacking: // hex emitter
            let rr = min(r.width, r.height) * 0.38
            let pts = (0..<6).map { k -> CGPoint in
                let a = Double(k) * .pi / 3
                return CGPoint(x: r.midX + rr * cos(a), y: r.midY + rr * sin(a))
            }
            p.shaded(pts, base: dark)
            c.fillEllipse(CGRect(x: r.midX - rr * 0.35, y: r.midY - rr * 0.35, width: rr * 0.7, height: rr * 0.7), RGB(120, 255, 160).cg)
        case .artillery: // barrel housing
            let h = r.insetBy(dx: 2, dy: r.height * 0.25)
            p.shaded(h, radius: 4, base: dark)
            c.fillRounded(CGRect(x: h.minX + 4, y: h.midY - 3, width: h.width - 8, height: 6), radius: 3, mid.cg, stroke: pal.outline.cg, width: 1)
        }
    }
}
