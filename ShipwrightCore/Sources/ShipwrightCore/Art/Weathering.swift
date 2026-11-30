import Foundation

/// Smooth value noise + fBm, deterministic per seed.
struct Noise {
    let seed: UInt64
    private func hash(_ x: Int, _ y: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263)) ^ seed
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h & 0xFFFF) / 65535
    }
    private func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    /// Value noise in 0…1.
    func value(_ x: Double, _ y: Double) -> Double {
        let x0 = Int(floor(x)), y0 = Int(floor(y))
        let fx = smooth(x - Double(x0)), fy = smooth(y - Double(y0))
        let a = hash(x0, y0), b = hash(x0 + 1, y0), c = hash(x0, y0 + 1), d = hash(x0 + 1, y0 + 1)
        return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
    }

    /// Fractal Brownian motion, 0…1.
    func fbm(_ x: Double, _ y: Double, octaves: Int = 4) -> Double {
        var sum = 0.0, amp = 0.5, freq = 1.0, norm = 0.0
        for _ in 0..<octaves { sum += value(x * freq, y * freq) * amp; norm += amp; amp *= 0.5; freq *= 2 }
        return sum / norm
    }
}

private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t)
}

/// Gradual hull wear:
/// - broad grime that pools near edges and seams (soft ambient occlusion),
/// - long streaks trailing backwards (ships fly right, so dirt streams left),
/// - paint chipped back to bare metal along the most exposed bevels,
/// - soft rust blooms for rust-prone styles.
enum Weathering {
    static func apply(to canvas: Canvas, body: Mask, dist: [Float], outlineW: Float, origin: (Int, Int),
                      heavy: Bool, rust: Bool, pal: StylePalette, seed: UInt64) {
        let W = canvas.w, H = canvas.h
        let n = Noise(seed: seed), n2 = Noise(seed: seed &+ 0x9E37), n3 = Noise(seed: seed &+ 0x51F1)
        let strength = heavy ? 1.0 : 0.55
        let grime = pal.dark.mix(RGB(20, 16, 12), 0.55)
        let rustCol = RGB(132, 72, 34)
        let bare = pal.light.mix(RGB(235, 235, 230), 0.5)
        for y in 0..<H {
            for x in 0..<W {
                let d = Double(dist[y * W + x])
                guard d > Double(outlineW) + 0.5 else { continue }
                // ship-anchored coordinates so the pattern doesn't swim when the canvas grows
                let gx = Double(x + origin.0), gy = Double(y + origin.1)

                // 1) broad grime, heavier near the hull edge
                let broad = n.fbm(gx / 46, gy / 46)
                let edge = exp(-(d - Double(outlineW)) / 9)                 // 1 at the edge → 0 inside
                var amt = smoothstep(0.45, 0.8, broad) * 0.32 + edge * smoothstep(0.3, 0.75, n.fbm(gx / 18, gy / 18)) * 0.38

                // 2) streaks: stretched along x, fading towards the bow
                let streak = n2.fbm(gx / 140, gy / 5.5, octaves: 3)
                amt += smoothstep(0.58, 0.88, streak) * 0.2 * (0.4 + broad)

                amt = min(1, amt * strength)
                if amt > 0.02 {
                    if rust && smoothstep(0.55, 0.75, n3.fbm(gx / 30, gy / 30)) > 0.3 {
                        canvas.blend(x, y, rustCol, amt * 0.9)
                    } else {
                        canvas.blend(x, y, grime, amt * 0.75)
                    }
                }

                // 3) chipped paint along the outer bevel
                if d < Double(outlineW) + 4.5 {
                    let chip = n3.value(gx / 2.5, gy / 2.5) * n.fbm(gx / 25, gy / 25)
                    if chip > (heavy ? 0.46 : 0.56) { canvas.blend(x, y, bare, heavy ? 0.5 : 0.35) }
                }
            }
        }
    }
}
