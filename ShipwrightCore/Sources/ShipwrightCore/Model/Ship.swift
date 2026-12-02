import Foundation

public let tileSize = 35

public struct Room: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var x: Int, y: Int, w: Int, h: Int
    /// Rooms sharing a groupID form one shaped room in the editor (FTL itself only knows rectangles).
    public var groupID: UUID?
    public init(id: UUID = UUID(), x: Int, y: Int, w: Int, h: Int, groupID: UUID? = nil) {
        self.id = id; self.x = x; self.y = y; self.w = w; self.h = h; self.groupID = groupID
    }
    public func contains(tileX: Int, tileY: Int) -> Bool {
        tileX >= x && tileX < x + w && tileY >= y && tileY < y + h
    }
    public func overlaps(_ o: Room) -> Bool {
        x < o.x + o.w && o.x < x + w && y < o.y + o.h && o.y < y + h
    }
}

/// A door sits on a tile edge. `vertical == true`: on the LEFT wall of tile (x, y),
/// joining (x-1, y) and (x, y). `vertical == false`: on the TOP wall of tile (x, y),
/// joining (x, y-1) and (x, y). If one side is empty space the door is an airlock.
public struct Door: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var x: Int, y: Int
    public var vertical: Bool
    public init(id: UUID = UUID(), x: Int, y: Int, vertical: Bool) {
        self.id = id; self.x = x; self.y = y; self.vertical = vertical
    }
    public var sideTiles: ((Int, Int), (Int, Int)) {
        vertical ? ((x - 1, y), (x, y)) : ((x, y - 1), (x, y))
    }
}

public enum SystemKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case pilot, doors, sensors, medbay, clonebay, oxygen, shields, engines, weapons, drones
    case teleporter, cloaking, artillery, battery, mind, hacking

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pilot: return "Piloting"
        case .doors: return "Doors"
        case .sensors: return "Sensors"
        case .medbay: return "Medbay"
        case .clonebay: return "Clone Bay"
        case .oxygen: return "Oxygen"
        case .shields: return "Shields"
        case .engines: return "Engines"
        case .weapons: return "Weapons"
        case .drones: return "Drone Control"
        case .teleporter: return "Teleporter"
        case .cloaking: return "Cloaking"
        case .artillery: return "Artillery"
        case .battery: return "Backup Battery"
        case .mind: return "Mind Control"
        case .hacking: return "Hacking"
        }
    }

    public var maxPower: Int {
        switch self {
        case .shields, .engines, .weapons, .drones: return 8
        case .battery: return 2
        case .artillery: return 4
        default: return 3
        }
    }

    /// Systems a crew member can man (these have consoles in their interior images).
    public var isManned: Bool { [.pilot, .doors, .sensors, .shields, .engines, .weapons].contains(self) }
    public var isSubsystem: Bool { [.pilot, .doors, .sensors, .battery].contains(self) }
}

public struct ManningSlot: Codable, Hashable, Sendable {
    public var direction: String   // up / down / left / right
    public var number: Int         // tile index inside the room
    public init(direction: String, number: Int) { self.direction = direction; self.number = number }
}

public struct SystemAssignment: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kind: SystemKind
    public var roomID: UUID
    public var power: Int
    public var start: Bool
    public var interiorImage: String?
    public var slot: ManningSlot?
    public init(id: UUID = UUID(), kind: SystemKind, roomID: UUID, power: Int, start: Bool = true,
                interiorImage: String? = nil, slot: ManningSlot? = nil) {
        self.id = id; self.kind = kind; self.roomID = roomID; self.power = power
        self.start = start; self.interiorImage = interiorImage; self.slot = slot
    }
}

public enum MountSlide: String, Codable, CaseIterable, Hashable, Sendable {
    case up, down, left, right, no
}

/// Weapon mount; position is in room-grid pixel space (0,0 = top-left of the room grid),
/// so it survives hull regeneration.
public struct WeaponMount: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var x: Int, y: Int
    public var rotate: Bool
    public var mirror: Bool
    public var slide: MountSlide
    public var gib: Int?
    public init(id: UUID = UUID(), x: Int, y: Int, rotate: Bool = true, mirror: Bool = false,
                slide: MountSlide = .up, gib: Int? = nil) {
        self.id = id; self.x = x; self.y = y; self.rotate = rotate; self.mirror = mirror
        self.slide = slide; self.gib = gib
    }
}

public struct CrewEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var species: String
    public var count: Int
    /// Station this crew member starts at (only meaningful when count == 1).
    public var station: SystemKind?
    public init(id: UUID = UUID(), species: String, count: Int, station: SystemKind? = nil) {
        self.id = id; self.species = species; self.count = count; self.station = station
    }
}

public struct ShieldEllipse: Codable, Hashable, Sendable {
    public var a: Int, b: Int, x: Int, y: Int
    public init(a: Int, b: Int, x: Int, y: Int) { self.a = a; self.b = b; self.x = x; self.y = y }
}

public struct ScreenOffsets: Codable, Hashable, Sendable {
    public var x: Int, y: Int, vertical: Int, horizontal: Int
    public init(x: Int, y: Int, vertical: Int = 0, horizontal: Int = 0) {
        self.x = x; self.y = y; self.vertical = vertical; self.horizontal = horizontal
    }
}

public struct Range2: Codable, Hashable, Sendable {
    public var min: Double, max: Double
    public init(_ min: Double, _ max: Double) { self.min = min; self.max = max }
}

public struct GibPiece: Codable, Hashable, Sendable {
    public var png: Data
    public var x: Int, y: Int            // relative to hull image top-left
    public var velocity: Range2, direction: Range2, angular: Range2
    public init(png: Data, x: Int, y: Int, velocity: Range2, direction: Range2, angular: Range2) {
        self.png = png; self.x = x; self.y = y
        self.velocity = velocity; self.direction = direction; self.angular = angular
    }
}

public enum HullStyle: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case federation, engi, zoltan, rebel, mantis, rock, slug, crystal, lanius, pirate, auto
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .federation: return "Federation"
        case .engi: return "Engi"
        case .zoltan: return "Zoltan"
        case .rebel: return "Rebel"
        case .mantis: return "Mantis"
        case .rock: return "Rock"
        case .slug: return "Slug"
        case .crystal: return "Crystal"
        case .lanius: return "Lanius"
        case .pirate: return "Pirate"
        case .auto: return "Auto-ship"
        }
    }
}

/// Every generated hull is pixel art. `.smooth` only exists so older files still decode (renders as `.pixel`).
public enum HullRender: String, Codable, CaseIterable, Hashable, Sendable {
    case pixel, pixel2, pixel3, smooth
    public static var choices: [HullRender] { [.pixel, .pixel2, .pixel3] }
    public var displayName: String {
        switch self {
        case .pixel, .smooth: return "FTL pixel art (1×)"
        case .pixel2: return "Chunky pixels (2×)"
        case .pixel3: return "Extra chunky (3×)"
        }
    }
    public var scale: Int { switch self { case .pixel, .smooth: return 1; case .pixel2: return 2; case .pixel3: return 3 } }
}

public enum Amount: String, Codable, CaseIterable, Hashable, Sendable {
    case none, light, heavy
    public var displayName: String { rawValue.capitalized }
}

public enum StripeStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case styleDefault, none, solid, double, dashed, chevron, segmented
    public var displayName: String { self == .styleDefault ? "Style default" : rawValue.capitalized }
}

public enum EngineLayout: String, Codable, CaseIterable, Hashable, Sendable {
    case single, perProng, custom
    public var displayName: String {
        switch self { case .single: return "Single (stern)"; case .perProng: return "One per prong"; case .custom: return "Custom placement" }
    }
}

/// A hand-placed engine: where it joins the hull (grid px), facing backwards (left).
public struct EnginePlacement: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var x: Int, y: Int
    public var size: Int          // half-height in px
    public init(id: UUID = UUID(), x: Int, y: Int, size: Int = 28) { self.id = id; self.x = x; self.y = y; self.size = size }
}

/// A hand-drawn pixel emblem. Pixels are palette tokens so the emblem recolours with the hull style.
public struct PixelEmblem: Codable, Hashable, Sendable {
    public enum Token: UInt8, CaseIterable, Sendable {
        case clear = 0, accent, accentDark, outline, light, mid, dark, glow, custom1, custom2
        public var name: String {
            switch self {
            case .clear: return "Eraser"; case .accent: return "Accent"; case .accentDark: return "Accent (dark)"
            case .outline: return "Outline"; case .light: return "Hull light"; case .mid: return "Hull"; case .dark: return "Hull dark"
            case .glow: return "Glow"; case .custom1: return "Custom 1"; case .custom2: return "Custom 2"
            }
        }
    }
    public static let gridSize = 16
    public var pixels: [UInt8] = Array(repeating: 0, count: gridSize * gridSize)
    public var custom1 = "#FFFFFF"
    public var custom2 = "#1A1A1A"
    /// Drawn size on the hull: 1 = 16 px, 2 = 32 px.
    public var scale = 1

    public init() {}

    public subscript(x: Int, y: Int) -> Token {
        get { (x >= 0 && y >= 0 && x < Self.gridSize && y < Self.gridSize) ? Token(rawValue: pixels[y * Self.gridSize + x]) ?? .clear : .clear }
        set { guard x >= 0, y >= 0, x < Self.gridSize, y < Self.gridSize else { return }; pixels[y * Self.gridSize + x] = newValue.rawValue }
    }

    public var isEmpty: Bool { pixels.allSatisfy { $0 == 0 } }

    /// Flood-fill the 4-connected area of the same token at (x, y).
    public mutating func fill(x: Int, y: Int, with t: Token) {
        let target = self[x, y]
        guard target != t else { return }
        var stack = [(x, y)]
        while let (cx, cy) = stack.popLast() {
            guard cx >= 0, cy >= 0, cx < Self.gridSize, cy < Self.gridSize, self[cx, cy] == target else { continue }
            self[cx, cy] = t
            stack += [(cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)]
        }
    }
}

public enum HullContour: String, Codable, CaseIterable, Hashable, Sendable {
    case rounded, sloped, blocky
    public var displayName: String {
        switch self { case .rounded: return "Rounded"; case .sloped: return "Sloped (45°)"; case .blocky: return "Blocky" }
    }
}

public enum Emblem: String, Codable, CaseIterable, Hashable, Sendable {
    case none, star, ring, chevron, skull, gear, wings, bolt, custom
    public var displayName: String { rawValue.capitalized }
}

/// Flair options from the Customization tab. Every field has a default so older files load.
public struct HullLook: Codable, Hashable, Sendable {
    public var render: HullRender = .pixel
    public var primaryHex: String?          // nil = style colour
    public var accentHex: String?
    public var glowHex: String?
    public var stripe: StripeStyle = .styleDefault
    public var panelLines: Amount = .light
    public var greebles: Amount = .light
    public var windows: Amount = .none
    public var weathering: Amount = .none
    public var emblem: Emblem = .none
    public var registration: String = ""
    public var outline: Int = 2              // 1…3 px
    public var contour: HullContour = .rounded
    public var slope: Int = 18               // size of 45° slopes / corner rounding (px)
    public var softness: Int = 8             // rounds off the corners where slopes meet straight hull (px)
    public var fillGaps: Int = 0             // plate over notches up to ~2× this (px)
    public var margin: Int?                  // hull thickness around rooms; nil = style default
    public var customEmblem: PixelEmblem?    // used when emblem == .custom
    /// Draw per-room deck plating, system hardware and conduits on the hull.
    public var roomDetail: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HullLook()
        render = try c.decodeIfPresent(HullRender.self, forKey: .render) ?? d.render
        primaryHex = try c.decodeIfPresent(String.self, forKey: .primaryHex)
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex)
        glowHex = try c.decodeIfPresent(String.self, forKey: .glowHex)
        stripe = try c.decodeIfPresent(StripeStyle.self, forKey: .stripe) ?? d.stripe
        panelLines = try c.decodeIfPresent(Amount.self, forKey: .panelLines) ?? d.panelLines
        greebles = try c.decodeIfPresent(Amount.self, forKey: .greebles) ?? d.greebles
        windows = try c.decodeIfPresent(Amount.self, forKey: .windows) ?? d.windows
        weathering = try c.decodeIfPresent(Amount.self, forKey: .weathering) ?? d.weathering
        emblem = try c.decodeIfPresent(Emblem.self, forKey: .emblem) ?? d.emblem
        registration = try c.decodeIfPresent(String.self, forKey: .registration) ?? d.registration
        outline = try c.decodeIfPresent(Int.self, forKey: .outline) ?? d.outline
        contour = try c.decodeIfPresent(HullContour.self, forKey: .contour) ?? d.contour
        slope = try c.decodeIfPresent(Int.self, forKey: .slope) ?? d.slope
        softness = try c.decodeIfPresent(Int.self, forKey: .softness) ?? d.softness
        fillGaps = try c.decodeIfPresent(Int.self, forKey: .fillGaps) ?? d.fillGaps
        margin = try c.decodeIfPresent(Int.self, forKey: .margin)
        customEmblem = try c.decodeIfPresent(PixelEmblem.self, forKey: .customEmblem)
        roomDetail = try c.decodeIfPresent(Bool.self, forKey: .roomDetail) ?? d.roomDetail
    }
}

/// The fixed hull kit: 11 styles × 6 noses × 6 engine styles × 6 fins × 6 pods = 14,256 base looks.
public struct HullParams: Codable, Hashable, Sendable {
    public static let noseCount = 6, tailCount = 6, finCount = 6, podCount = 6
    public static var combinations: Int { HullStyle.allCases.count * noseCount * tailCount * finCount * podCount }

    public var style: HullStyle
    public var nose: Int, tail: Int, fins: Int, pods: Int
    public var look: HullLook = HullLook()
    /// Where engines go. Older files decode as `.single` (the original behaviour).
    public var engineLayout: EngineLayout = .perProng
    public var engineScale: Double = 1.0
    public var plume: Amount = .none
    public var customEngines: [EnginePlacement] = []
    /// Custom engines are mirrored top ↔ bottom about the ship's centre line.
    public var symmetricEngines: Bool = true
    /// Wing dimensions: length along the hull (×), span outward (×), and position from stern (0…1).
    public var finLength: Double = 1.0
    public var finSpan: Double = 1.0
    public var finPosition: Double = 0.12

    public init(style: HullStyle = .federation, nose: Int = 0, tail: Int = 0, fins: Int = 0, pods: Int = 0,
                look: HullLook = HullLook()) {
        self.style = style; self.nose = nose; self.tail = tail; self.fins = fins; self.pods = pods; self.look = look
    }

    private enum CodingKeys: String, CodingKey {
        case style, nose, tail, fins, pods, look, engineLayout, engineScale, plume, customEngines, symmetricEngines
        case finLength, finSpan, finPosition
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style = try c.decodeIfPresent(HullStyle.self, forKey: .style) ?? .federation
        nose = try c.decodeIfPresent(Int.self, forKey: .nose) ?? 0
        tail = try c.decodeIfPresent(Int.self, forKey: .tail) ?? 0
        fins = try c.decodeIfPresent(Int.self, forKey: .fins) ?? 0
        pods = try c.decodeIfPresent(Int.self, forKey: .pods) ?? 0
        look = try c.decodeIfPresent(HullLook.self, forKey: .look) ?? HullLook()
        engineLayout = try c.decodeIfPresent(EngineLayout.self, forKey: .engineLayout) ?? .single
        engineScale = try c.decodeIfPresent(Double.self, forKey: .engineScale) ?? 1.0
        plume = try c.decodeIfPresent(Amount.self, forKey: .plume) ?? .none
        customEngines = try c.decodeIfPresent([EnginePlacement].self, forKey: .customEngines) ?? []
        symmetricEngines = try c.decodeIfPresent(Bool.self, forKey: .symmetricEngines) ?? true
        finLength = try c.decodeIfPresent(Double.self, forKey: .finLength) ?? 1.0
        finSpan = try c.decodeIfPresent(Double.self, forKey: .finSpan) ?? 1.0
        finPosition = try c.decodeIfPresent(Double.self, forKey: .finPosition) ?? 0.12
    }
    public static func random<G: RandomNumberGenerator>(using g: inout G) -> HullParams {
        HullParams(style: HullStyle.allCases.randomElement(using: &g)!,
                   nose: Int.random(in: 0..<noseCount, using: &g), tail: Int.random(in: 0..<tailCount, using: &g),
                   fins: Int.random(in: 0..<finCount, using: &g), pods: Int.random(in: 0..<podCount, using: &g))
    }
}

/// Art the user supplied, or the original art of an imported game ship.
public struct ImportedArt: Codable, Hashable, Sendable {
    public var base: Data
    public var x: Int, y: Int                   // hull top-left relative to the room-grid origin
    public var floor: Data?
    public var floorX: Int, floorY: Int         // relative to hull top-left
    public var cloak: Data?
    public var cloakX: Int, cloakY: Int         // relative to hull top-left
    public var shield: Data?
    public var gibs: [GibPiece]
    public var miniship: Data?
    public init(base: Data, x: Int, y: Int, floor: Data? = nil, floorX: Int = 0, floorY: Int = 0,
                cloak: Data? = nil, cloakX: Int = 0, cloakY: Int = 0, shield: Data? = nil,
                gibs: [GibPiece] = [], miniship: Data? = nil) {
        self.base = base; self.x = x; self.y = y; self.floor = floor; self.floorX = floorX; self.floorY = floorY
        self.cloak = cloak; self.cloakX = cloakX; self.cloakY = cloakY; self.shield = shield
        self.gibs = gibs; self.miniship = miniship
    }
}

public enum ArtMode: Codable, Hashable, Sendable {
    case generated(HullParams)
    case imported(ImportedArt)
}

public struct Ship: Codable, Hashable, Sendable {
    public var formatVersion = 1
    /// Player slot this ship replaces, e.g. "PLAYER_SHIP_CIRCLE" (Engi A).
    public var targetSlot: String
    public var name: String
    public var shipClass: String
    /// The user's own description. The attribution sentence is appended on export (see `exportDescription`).
    public var desc: String
    /// Who built the ship. Set once when the ship is created; the app never lets anyone change it.
    public var creator: String?
    /// The most recent person other than the creator to edit the ship (replaced by each new editor).
    public var lastEditor: String?

    public var rooms: [Room] = []
    public var doors: [Door] = []
    public var systems: [SystemAssignment] = []
    public var mounts: [WeaponMount] = []

    public var weaponSlots = 3
    public var droneSlots = 2
    public var weapons: [String] = []
    public var drones: [String] = []
    public var augments: [String] = []
    public var missiles = 8
    public var droneParts = 0
    public var crew: [CrewEntry] = [CrewEntry(species: "human", count: 3)]
    public var health = 30
    public var maxPower = 8

    /// nil = auto-fit around the hull art.
    public var ellipse: ShieldEllipse?
    /// nil = auto-centre.
    public var offsets: ScreenOffsets?

    public var art: ArtMode = .generated(HullParams())
    /// How the ship breaks apart when destroyed (nil in older files → defaults).
    public var wreck: WreckSettings?
    public var wreckSettings: WreckSettings {
        get { wreck ?? WreckSettings() }
        set { wreck = newValue }
    }

    public init(targetSlot: String = "PLAYER_SHIP_HARD_2", name: String = "The New Ship",
                shipClass: String = "Custom Cruiser",
                desc: String = "") {
        self.targetSlot = targetSlot; self.name = name; self.shipClass = shipClass; self.desc = desc
    }

    // MARK: attribution

    /// Record that `user` changed this ship: the first person becomes the creator (permanently);
    /// anyone else becomes the latest customiser, replacing the previous one.
    public mutating func recordEdit(by user: String) {
        let u = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return }
        if creator == nil || creator!.isEmpty { creator = u; return }
        if u.caseInsensitiveCompare(creator!) != .orderedSame, lastEditor != u { lastEditor = u }
    }

    /// The running Shipwright's version ("1.1"), set by the app at launch; empty in tests/tools.
    nonisolated(unsafe) public static var appVersion = ""

    private static var shipwrightName: String { appVersion.isEmpty ? "Shipwright" : "Shipwright \(appVersion)" }

    /// "A custom ship built by X with Shipwright 1.1." / "A custom ship built by X and customized by Y."
    public var attributionLine: String {
        guard let c = creator, !c.isEmpty else { return "A custom ship built with \(Self.shipwrightName)." }
        if let e = lastEditor, !e.isEmpty, e.caseInsensitiveCompare(c) != .orderedSame {
            return "A custom ship built by \(c) and customized by \(e)."
        }
        return "A custom ship built by \(c) with \(Self.shipwrightName)."
    }

    /// What the exported blueprint's description says: the user's text (minus any older
    /// attribution sentence) followed by the attribution line.
    public var exportDescription: String {
        var own = desc
        // drop earlier/legacy attribution sentences so they're never duplicated
        for pattern in [#"A custom ship (by [^.]+ )?built (by [^.]+ )?with Shipwright( [0-9]+(\.[0-9]+)*[a-z]?)?\.?"#,
                        #"A custom ship built by [^.]+ and customized by [^.]+\.?"#] {
            own = own.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        own = own.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? attributionLine : own + " " + attributionLine
    }

    // MARK: geometry

    public func roomIndex(atTile x: Int, _ y: Int) -> Int? {
        rooms.firstIndex { $0.contains(tileX: x, tileY: y) }
    }

    public func room(id: UUID) -> Room? { rooms.first { $0.id == id } }

    /// Room indices on each side of a door (nil = space).
    public func doorRooms(_ d: Door) -> (Int?, Int?) {
        let (a, b) = d.sideTiles
        return (roomIndex(atTile: a.0, a.1), roomIndex(atTile: b.0, b.1))
    }

    /// Bounding box of all rooms, in tiles.
    public var gridBounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        guard let f = rooms.first else { return nil }
        var b = (f.x, f.y, f.x + f.w, f.y + f.h)
        for r in rooms { b = (min(b.0, r.x), min(b.1, r.y), max(b.2, r.x + r.w), max(b.3, r.y + r.h)) }
        return b
    }

    public func systems(inRoom id: UUID) -> [SystemAssignment] { systems.filter { $0.roomID == id } }

    /// Remove a room and anything that only made sense with it.
    public mutating func deleteRoom(id: UUID) {
        guard let r = room(id: id) else { return }
        rooms.removeAll { $0.id == id }
        systems.removeAll { $0.roomID == id }
        let snapshot = self
        doors.removeAll { d in
            let (a, b) = d.sideTiles
            return (r.contains(tileX: a.0, tileY: a.1) || r.contains(tileX: b.0, tileY: b.1))
                && snapshot.doorRooms(d) == (nil, nil)
        }
    }

    /// Doors whose two sides are both empty space, or that sit inside a single room.
    public mutating func pruneDanglingDoors() {
        let snapshot = self
        doors.removeAll { d in
            let (a, b) = snapshot.doorRooms(d)
            return (a == nil && b == nil) || (a != nil && a == b)
        }
    }

    public var crewTotal: Int { crew.reduce(0) { $0 + $1.count } }
}
