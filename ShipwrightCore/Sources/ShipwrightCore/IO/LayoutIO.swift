import Foundation

/// FTL ship layout `.txt`: keyword blocks of integers.
public struct LayoutText: Equatable, Sendable {
    public struct RoomLine: Equatable, Sendable { public var id, x, y, w, h: Int }
    public struct DoorLine: Equatable, Sendable { public var x, y, a, b, vertical: Int }

    public var xOffset = 0, yOffset = 0, vertical = 0, horizontal = 0
    public var ellipse: ShieldEllipse?
    public var rooms: [RoomLine] = []
    public var doors: [DoorLine] = []

    public init() {}

    public static func parse(_ text: String) -> LayoutText {
        let tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var t = LayoutText()
        var i = 0
        func int() -> Int { defer { i += 1 }; return i < tokens.count ? (Int(tokens[i]) ?? 0) : 0 }
        while i < tokens.count {
            let key = tokens[i].uppercased(); i += 1
            switch key {
            case "X_OFFSET": t.xOffset = int()
            case "Y_OFFSET": t.yOffset = int()
            case "VERTICAL": t.vertical = int()
            case "HORIZONTAL": t.horizontal = int()
            case "ELLIPSE": t.ellipse = ShieldEllipse(a: int(), b: int(), x: int(), y: int())
            case "ROOM": t.rooms.append(RoomLine(id: int(), x: int(), y: int(), w: int(), h: int()))
            case "DOOR": t.doors.append(DoorLine(x: int(), y: int(), a: int(), b: int(), vertical: int()))
            default: continue
            }
        }
        return t
    }

    public func serialized() -> String {
        var l = ["X_OFFSET", "\(xOffset)", "Y_OFFSET", "\(yOffset)"]
        if horizontal != 0 { l += ["HORIZONTAL", "\(horizontal)"] }
        l += ["VERTICAL", "\(vertical)"]
        if let e = ellipse { l += ["ELLIPSE", "\(e.a)", "\(e.b)", "\(e.x)", "\(e.y)"] }
        for r in rooms { l += ["ROOM", "\(r.id)", "\(r.x)", "\(r.y)", "\(r.w)", "\(r.h)"] }
        for d in doors { l += ["DOOR", "\(d.x)", "\(d.y)", "\(d.a)", "\(d.b)", "\(d.vertical)"] }
        return l.joined(separator: "\n") + "\n"
    }
}

/// FTL ship layout `.xml`: hull image placement, offsets, mounts, gibs.
public struct LayoutXML: Equatable, Sendable {
    public struct Mount: Equatable, Sendable {
        public var x, y: Int
        public var rotate, mirror: Bool
        public var gib: Int
        public var slide: String
    }
    public struct Gib: Equatable, Sendable {
        public var x, y: Int
        public var velocity, direction, angular: Range2
    }

    public var imgX = 0, imgY = 0, imgW = 0, imgH = 0
    public var floorX = 0, floorY = 0, cloakX = 0, cloakY = 0
    public var mounts: [Mount] = []
    public var gibs: [Gib] = []

    public init() {}

    public static func parse(_ text: String) throws -> LayoutXML {
        let root = try FTLXML.parse(text)
        var l = LayoutXML()
        if let img = root.descendants(named: "img").first {
            l.imgX = img.intAttr("x") ?? 0; l.imgY = img.intAttr("y") ?? 0
            l.imgW = img.intAttr("w") ?? 0; l.imgH = img.intAttr("h") ?? 0
        }
        if let f = root.descendants(named: "floor").first { l.floorX = f.intAttr("x") ?? 0; l.floorY = f.intAttr("y") ?? 0 }
        if let c = root.descendants(named: "cloak").first { l.cloakX = c.intAttr("x") ?? 0; l.cloakY = c.intAttr("y") ?? 0 }
        if let wm = root.descendants(named: "weaponMounts").first {
            for m in wm.elements(forName: "mount") {
                l.mounts.append(Mount(x: m.intAttr("x") ?? 0, y: m.intAttr("y") ?? 0,
                                      rotate: m.attr("rotate") == "true", mirror: m.attr("mirror") == "true",
                                      gib: m.intAttr("gib") ?? 0, slide: m.attr("slide") ?? "no"))
            }
        }
        if let ex = root.descendants(named: "explosion").first {
            for i in 1...6 {
                guard let g = ex.child("gib\(i)") else { continue }
                func range(_ n: String, _ d: (Double, Double)) -> Range2 {
                    let e = g.child(n)
                    return Range2(Double(e?.attr("min") ?? "") ?? d.0, Double(e?.attr("max") ?? "") ?? d.1)
                }
                l.gibs.append(Gib(x: g.childInt("x") ?? 0, y: g.childInt("y") ?? 0,
                                  velocity: range("velocity", (0.2, 0.5)), direction: range("direction", (0, 360)),
                                  angular: range("angular", (-0.3, 0.3))))
            }
        }
        return l
    }

    public func serialized() -> String {
        func f(_ d: Double) -> String {
            d == d.rounded() ? String(Int(d)) : String(format: "%g", d)
        }
        var s = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<FTL>\n"
        s += "<img x=\"\(imgX)\" y=\"\(imgY)\" w=\"\(imgW)\" h=\"\(imgH)\"/>\n"
        s += "<offsets>\n\t<floor x=\"\(floorX)\" y=\"\(floorY)\"/>\n\t<cloak x=\"\(cloakX)\" y=\"\(cloakY)\"/>\n</offsets>\n"
        s += "<weaponMounts>\n"
        for m in mounts {
            s += "\t<mount x=\"\(m.x)\" y=\"\(m.y)\" rotate=\"\(m.rotate)\" mirror=\"\(m.mirror)\" gib=\"\(m.gib)\" slide=\"\(m.slide)\"/>\n"
        }
        s += "</weaponMounts>\n<explosion>\n"
        for (i, g) in gibs.enumerated() {
            s += "\t<gib\(i + 1)>\n"
            s += "\t\t<velocity min=\"\(f(g.velocity.min))\" max=\"\(f(g.velocity.max))\"/>\n"
            s += "\t\t<direction min=\"\(f(g.direction.min))\" max=\"\(f(g.direction.max))\"/>\n"
            s += "\t\t<angular min=\"\(f(g.angular.min))\" max=\"\(f(g.angular.max))\"/>\n"
            s += "\t\t<x>\(g.x)</x>\n\t\t<y>\(g.y)</y>\n\t</gib\(i + 1)>\n"
        }
        s += "</explosion>\n</FTL>\n"
        return s
    }
}
