import Foundation

/// Which room sizes a system can live in: the sizes FTL ships interior art for.
/// Systems with no interior art at all (Clone Bay, Teleporter — the game draws them itself)
/// fit any room.
public enum SystemSizes {
    /// From vanilla FTL 1.6 interior art; used when the game data isn't loaded.
    static let fallback: [SystemKind: [String]] = [
        .pilot: ["1x2", "2x1"], .doors: ["1x2", "2x1"], .sensors: ["1x2", "2x1"],
        .medbay: ["1x2", "2x1", "2x2"], .oxygen: ["1x2", "2x1", "2x2"], .shields: ["2x1", "2x2"],
        .engines: ["1x2", "2x1", "2x2"], .weapons: ["2x1", "2x2"], .drones: ["1x2", "2x1", "2x2"],
        .cloaking: ["1x2", "2x1", "2x2"], .battery: ["1x2", "2x1", "2x2"], .mind: ["1x2", "2x1", "2x2"],
        .hacking: ["1x2", "2x1", "2x2"], .artillery: ["2x1"],
    ]

    /// Supported "WxH" sizes, or nil when the system fits any room.
    public static func sizes(for k: SystemKind, catalog: GameCatalog?) -> [String]? {
        if let c = catalog {
            let prefix = "room_" + k.rawValue
            let s = Set(c.interiorImages.compactMap { name, size -> String? in
                guard name == prefix || (name.hasPrefix(prefix + "_") && name.dropFirst(prefix.count + 1).allSatisfy(\.isNumber)) else { return nil }
                return "\(size.w)x\(size.h)"
            })
            return s.isEmpty ? nil : s.sorted()
        }
        return fallback[k]
    }

    public static func fits(_ k: SystemKind, w: Int, h: Int, catalog: GameCatalog?) -> Bool {
        guard let s = sizes(for: k, catalog: catalog) else { return true }
        return s.contains("\(w)x\(h)")
    }

    public static func describe(_ k: SystemKind, catalog: GameCatalog?) -> String {
        guard let s = sizes(for: k, catalog: catalog) else { return "any size" }
        return s.map { $0.replacingOccurrences(of: "x", with: "×") }.joined(separator: ", ")
    }
}
