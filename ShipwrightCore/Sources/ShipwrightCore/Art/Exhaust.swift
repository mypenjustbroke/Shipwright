import Foundation
import CoreGraphics

/// Engine exhaust: glowing nozzle throats and layered, flickering plumes.
/// `intensity` 0…1 comes from the Engines power level; `phase` animates the flicker.
public enum Exhaust {
    /// Engines power → intensity (level 1 ≈ 0.3, level 8 = 1).
    public static func intensity(enginesPower: Int) -> Double {
        0.3 + 0.7 * Double(max(1, min(8, enginesPower)) - 1) / 7
    }

    public static func intensity(for ship: Ship) -> Double {
        intensity(enginesPower: ship.systems.first { $0.kind == .engines }?.power ?? 2)
    }

    /// Glowing nozzle mouth: dim rim → glow → hot bright core, brighter with intensity.
    static func throat(_ r: CGRect, glow: RGB, outline: RGB?, lineWidth: CGFloat, intensity: Double, in c: CGContext) {
        let hot = glow.mix(RGB(255, 255, 240), 0.35 + 0.5 * intensity)
        c.fillEllipse(r, glow.mix(RGB(0, 0, 0), 0.35).cg, stroke: outline?.cg, width: lineWidth)
        c.fillEllipse(r.insetBy(dx: r.width * 0.16, dy: r.height * 0.12), glow.cg)
        c.fillEllipse(r.insetBy(dx: r.width * 0.3, dy: r.height * 0.28), hot.cg)
        if intensity > 0.55 {
            c.fillEllipse(r.insetBy(dx: r.width * 0.4, dy: r.height * 0.4), RGB(255, 255, 245).cg)
        }
    }

    /// A plume blowing left (backwards) from a nozzle at (x, y) with radius r.
    /// `length` is the base length in px (scaled by intensity); `phase` flickers it.
    public static func plume(at x: Double, _ y: Double, radius r: Double, length base: Double, intensity: Double,
                             phase: Int, glow: RGB, in c: CGContext) {
        guard base > 0 else { return }
        // flicker: a few incommensurate sines so it never visibly repeats on a short loop
        let p = Double(phase)
        let flicker = 0.85 + 0.09 * sin(p * 1.9 + x * 0.07) + 0.06 * sin(p * 3.7 + y * 0.11)
        let len = base * (0.55 + 0.75 * intensity) * flicker
        let width = r * (0.75 + 0.35 * intensity)
        let layers: [(scale: Double, w: Double, col: RGB)] = [
            (1.0, 1.0, glow.mix(RGB(0, 0, 0), 0.25)),
            (0.78, 0.72, glow),
            (0.52, 0.45, glow.mix(RGB(255, 255, 235), 0.55 + 0.35 * intensity)),
            (0.28, 0.22, RGB(255, 255, 248)),
        ]
        for (k, layer) in layers.enumerated() {
            if k == 3 && intensity < 0.5 { continue }
            let L = len * layer.scale, w = width * layer.w
            var top: [CGPoint] = [], bottom: [CGPoint] = []
            let steps = 8
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                // tapering body with a ragged, phase-dependent edge
                let wob = 1 + 0.18 * sin(t * 9 + p * 2.3 + Double(k)) * t
                let half = w * pow(1 - t, 0.7) * wob
                let px = x - L * t
                top.append(CGPoint(x: px, y: y - half))
                bottom.append(CGPoint(x: px, y: y + half * (1 + 0.1 * sin(p * 1.3 + t * 7))))
            }
            c.fillPolygon(top + bottom.reversed(), layer.col.cg)
        }
        // sparks/embers at the tail for high power
        if intensity > 0.6 {
            var rng = SeededRNG(seed: UInt64(bitPattern: Int64(phase &* 7919 &+ Int(x * 31 + y))))
            for _ in 0..<Int(2 + intensity * 4) {
                let sx = x - len * Double.random(in: 0.7...1.25, using: &rng)
                let sy = y + Double.random(in: -width...width, using: &rng) * 0.8
                c.setFillColor(glow.mix(RGB(255, 255, 255), 0.5).cg)
                c.fill(CGRect(x: sx.rounded(), y: sy.rounded(), width: 1, height: 1))
            }
        }
    }

    public static func baseLength(_ a: Amount) -> Double {
        switch a { case .none: return 0; case .light: return 30; case .heavy: return 54 }
    }
}
