import Foundation
import CoreGraphics

public struct RGB: Hashable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    public var cg: CGColor { CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
    public func cg(alpha: CGFloat) -> CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: alpha)
    }
    public func mix(_ o: RGB, _ t: Double) -> RGB {
        func m(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8(max(0, min(255, Double(a) * (1 - t) + Double(b) * t))) }
        return RGB(m(r, o.r), m(g, o.g), m(b, o.b))
    }
}

/// 8-bit single-channel mask.
public struct Mask {
    public let w: Int, h: Int
    public var px: [UInt8]

    public init(w: Int, h: Int, fill: UInt8 = 0) { self.w = w; self.h = h; px = [UInt8](repeating: fill, count: w * h) }

    @inline(__always) public func at(_ x: Int, _ y: Int) -> UInt8 {
        (x < 0 || y < 0 || x >= w || y >= h) ? 0 : px[y * w + x]
    }
    @inline(__always) public func on(_ x: Int, _ y: Int) -> Bool { at(x, y) >= 128 }

    public mutating func fillRect(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ v: UInt8 = 255) {
        for y in max(0, y0)..<min(h, y1) { for x in max(0, x0)..<min(w, x1) { px[y * w + x] = v } }
    }

    /// Separable box blur (applied twice ≈ tent filter).
    public func blurred(_ r: Int) -> Mask {
        guard r > 0 else { return self }
        var a = self
        for _ in 0..<2 {
            var tmp = [UInt8](repeating: 0, count: w * h)
            let d = 2 * r + 1
            for y in 0..<h {
                var s = 0
                for x in -r...r { s += Int(a.at(x, y)) }
                for x in 0..<w {
                    tmp[y * w + x] = UInt8(s / d)
                    s += Int(a.at(x + r + 1, y)) - Int(a.at(x - r, y))
                }
            }
            var out = [UInt8](repeating: 0, count: w * h)
            for x in 0..<w {
                var s = 0
                for y in -r...r { s += (y < 0 || y >= h) ? 0 : Int(tmp[y * w + x]) }
                for y in 0..<h {
                    out[y * w + x] = UInt8(s / d)
                    let add = y + r + 1 < h ? Int(tmp[(y + r + 1) * w + x]) : 0
                    let sub = y - r >= 0 ? Int(tmp[(y - r) * w + x]) : 0
                    s += add - sub
                }
            }
            a.px = out
        }
        return a
    }

    public func thresholded(_ t: UInt8) -> Mask {
        var m = self
        for i in 0..<px.count { m.px[i] = px[i] >= t ? 255 : 0 }
        return m
    }

    public func union(_ o: Mask) -> Mask {
        var m = self
        for i in 0..<px.count { m.px[i] = max(px[i], o.px[i]) }
        return m
    }

    public enum Metric { case round, diamond, square }

    /// Chamfer distance (in px) from each "on" pixel to the nearest "off" pixel; 0 outside.
    public func insideDistance(_ metric: Metric = .round, edgeIsOff: Bool = true) -> [Float] {
        let inf: Float = 1e9
        var d = [Float](repeating: 0, count: w * h)
        for i in 0..<px.count { d[i] = px[i] >= 128 ? inf : 0 }
        let a: Float = 1
        let b: Float = metric == .round ? 1.4142 : metric == .diamond ? 2 : 1
        func get(_ x: Int, _ y: Int) -> Float { (x < 0 || y < 0 || x >= w || y >= h) ? (edgeIsOff ? 0 : inf) : d[y * w + x] }
        for y in 0..<h { for x in 0..<w where d[y * w + x] > 0 {
            d[y * w + x] = min(d[y * w + x], get(x - 1, y) + a, get(x, y - 1) + a, get(x - 1, y - 1) + b, get(x + 1, y - 1) + b)
        } }
        for y in stride(from: h - 1, through: 0, by: -1) { for x in stride(from: w - 1, through: 0, by: -1) where d[y * w + x] > 0 {
            d[y * w + x] = min(d[y * w + x], get(x + 1, y) + a, get(x, y + 1) + a, get(x + 1, y + 1) + b, get(x - 1, y + 1) + b)
        } }
        return d
    }

    public func inverted() -> Mask {
        var m = self
        for i in 0..<px.count { m.px[i] = px[i] >= 128 ? 0 : 255 }
        return m
    }

    /// Grow "on" by r px (shape of the growth set by the metric).
    public func dilated(_ r: Int, _ metric: Metric) -> Mask {
        guard r > 0 else { return self }
        // distance from each "off" pixel to the nearest "on" one; beyond the canvas is not "on"
        let d = inverted().insideDistance(metric, edgeIsOff: false)
        var m = self
        for i in 0..<px.count where px[i] < 128 && d[i] <= Float(r) { m.px[i] = 255 }
        return m
    }

    /// Shrink "on" by r px.
    public func eroded(_ r: Int, _ metric: Metric) -> Mask {
        guard r > 0 else { return self }
        let d = insideDistance(metric)
        var m = self
        for i in 0..<px.count where px[i] >= 128 && d[i] <= Float(r) { m.px[i] = 0 }
        return m
    }

    /// Bridge every horizontal and vertical gap of at most `maxGap` px between "on" pixels.
    public func bridged(_ maxGap: Int) -> Mask {
        guard maxGap > 0 else { return self }
        var m = self
        for y in 0..<h {
            var last = -1
            for x in 0..<w where px[y * w + x] >= 128 {
                if last >= 0, x - last - 1 > 0, x - last - 1 <= maxGap { for k in (last + 1)..<x { m.px[y * w + k] = 255 } }
                last = x
            }
        }
        let rows = m
        for x in 0..<w {
            var last = -1
            for y in 0..<h where rows.px[y * w + x] >= 128 {
                if last >= 0, y - last - 1 > 0, y - last - 1 <= maxGap { for k in (last + 1)..<y { m.px[k * w + x] = 255 } }
                last = y
            }
        }
        return m
    }

    /// Fill notches/gaps narrower than ~2r.
    public func closed(_ r: Int, _ metric: Metric) -> Mask { dilated(r, metric).eroded(r, metric) }
    /// Cut convex corners (diamond metric → 45° slopes).
    public func opened(_ r: Int, _ metric: Metric) -> Mask { eroded(r, metric).dilated(r, metric) }

    public var bbox: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var r: (Int, Int, Int, Int)?
        for y in 0..<h { for x in 0..<w where px[y * w + x] >= 128 {
            if let c = r { r = (min(c.0, x), min(c.1, y), max(c.2, x), max(c.3, y)) } else { r = (x, y, x, y) }
        } }
        return r
    }

    /// CGImage usable with CGContext.clip(to:mask:) — white = visible.
    public func cgImage() -> CGImage {
        let data = Data(px) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

/// RGBA canvas backed by a CGContext with a top-left origin.
public final class Canvas {
    public let w: Int, h: Int
    public let ctx: CGContext

    public init(w: Int, h: Int) {
        self.w = w; self.h = h
        ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
    }

    public convenience init(image: CGImage) {
        self.init(w: image.width, h: image.height)
        draw(image, x: 0, y: 0)
    }

    public var pixels: UnsafeMutablePointer<UInt8> { ctx.data!.assumingMemoryBound(to: UInt8.self) }

    /// Pixel buffer row 0 is the TOP row (CGBitmapContext memory is top-down).
    @inline(__always) public func alpha(_ x: Int, _ y: Int) -> UInt8 {
        (x < 0 || y < 0 || x >= w || y >= h) ? 0 : pixels[(y * w + x) * 4 + 3]
    }

    public func set(_ x: Int, _ y: Int, _ c: RGB, _ a: UInt8 = 255) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let p = (y * w + x) * 4
        let af = Double(a) / 255
        pixels[p] = UInt8(Double(c.r) * af); pixels[p + 1] = UInt8(Double(c.g) * af)
        pixels[p + 2] = UInt8(Double(c.b) * af); pixels[p + 3] = a
    }

    /// Mix a colour into an existing pixel, keeping its opacity.
    public func blend(_ x: Int, _ y: Int, _ c: RGB, _ amount: Double) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let p = (y * w + x) * 4
        let a = Double(pixels[p + 3]) / 255
        guard a > 0 else { return }
        func mix(_ cur: UInt8, _ v: UInt8) -> UInt8 {
            let un = Double(cur) / a
            return UInt8(max(0, min(255, (un * (1 - amount) + Double(v) * amount) * a)))
        }
        pixels[p] = mix(pixels[p], c.r); pixels[p + 1] = mix(pixels[p + 1], c.g); pixels[p + 2] = mix(pixels[p + 2], c.b)
    }

    /// Draw an image with its top-left at (x, y) in canvas (top-left origin) coordinates.
    public func draw(_ image: CGImage, x: Int, y: Int, w: Int? = nil, h: Int? = nil) {
        let dw = CGFloat(w ?? image.width), dh = CGFloat(h ?? image.height)
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(x), y: CGFloat(y) + dh)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dw, height: dh))
        ctx.restoreGState()
    }

    /// Clip subsequent drawing to `mask` (same size as the canvas).
    public func clip(to mask: Mask) {
        // The context is flipped; flip the mask rect back so rows line up.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h), mask: mask.cgImage())
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: 0, y: -CGFloat(h))
    }
    public func unclip() { ctx.restoreGState() }

    public func alphaMask() -> Mask {
        var m = Mask(w: w, h: h)
        for i in 0..<(w * h) { m.px[i] = pixels[i * 4 + 3] }
        return m
    }

    public func image() -> CGImage { ctx.makeImage()! }

    /// Crop to `rect` (top-left origin).
    public func cropped(_ x: Int, _ y: Int, _ cw: Int, _ ch: Int) -> CGImage {
        let full = image()
        return full.cropping(to: CGRect(x: x, y: y, width: cw, height: ch)) ?? full
    }
}

public extension CGContext {
    func fillPolygon(_ pts: [CGPoint], _ fill: CGColor, stroke: CGColor? = nil, width: CGFloat = 2) {
        guard pts.count > 2 else { return }
        beginPath(); addLines(between: pts); closePath()
        setFillColor(fill)
        if let s = stroke {
            setStrokeColor(s); setLineWidth(width); setLineJoin(.round)
            drawPath(using: .fillStroke)
        } else { fillPath() }
    }

    func strokeLine(_ pts: [CGPoint], _ c: CGColor, width: CGFloat) {
        beginPath(); addLines(between: pts)
        setStrokeColor(c); setLineWidth(width); setLineCap(.round); setLineJoin(.round)
        strokePath()
    }

    func fillEllipse(_ r: CGRect, _ fill: CGColor, stroke: CGColor? = nil, width: CGFloat = 2) {
        setFillColor(fill); fillEllipse(in: r)
        if let s = stroke { setStrokeColor(s); setLineWidth(width); strokeEllipse(in: r) }
    }

    func fillRounded(_ r: CGRect, radius: CGFloat, _ fill: CGColor, stroke: CGColor? = nil, width: CGFloat = 2) {
        let p = CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        addPath(p); setFillColor(fill)
        if let s = stroke { setStrokeColor(s); setLineWidth(width); drawPath(using: .fillStroke) } else { fillPath() }
    }
}
