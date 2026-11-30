import Foundation
import CoreGraphics

public enum BreakStyle: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case shattered, torn, structural, radial, zigzag
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .shattered: return "Shattered"
        case .torn: return "Torn"
        case .structural: return "Structural"
        case .radial: return "Radial blast"
        case .zigzag: return "Zigzag (classic)"
        }
    }
    public var blurb: String {
        switch self {
        case .shattered: return "Irregular chunks with organic edges."
        case .torn: return "Long ragged rips across the hull."
        case .structural: return "Breaks along room boundaries — the ship's seams."
        case .radial: return "Wedges bursting out from a blast point."
        case .zigzag: return "Straight slices with saw-tooth edges."
        }
    }
}

/// How the ship breaks apart (the six gib images + their motion).
public struct WreckSettings: Codable, Hashable, Sendable {
    public var style: BreakStyle = .shattered
    public var jaggedness: Double = 0.6      // 0 smooth … 1 very ragged
    public var scorch = true
    public var debris = true                 // pipes + wires hanging across breaks
    public var seed = 1
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WreckSettings()
        style = try c.decodeIfPresent(BreakStyle.self, forKey: .style) ?? d.style
        jaggedness = try c.decodeIfPresent(Double.self, forKey: .jaggedness) ?? d.jaggedness
        scorch = try c.decodeIfPresent(Bool.self, forKey: .scorch) ?? d.scorch
        debris = try c.decodeIfPresent(Bool.self, forKey: .debris) ?? d.debris
        seed = try c.decodeIfPresent(Int.self, forKey: .seed) ?? d.seed
    }
}

/// Splits a hull into six wreckage pieces with messy, believable breaks.
public enum Wreckage {
    static let pieces = 6

    /// - Parameters:
    ///   - seams: x positions (hull-image px) of structural seams, for `.structural`.
    public static func gibs(_ hull: CGImage, settings s: WreckSettings, seams: [Int] = []) -> [GibPiece] {
        let src = Canvas(image: hull)
        let W = src.w, H = src.h
        var rng = SeededRNG(seed: UInt64(truncatingIfNeeded: s.seed &* 2_654_435_761 &+ 97))
        let noise = Noise(seed: UInt64(truncatingIfNeeded: s.seed &+ 4242))
        let jag = max(0, min(1, s.jaggedness))

        // opaque hull pixels and their centre
        var solid = [Bool](repeating: false, count: W * H)
        var sx = 0.0, sy = 0.0, n = 0.0
        for y in 0..<H { for x in 0..<W where src.alpha(x, y) > 40 { solid[y * W + x] = true; sx += Double(x); sy += Double(y); n += 1 } }
        guard n > 0 else { return [] }
        let cx = sx / n, cy = sy / n

        // ---- 1) label every hull pixel with a piece 0…5
        var label = [Int8](repeating: -1, count: W * H)
        func wobble(_ x: Double, _ y: Double, _ scale: Double) -> Double {
            (noise.fbm(x / scale, y / scale) - 0.5) * 2
        }
        switch s.style {
        case .shattered:
            // seeds spread along the ship, with random height; noisy Voronoi boundaries
            var seeds: [(Double, Double)] = []
            for k in 0..<pieces {
                let fx = (Double(k) + Double.random(in: 0.2...0.8, using: &rng)) / Double(pieces)
                seeds.append((fx * Double(W), Double.random(in: 0.25...0.75, using: &rng) * Double(H)))
            }
            for y in 0..<H { for x in 0..<W where solid[y * W + x] {
                let wx = Double(x) + wobble(Double(x), Double(y), 22) * 26 * jag
                let wy = Double(y) + wobble(Double(y) + 91, Double(x), 22) * 26 * jag
                var best = 0, bd = Double.infinity
                for (i, sd) in seeds.enumerated() {
                    let d = (wx - sd.0) * (wx - sd.0) + (wy - sd.1) * (wy - sd.1) * 1.6
                    if d < bd { bd = d; best = i }
                }
                label[y * W + x] = Int8(best)
            } }
        case .torn, .zigzag, .structural:
            var cuts: [Double]
            if s.style == .structural, seams.count >= pieces - 1 {
                // pick the seams closest to even spacing
                let sorted = seams.sorted()
                cuts = (1..<pieces).map { k in
                    let want = Double(k) * Double(W) / Double(pieces)
                    return Double(sorted.min { abs(Double($0) - want) < abs(Double($1) - want) }!)
                }
                cuts = Array(Set(cuts)).sorted()
                while cuts.count < pieces - 1 { cuts.append(Double(W) * Double(cuts.count + 1) / Double(pieces)) }
                cuts.sort()
            } else {
                cuts = (1..<pieces).map { Double($0) * Double(W) / Double(pieces) + Double.random(in: -12...12, using: &rng) }
            }
            for y in 0..<H { for x in 0..<W where solid[y * W + x] {
                var off: Double
                switch s.style {
                case .zigzag:
                    off = (Double((y / 15) % 2) * 2 - 1) * 6
                case .structural:
                    off = wobble(Double(y), Double(x) * 0.1, 10) * 6 * jag
                default: // torn: long sweeping rip + fine fray
                    off = wobble(Double(y), 7, 40) * 30 * jag + wobble(Double(y), Double(x) * 0.05, 4) * 5 * jag
                }
                let px = Double(x) + off
                label[y * W + x] = Int8(cuts.firstIndex { px < $0 } ?? (pieces - 1))
            } }
        case .radial:
            let bx = cx + Double.random(in: -0.15...0.15, using: &rng) * Double(W)
            let by = cy + Double.random(in: -0.1...0.1, using: &rng) * Double(H)
            let start = Double.random(in: 0..<(2 * .pi), using: &rng)
            for y in 0..<H { for x in 0..<W where solid[y * W + x] {
                var a = atan2(Double(y) - by, Double(x) - bx) - start
                a += wobble(Double(x), Double(y), 18) * 0.35 * jag
                a = a.truncatingRemainder(dividingBy: 2 * .pi); if a < 0 { a += 2 * .pi }
                label[y * W + x] = Int8(min(pieces - 1, Int(a / (2 * .pi) * Double(pieces))))
            } }
        }

        // ---- 2) distance (px) from each pixel to a different piece, per piece
        var dist = [Float](repeating: 99, count: W * H)
        var centroids = [(Double, Double, Double)](repeating: (0, 0, 0), count: pieces)
        for i in 0..<pieces {
            var m = Mask(w: W, h: H)
            for k in 0..<(W * H) where label[k] == i || !solid[k] { m.px[k] = 255 }   // outside the hull isn't a break
            let d = m.insideDistance(.round, edgeIsOff: false)
            for k in 0..<(W * H) where label[k] == i { dist[k] = d[k]; centroids[i].0 += Double(k % W); centroids[i].1 += Double(k / W); centroids[i].2 += 1 }
        }

        // ---- 3) render each piece with ragged, scorched, exposed edges + debris
        let interior = RGB(38, 34, 34), soot = RGB(30, 24, 20)
        let pipeDark = RGB(70, 72, 78), pipeLight = RGB(150, 152, 160)
        let wires = [RGB(200, 60, 50), RGB(220, 190, 60), RGB(70, 140, 210)]
        var out: [GibPiece] = []
        for i in 0..<pieces {
            let cv = Canvas(w: W, h: H)
            for y in 0..<H { for x in 0..<W where label[y * W + x] == i {
                let k = y * W + x
                let d = Double(dist[k])
                // bite out ragged teeth right at the break
                if d < 1.5 + 2.5 * jag, noise.value(Double(x) / 2.2, Double(y) / 2.2) > 0.62 - 0.12 * jag { continue }
                let p = k * 4
                let c = RGB(src.pixels[p], src.pixels[p + 1], src.pixels[p + 2])
                let a = src.pixels[p + 3]
                var col = c
                if d < 2.6 { col = c.mix(interior, 0.75) }                                // exposed hull thickness
                else if s.scorch && d < 8 {
                    let t = (1 - (d - 2.6) / 5.4) * (0.2 + 0.35 * noise.fbm(Double(x) / 6, Double(y) / 6))
                    col = c.mix(soot, max(0, t))
                }
                // un-premultiply the source alpha (source pixels are premultiplied)
                if a < 255 && a > 0 {
                    let af = Double(a) / 255
                    col = RGB(UInt8(min(255, Double(col.r) / af)), UInt8(min(255, Double(col.g) / af)), UInt8(min(255, Double(col.b) / af)))
                }
                cv.set(x, y, col, a)
            } }

            // debris: pipes + wires belonging to this piece, hanging out across its breaks
            if s.debris, centroids[i].2 > 0 {
                let ci = (centroids[i].0 / centroids[i].2, centroids[i].1 / centroids[i].2)
                for j in 0..<pieces where j != i && centroids[j].2 > 0 && (i + j + s.seed) % 2 == 0 {
                    // find break points between i and j
                    var pts: [(Int, Int)] = []
                    for y in stride(from: 1, to: H - 1, by: 2) { for x in stride(from: 1, to: W - 1, by: 2) where label[y * W + x] == i {
                        if label[y * W + x + 1] == Int8(j) || label[y * W + x - 1] == Int8(j) || label[(y + 1) * W + x] == Int8(j) || label[(y - 1) * W + x] == Int8(j) {
                            pts.append((x, y))
                        }
                    } }
                    guard !pts.isEmpty else { continue }
                    let cj = (centroids[j].0 / centroids[j].2, centroids[j].1 / centroids[j].2)
                    let dir = { () -> (Double, Double) in let dx = cj.0 - ci.0, dy = cj.1 - ci.1, l = max(1, hypot(dx, dy)); return (dx / l, dy / l) }()
                    let count = min(3, max(1, pts.count / 25))
                    for _ in 0..<count {
                        let (bx, by) = pts[Int.random(in: 0..<pts.count, using: &rng)]
                        let back = 6.0, len = Double.random(in: 7...15, using: &rng)
                        let sx = Double(bx) - dir.0 * back, sy = Double(by) - dir.1 * back
                        let bend = Double.random(in: -0.5...0.5, using: &rng)
                        let ex = Double(bx) + (dir.0 + -dir.1 * bend) * len, ey = Double(by) + (dir.1 + dir.0 * bend) * len
                        let c = cv.ctx
                        c.saveGState(); c.setShouldAntialias(false)
                        if Bool.random(using: &rng) {   // torn pipe with a ragged end
                            c.strokeLine([CGPoint(x: sx, y: sy), CGPoint(x: bx, y: by), CGPoint(x: ex, y: ey)], pipeDark.cg, width: 4)
                            c.strokeLine([CGPoint(x: sx, y: sy - 1), CGPoint(x: Double(bx), y: Double(by) - 1), CGPoint(x: ex, y: ey - 1)], pipeLight.cg, width: 1)
                            c.setFillColor(interior.cg); c.fill(CGRect(x: ex - 1.5, y: ey - 1.5, width: 3, height: 3))
                        } else {                         // a couple of loose wires, drooping
                            for (w, col) in wires.shuffled(using: &rng).prefix(2).enumerated() {
                                let wob = Double(w) * 2 - 1
                                c.strokeLine([CGPoint(x: sx, y: sy + wob), CGPoint(x: Double(bx), y: Double(by) + wob),
                                              CGPoint(x: (Double(bx) + ex) / 2, y: (Double(by) + ey) / 2 + 3 + wob),
                                              CGPoint(x: ex, y: ey + 4 + wob)], col.cg, width: 1)
                            }
                        }
                        c.restoreGState()
                    }
                }
            }

            guard let bb = cv.alphaMask().thresholded(1).bbox else { continue }
            let img = cv.cropped(bb.minX, bb.minY, bb.maxX - bb.minX + 1, bb.maxY - bb.minY + 1)
            // fly outward from the hull centre
            let gx = Double(bb.minX + bb.maxX) / 2 - cx, gy = Double(bb.minY + bb.maxY) / 2 - cy
            let dirDeg = atan2(gy, gx) * 180 / .pi
            let spread = Double.random(in: 12...28, using: &rng)
            out.append(GibPiece(png: PNG.encode(img), x: bb.minX, y: bb.minY,
                                velocity: Range2(0.25, Double.random(in: 0.5...0.8, using: &rng)),
                                direction: Range2(dirDeg - spread, dirDeg + spread),
                                angular: Range2(Double.random(in: -0.5...(-0.1), using: &rng), Double.random(in: 0.1...0.5, using: &rng))))
        }
        // FTL expects exactly six; pad by splitting is overkill — duplicate-safe fallback
        while out.count < pieces, let last = out.last { out.append(last) }
        return out
    }
}
