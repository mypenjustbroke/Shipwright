import SwiftUI
import ShipwrightCore

/// The ship drawing surface. World space = room-grid pixels (35 px per tile); the
/// scrollable canvas spans tiles -15…45 × -10…26 around the grid origin.
struct CanvasView: View {
    let ship: Ship
    let preview: Preview?
    let tool: Tool
    @Binding var selection: Selection
    let zoom: CGFloat
    let showGrid: Bool
    let showShield: Bool
    let catalog: GameCatalog?
    @Binding var draft: Ship?
    let commit: (Ship) -> Void
    var recenterToken: Int = 0
    @Binding var pendingShape: Set<Tile>
    var mirrorMode: MirrorMode = .off
    var mirrorAxis2: Int = 0
    @Binding var multiSelect: Set<UUID>

    static let originTiles = CGPoint(x: 15, y: 10)
    static let worldTiles = CGSize(width: 60, height: 36)
    private let T = CGFloat(tileSize)
    private var origin: CGPoint { CGPoint(x: Self.originTiles.x * T, y: Self.originTiles.y * T) }
    private var worldSize: CGSize { CGSize(width: Self.worldTiles.width * T, height: Self.worldTiles.height * T) }

    @State private var drag: DragMode = .none
    @State private var hoverPoint: CGPoint?

    enum DragMode: Equatable {
        case none
        case creating(start: TilePoint, current: TilePoint)
        case movingRoom(id: UUID, startTile: TilePoint, base: Ship)
        case resizingRoom(id: UUID, base: Ship)
        case movingMount(id: UUID, grab: CGPoint, base: Ship)
        case movingArt(startWorld: CGPoint, base: Ship)
        case painting(erase: Bool)
        case movingEngine(id: UUID, grab: CGPoint, base: Ship)
        case ignored
    }

    struct TilePoint: Equatable { var x: Int, y: Int }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    Canvas(rendersAsynchronously: false) { ctx, _ in draw(&ctx) }
                        .frame(width: worldSize.width * zoom, height: worldSize.height * zoom)
                        .contentShape(Rectangle())
                        .gesture(dragGesture)
                        .onContinuousHover { phase in
                            if case .active(let p) = phase { hoverPoint = toWorld(p) } else { hoverPoint = nil }
                        }
                    PanHandle().frame(width: 1, height: 1).allowsHitTesting(false)
                    // invisible anchor at the ship's centre, for scrollTo
                    Color.clear.frame(width: 1, height: 1)
                        .offset(x: (origin.x + shipCenter.x) * zoom, y: (origin.y + shipCenter.y) * zoom)
                        .id("shipCenter")
                }
            }
            .background(Color(red: 0.07, green: 0.08, blue: 0.12))
            .onAppear { DispatchQueue.main.async { proxy.scrollTo("shipCenter", anchor: .center) } }
            .onChange(of: zoom) { _, _ in DispatchQueue.main.async { proxy.scrollTo("shipCenter", anchor: .center) } }
            .onChange(of: recenterToken) { _, _ in withAnimation { proxy.scrollTo("shipCenter", anchor: .center) } }
        }
    }

    private var shipCenter: CGPoint {
        if let p = preview { return CGPoint(x: CGFloat(p.x) + CGFloat(p.hull.width) / 2, y: CGFloat(p.y) + CGFloat(p.hull.height) / 2) }
        guard let gb = ship.gridBounds else { return .zero }
        return CGPoint(x: CGFloat(gb.minX + gb.maxX) * T / 2, y: CGFloat(gb.minY + gb.maxY) * T / 2)
    }

    // MARK: coordinates

    private func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / zoom - origin.x, y: p.y / zoom - origin.y) }
    private func tile(_ w: CGPoint) -> TilePoint { TilePoint(x: Int(floor(w.x / T)), y: Int(floor(w.y / T))) }
    private func rect(_ r: Room) -> CGRect { CGRect(x: CGFloat(r.x) * T, y: CGFloat(r.y) * T, width: CGFloat(r.w) * T, height: CGFloat(r.h) * T) }

    // MARK: drawing

    private func draw(_ ctx: inout GraphicsContext) {
        ctx.scaleBy(x: zoom, y: zoom)
        ctx.translateBy(x: origin.x, y: origin.y)

        if showGrid {
            var grid = Path()
            let x0 = -origin.x, y0 = -origin.y
            for i in 0...Int(Self.worldTiles.width) {
                let x = x0 + CGFloat(i) * T
                grid.move(to: CGPoint(x: x, y: y0)); grid.addLine(to: CGPoint(x: x, y: y0 + worldSize.height))
            }
            for j in 0...Int(Self.worldTiles.height) {
                let y = y0 + CGFloat(j) * T
                grid.move(to: CGPoint(x: x0, y: y)); grid.addLine(to: CGPoint(x: x0 + worldSize.width, y: y))
            }
            ctx.stroke(grid, with: .color(.white.opacity(0.06)), lineWidth: 1)
            ctx.stroke(Path { $0.move(to: CGPoint(x: -8, y: 0)); $0.addLine(to: CGPoint(x: 8, y: 0))
                              $0.move(to: CGPoint(x: 0, y: -8)); $0.addLine(to: CGPoint(x: 0, y: 8)) },
                       with: .color(.white.opacity(0.25)), lineWidth: 1)
        }

        // weapons — drawn BEFORE the hull, exactly as FTL layers them (guns sit under the hull)
        for (i, m) in ship.mounts.enumerated() {
            if i < ship.weapons.count, let catalog, let img = WeaponSpriteCache.image(ship.weapons[i], m, catalog) {
                let p = catalog.weaponArt(forWeapon: ship.weapons[i])!.placement(for: m)
                ctx.draw(Image(decorative: img, scale: 1).interpolation(.none), in: p.rect)   // crisp game pixels
            } else {
                let r = HullGenerator.defaultFootprint(m)
                ctx.stroke(Path(roundedRect: r, cornerRadius: 2), with: .color(.white.opacity(0.35)),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }

        // hull + floor
        if let p = preview {
            ctx.draw(Image(decorative: p.hull, scale: 1).interpolation(.none),
                     in: CGRect(x: p.x, y: p.y, width: p.hull.width, height: p.hull.height))
            if let f = p.floor {
                ctx.draw(Image(decorative: f, scale: 1).interpolation(.none), in: CGRect(x: p.fx, y: p.fy, width: f.width, height: f.height))
            }
            if showShield {
                let e = ship.ellipse ?? DerivedArt.autoEllipse(hullX: p.x, hullY: p.y, hullW: p.hull.width,
                                                              hullH: p.hull.height, ship: ship)
                if let gb = ship.gridBounds {
                    let cx = CGFloat(gb.minX + gb.maxX) * T / 2 + CGFloat(e.x)
                    let cy = CGFloat(gb.minY + gb.maxY) * T / 2 + CGFloat(e.y)
                    let r = CGRect(x: cx - CGFloat(e.a), y: cy - CGFloat(e.b), width: CGFloat(e.a * 2), height: CGFloat(e.b * 2))
                    ctx.stroke(Path(ellipseIn: r), with: .color(.cyan.opacity(0.45)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                }
            }
        }

        // rooms
        for r in ship.rooms {
            let rr = rect(r)
            ctx.fill(Path(rr), with: .color(Color(red: 0.86, green: 0.85, blue: 0.82)))
            // the game's interior art (consoles, beds, machinery) for this room's system
            let interior = ship.systems(inRoom: r.id).first { $0.interiorImage != nil }
            if let name = interior?.interiorImage, let catalog, let img = InteriorCache.image(name, catalog) {
                ctx.draw(Image(decorative: img, scale: 1).interpolation(.none),
                         in: CGRect(x: rr.minX, y: rr.minY, width: CGFloat(img.width), height: CGFloat(img.height)))
            }
            // tile lines
            var tl = Path()
            for i in 1..<max(1, r.w) { tl.move(to: CGPoint(x: rr.minX + CGFloat(i) * T, y: rr.minY)); tl.addLine(to: CGPoint(x: rr.minX + CGFloat(i) * T, y: rr.maxY)) }
            for j in 1..<max(1, r.h) { tl.move(to: CGPoint(x: rr.minX, y: rr.minY + CGFloat(j) * T)); tl.addLine(to: CGPoint(x: rr.maxX, y: rr.minY + CGFloat(j) * T)) }
            ctx.stroke(tl, with: .color(.black.opacity(0.12)), lineWidth: 1)
            ctx.stroke(Path(rr), with: .color(.black), lineWidth: 2.5)

            let systems = ship.systems(inRoom: r.id)
            if let s = systems.first {
                let icon = ctx.resolve(Image(systemName: s.kind.symbol))
                var icx = ctx
                icx.opacity = s.start ? 1 : 0.4
                if interior != nil {
                    // art shows the room; keep a small badge so the system is still identifiable
                    let b = CGRect(x: rr.maxX - 15, y: rr.minY + 3, width: 12, height: 12)
                    icx.fill(Path(roundedRect: b.insetBy(dx: -1.5, dy: -1.5), cornerRadius: 3), with: .color(.white.opacity(0.85)))
                    var dark = icon
                    dark.shading = .color(.black)
                    icx.draw(dark, in: b)
                } else {
                    let c = CGPoint(x: rr.midX, y: rr.midY - (r.h > 1 ? 6 : 3))
                    icx.draw(icon, in: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18))
                }
                // custom console position: where the crew member stands, facing the console
                if let slot = s.slot, s.kind.isManned, r.w > 0 {
                    let tx = slot.number % r.w, ty = slot.number / r.w
                    let cx = rr.minX + CGFloat(tx) * T + T / 2, cy = rr.minY + CGFloat(ty) * T + T / 2
                    var tri = Path()
                    let d: CGFloat = 7
                    switch slot.direction {
                    case "up": tri.move(to: CGPoint(x: cx, y: cy - d)); tri.addLine(to: CGPoint(x: cx - d, y: cy + d / 2)); tri.addLine(to: CGPoint(x: cx + d, y: cy + d / 2))
                    case "down": tri.move(to: CGPoint(x: cx, y: cy + d)); tri.addLine(to: CGPoint(x: cx - d, y: cy - d / 2)); tri.addLine(to: CGPoint(x: cx + d, y: cy - d / 2))
                    case "left": tri.move(to: CGPoint(x: cx - d, y: cy)); tri.addLine(to: CGPoint(x: cx + d / 2, y: cy - d)); tri.addLine(to: CGPoint(x: cx + d / 2, y: cy + d))
                    default: tri.move(to: CGPoint(x: cx + d, y: cy)); tri.addLine(to: CGPoint(x: cx - d / 2, y: cy - d)); tri.addLine(to: CGPoint(x: cx - d / 2, y: cy + d))
                    }
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(.accentColor.opacity(0.85)))
                    ctx.stroke(tri, with: .color(.black), lineWidth: 1)
                }
                if r.h > 1 || r.w > 1 {
                    let label = systems.map { $0.kind.shortName }.joined(separator: "/") + (s.start ? " \(s.power)" : " (opt)")
                    icx.draw(Text(label).font(.system(size: 8, weight: .semibold)).foregroundColor(.black),
                             at: CGPoint(x: rr.midX, y: rr.maxY - 7))
                }
            }
        }

        // shaped rooms: soften the walls between pieces of one group (FTL draws a wall + door there)
        for seg in internalJoins() {
            var p = Path(); p.move(to: seg.0); p.addLine(to: seg.1)
            ctx.stroke(p, with: .color(Color(red: 0.86, green: 0.85, blue: 0.82)), lineWidth: 3)
            ctx.stroke(p, with: .color(.black.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }

        // Shift-click multi-selection (whole shaped rooms highlight)
        for r in ship.rooms where multiSelect.contains(r.id) || (r.groupID != nil && ship.groupMembers(r.groupID!).contains { multiSelect.contains($0.id) }) {
            let rr = rect(r)
            ctx.fill(Path(rr), with: .color(.accentColor.opacity(0.18)))
            ctx.stroke(Path(rr.insetBy(dx: 2, dy: 2)), with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, dash: [7, 4]))
        }

        // rooms the crew can't reach from the rest of the ship
        for i in ship.strandedRooms where ship.rooms.indices.contains(i) {
            let rr = rect(ship.rooms[i])
            ctx.stroke(Path(rr.insetBy(dx: 1.5, dy: 1.5)), with: .color(.red), style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
        }

        // selection (a shaped room highlights as one)
        if case .room(let id) = selection, let sel = ship.room(id: id) {
            let members = sel.groupID.map { ship.groupMembers($0) } ?? [sel]
            for m in members { ctx.stroke(Path(rect(m).insetBy(dx: 2, dy: 2)), with: .color(.accentColor), lineWidth: 3) }
            if sel.groupID == nil {
                let rr = rect(sel)
                ctx.fill(Path(CGRect(x: rr.maxX - 9, y: rr.maxY - 9, width: 9, height: 9)), with: .color(.accentColor))
            }
        }

        // mirror line while drawing rooms
        let mirroring = mirrorMode != .off && (tool == .shape || tool == .room)
        if mirroring {
            let a = CGFloat(mirrorAxis2) * T / 2
            var line = Path()
            if mirrorMode == .topBottom { line.move(to: CGPoint(x: -origin.x, y: a)); line.addLine(to: CGPoint(x: worldSize.width - origin.x, y: a)) }
            else { line.move(to: CGPoint(x: a, y: -origin.y)); line.addLine(to: CGPoint(x: a, y: worldSize.height - origin.y)) }
            ctx.stroke(line, with: .color(.cyan.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: [8, 5]))
        }

        // shape being painted (+ its mirror image, fainter)
        let mirrorTiles = mirroring ? Mirror.tiles(pendingShape, mode: mirrorMode, axis2: mirrorAxis2).subtracting(pendingShape) : []
        for (set, alpha) in [(pendingShape, 1.0), (mirrorTiles, 0.45)] {
            for t in set {
                let r = CGRect(x: CGFloat(t.x) * T, y: CGFloat(t.y) * T, width: T, height: T)
                ctx.fill(Path(r), with: .color(.accentColor.opacity(0.35 * alpha)))
                ctx.stroke(Path(r.insetBy(dx: 0.5, dy: 0.5)), with: .color(.accentColor.opacity(0.8 * alpha)), lineWidth: 1)
            }
        }

        // doors
        for d in ship.doors {
            let (a, b) = ship.doorRooms(d)
            let airlock = a == nil || b == nil
            let r = d.vertical
                ? CGRect(x: CGFloat(d.x) * T - 3, y: CGFloat(d.y) * T + 6, width: 6, height: T - 12)
                : CGRect(x: CGFloat(d.x) * T + 6, y: CGFloat(d.y) * T - 3, width: T - 12, height: 6)
            let color: Color = airlock ? Color(red: 0.9, green: 0.35, blue: 0.25) : Color(red: 0.95, green: 0.65, blue: 0.2)
            ctx.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(color))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 1.5), with: .color(.black), lineWidth: 1)
            if selection == .door(d.id) { ctx.stroke(Path(r.insetBy(dx: -3, dy: -3)), with: .color(.accentColor), lineWidth: 2) }
        }

        // starting crew at their stations
        let placement = CrewPlacement.resolve(ship)
        var perRoom: [UUID: Int] = [:]
        for (k, st) in placement.landsAt.enumerated() {
            guard let st, let sys = ship.systems.first(where: { $0.kind == st }), let room = ship.room(id: sys.roomID) else { continue }
            let n = perRoom[room.id, default: 0]; perRoom[room.id] = n + 1
            let rr = rect(room)
            let c = CGRect(x: rr.minX + 4 + CGFloat(n) * 14, y: rr.minY + 4, width: 12, height: 12)
            ctx.fill(Path(ellipseIn: c), with: .color(speciesColor(placement.order[k])))
            ctx.stroke(Path(ellipseIn: c), with: .color(.black), lineWidth: 1.5)
        }

        // custom engine markers (and their mirrored twins)
        if case .generated(let hp) = ship.art, hp.engineLayout == .custom {
            let midY = ship.gridBounds.map { CGFloat($0.minY + $0.maxY) * T / 2 } ?? 0
            for e in hp.customEngines {
                let sel = selection == .engine(e.id)
                var pts = [(CGPoint(x: e.x, y: e.y), true)]
                if hp.symmetricEngines, abs(2 * midY - CGFloat(e.y) - CGFloat(e.y)) > 6 { pts.append((CGPoint(x: CGFloat(e.x), y: 2 * midY - CGFloat(e.y)), false)) }
                for (p, real) in pts {
                    let r = CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)
                    ctx.fill(Path(ellipseIn: r), with: .color(real ? (sel ? .accentColor : .orange) : .orange.opacity(0.35)))
                    ctx.stroke(Path(ellipseIn: r), with: .color(.black), lineWidth: 1.5)
                    var fl = ctx.resolve(Image(systemName: "flame.fill")); fl.shading = .color(.black)
                    ctx.draw(fl, in: r.insetBy(dx: 3.5, dy: 3.5))
                }
            }
        }

        // mounts
        for (i, m) in ship.mounts.enumerated() {
            let c = CGPoint(x: m.x, y: m.y)
            var tri = Path()
            tri.move(to: CGPoint(x: c.x + 14, y: c.y)); tri.addLine(to: CGPoint(x: c.x - 8, y: c.y - 8))
            tri.addLine(to: CGPoint(x: c.x - 8, y: c.y + 8)); tri.closeSubpath()
            let sel = selection == .mount(m.id)
            ctx.fill(tri, with: .color(sel ? .accentColor : Color(red: 1, green: 0.85, blue: 0.3)))
            ctx.stroke(tri, with: .color(.black), lineWidth: 1.5)
            ctx.draw(Text("\(i + 1)").font(.system(size: 8, weight: .bold)).foregroundColor(.black), at: CGPoint(x: c.x - 1, y: c.y))
        }

        // in-progress room
        if case .creating(let s, let e) = drag {
            let room = Room(x: min(s.x, e.x), y: min(s.y, e.y), w: abs(e.x - s.x) + 1, h: abs(e.y - s.y) + 1)
            var previews = [(room, 1.0)]
            if mirrorMode != .off {
                let m = Mirror.room(room, mode: mirrorMode, axis2: mirrorAxis2)
                if !m.overlaps(room) { previews.append((m, 0.5)) }
            }
            for (pr, alpha) in previews {
                let r = rect(pr)
                ctx.fill(Path(r), with: .color(.accentColor.opacity(0.25 * alpha)))
                ctx.stroke(Path(r), with: .color(.accentColor.opacity(alpha)), lineWidth: 2)
            }
        }

        // door hover hint
        if tool == .door, let h = hoverPoint {
            let e = nearestEdge(h)
            let r = e.vertical
                ? CGRect(x: CGFloat(e.x) * T - 3, y: CGFloat(e.y) * T + 6, width: 6, height: T - 12)
                : CGRect(x: CGFloat(e.x) * T + 6, y: CGFloat(e.y) * T - 3, width: T - 12, height: 6)
            ctx.stroke(Path(r.insetBy(dx: -2, dy: -2)), with: .color(.white.opacity(0.7)), lineWidth: 1.5)
        }
    }

    /// Wall segments shared by two pieces of the same shaped room.
    private func internalJoins() -> [(CGPoint, CGPoint)] {
        var out: [(CGPoint, CGPoint)] = []
        let grouped = ship.rooms.filter { $0.groupID != nil }
        for (i, a) in grouped.enumerated() {
            for b in grouped[(i + 1)...] where a.groupID == b.groupID {
                if a.x + a.w == b.x || b.x + b.w == a.x {
                    let x = CGFloat(a.x + a.w == b.x ? b.x : a.x) * T
                    let lo = max(a.y, b.y), hi = min(a.y + a.h, b.y + b.h)
                    if hi > lo { out.append((CGPoint(x: x, y: CGFloat(lo) * T + 3), CGPoint(x: x, y: CGFloat(hi) * T - 3))) }
                } else if a.y + a.h == b.y || b.y + b.h == a.y {
                    let y = CGFloat(a.y + a.h == b.y ? b.y : a.y) * T
                    let lo = max(a.x, b.x), hi = min(a.x + a.w, b.x + b.w)
                    if hi > lo { out.append((CGPoint(x: CGFloat(lo) * T + 3, y: y), CGPoint(x: CGFloat(hi) * T - 3, y: y))) }
                }
            }
        }
        return out
    }

    // MARK: interaction

    private func nearestEdge(_ w: CGPoint) -> (x: Int, y: Int, vertical: Bool) {
        let fx = w.x / T, fy = w.y / T
        let tx = Int(floor(fx)), ty = Int(floor(fy))
        let dl = fx - CGFloat(tx), dt = fy - CGFloat(ty)
        let candidates: [(CGFloat, (Int, Int, Bool))] = [
            (dl, (tx, ty, true)), (1 - dl, (tx + 1, ty, true)), (dt, (tx, ty, false)), (1 - dt, (tx, ty + 1, false)),
        ]
        let best = candidates.min { $0.0 < $1.0 }!.1
        return (best.0, best.1, best.2)
    }

    private func roomAt(_ w: CGPoint) -> Room? { ship.rooms.first { rect($0).contains(w) } }

    private func engineAt(_ w: CGPoint) -> EnginePlacement? {
        guard case .generated(let p) = ship.art else { return nil }
        return p.customEngines.first { hypot(CGFloat($0.x) - w.x, CGFloat($0.y) - w.y) < 12 }
    }

    private func mountAt(_ w: CGPoint) -> WeaponMount? {
        ship.mounts.first { hypot(CGFloat($0.x) - w.x, CGFloat($0.y) - w.y) < 14 }
    }

    private func doorAt(_ w: CGPoint) -> Door? {
        let e = nearestEdge(w)
        let fx = w.x / T, fy = w.y / T
        let dist = e.vertical ? abs(fx - CGFloat(e.x)) : abs(fy - CGFloat(e.y))
        guard dist < 0.22 else { return nil }
        return ship.doors.first { $0.x == e.x && $0.y == e.y && $0.vertical == e.vertical }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let w = toWorld(v.location)
                if drag == .none { begin(at: toWorld(v.startLocation)) }
                update(to: w)
            }
            .onEnded { v in
                end(at: toWorld(v.location), moved: hypot(v.translation.width, v.translation.height) > 3)
            }
    }

    private func begin(at w: CGPoint) {
        let base = ship
        switch tool {
        case .select:
            if let m = mountAt(w) { selection = .mount(m.id); drag = .movingMount(id: m.id, grab: CGPoint(x: w.x - CGFloat(m.x), y: w.y - CGFloat(m.y)), base: base); return }
            if let d = doorAt(w) { selection = .door(d.id); drag = .ignored; return }
            if let r = roomAt(w), NSEvent.modifierFlags.contains(.shift) {
                // Shift-click: build a set of rooms to join
                if multiSelect.isEmpty, case .room(let cur) = selection, cur != r.id { multiSelect.insert(cur) }
                let unit = r.groupID.map { g in Set(ship.groupMembers(g).map(\.id)) } ?? [r.id]
                if multiSelect.isDisjoint(with: unit) { multiSelect.insert(r.id) } else { multiSelect.subtract(unit) }
                selection = .room(r.id)
                drag = .ignored
                return
            }
            multiSelect = []
            if let r = roomAt(w) {
                selection = .room(r.id)
                let rr = rect(r)
                if r.groupID == nil && w.x > rr.maxX - 10 && w.y > rr.maxY - 10 { drag = .resizingRoom(id: r.id, base: base) }
                else { drag = .movingRoom(id: r.id, startTile: tile(w), base: base) }
                return
            }
            selection = .none; drag = .ignored
        case .room:
            if let r = roomAt(w) { selection = .room(r.id); drag = .movingRoom(id: r.id, startTile: tile(w), base: base) }
            else { let t = tile(w); drag = .creating(start: t, current: t) }
        case .door:
            drag = .ignored
        case .mount:
            if let m = mountAt(w) {
                selection = .mount(m.id)
                drag = .movingMount(id: m.id, grab: CGPoint(x: w.x - CGFloat(m.x), y: w.y - CGFloat(m.y)), base: base)
            } else { drag = .ignored }
        case .art:
            drag = .movingArt(startWorld: w, base: base)
        case .engine:
            if let e = engineAt(w) {
                selection = .engine(e.id)
                drag = .movingEngine(id: e.id, grab: CGPoint(x: w.x - CGFloat(e.x), y: w.y - CGFloat(e.y)), base: base)
            } else { drag = .ignored }
        case .shape:
            let erase = NSEvent.modifierFlags.contains(.option) || pendingShape.contains(Tile(tile(w).x, tile(w).y))
            drag = .painting(erase: erase)
        }
    }

    private func update(to w: CGPoint) {
        switch drag {
        case .creating(let s, _):
            drag = .creating(start: s, current: tile(w))
        case .movingRoom(let id, let st, let base):
            var s = base
            let t = tile(w)
            if s.moveRoomOrGroup(id: id, dx: t.x - st.x, dy: t.y - st.y) { draft = s } else if draft == nil { draft = base }
        case .resizingRoom(let id, let base):
            var s = base
            guard let i = s.rooms.firstIndex(where: { $0.id == id }) else { return }
            let t = tile(w)
            var r = s.rooms[i]
            r.w = max(1, t.x - r.x + 1); r.h = max(1, t.y - r.y + 1)
            if !s.rooms.contains(where: { $0.id != id && $0.overlaps(r) }) {
                s.rooms[i] = r
                s.pruneDanglingDoors()
                s.refreshInteriors(catalog: catalog)
                draft = s
            }
        case .movingMount(let id, let grab, let base):
            var s = base
            if let i = s.mounts.firstIndex(where: { $0.id == id }) {
                s.mounts[i].x = Int((w.x - grab.x).rounded()); s.mounts[i].y = Int((w.y - grab.y).rounded())
                draft = s
            }
        case .movingEngine(let id, let grab, let base):
            var s = base
            if case .generated(var p) = s.art, let i = p.customEngines.firstIndex(where: { $0.id == id }) {
                p.customEngines[i].x = Int((w.x - grab.x).rounded()); p.customEngines[i].y = Int((w.y - grab.y).rounded())
                s.art = .generated(p); draft = s
            }
        case .painting(let erase):
            let t = tile(w), k = Tile(t.x, t.y)
            if erase { pendingShape.remove(k) }
            else if ship.roomIndex(atTile: t.x, t.y) == nil { pendingShape.insert(k) }
        case .movingArt(let start, let base):
            var s = base
            if case .imported(var a) = s.art {
                a.x += Int((w.x - start.x).rounded()); a.y += Int((w.y - start.y).rounded())
                s.art = .imported(a)
                draft = s
            }
        default: break
        }
    }

    private func end(at w: CGPoint, moved: Bool) {
        defer { drag = .none }
        switch drag {
        case .creating(let a, let b):
            var s = ship
            let r = Room(x: min(a.x, b.x), y: min(a.y, b.y), w: abs(b.x - a.x) + 1, h: abs(b.y - a.y) + 1)
            guard !s.rooms.contains(where: { $0.overlaps(r) }) else { return }
            s.rooms.append(r)
            if mirrorMode != .off {
                let m = Mirror.room(r, mode: mirrorMode, axis2: mirrorAxis2)
                if m.overlaps(r) {
                    // the mirror overlaps the original: grow it into one symmetric room instead
                    let i = s.rooms.count - 1
                    let x0 = min(r.x, m.x), y0 = min(r.y, m.y)
                    let grown = Room(id: r.id, x: x0, y: y0, w: max(r.x + r.w, m.x + m.w) - x0, h: max(r.y + r.h, m.y + m.h) - y0)
                    if !s.rooms.dropLast().contains(where: { $0.overlaps(grown) }) { s.rooms[i] = grown }
                } else if !s.rooms.contains(where: { $0.overlaps(m) }) {
                    s.rooms.append(m)
                }
            }
            selection = .room(r.id)
            commit(s)
        case .movingRoom, .resizingRoom, .movingMount, .movingArt, .movingEngine:
            if let d = draft { commit(d) }
        case .painting:
            break
        case .ignored:
            if tool == .door {
                var s = ship
                let e = nearestEdge(w)
                s.toggleDoor(x: e.x, y: e.y, vertical: e.vertical)
                commit(s)
            } else if tool == .engine, !moved, engineAt(w) == nil, case .generated(var p) = ship.art {
                var s = ship
                if p.engineLayout != .custom { p.engineLayout = .custom }
                let e = EnginePlacement(x: Int(w.x.rounded()), y: Int(w.y.rounded()))
                p.customEngines.append(e)
                s.art = .generated(p)
                selection = .engine(e.id)
                commit(s)
            } else if tool == .mount, !moved, mountAt(w) == nil {
                var s = ship
                let gb = s.gridBounds
                let mid = gb.map { CGFloat($0.minY + $0.maxY) * T / 2 } ?? 0
                let m = WeaponMount(x: Int(w.x.rounded()), y: Int(w.y.rounded()), rotate: true,
                                    mirror: w.y < mid, slide: w.y < mid ? .up : .down)
                s.mounts.append(m)
                selection = .mount(m.id)
                commit(s)
            }
        case .none: break
        }
        draft = nil
    }
}

/// Interior room images from the game, cached by name.
enum InteriorCache {
    private static var cache: [String: CGImage] = [:]
    static func image(_ name: String, _ catalog: GameCatalog) -> CGImage? {
        if let c = cache[name] { return c }
        guard let d = catalog.data("img/ship/interior/\(name).png"), let img = PNG.image(d) else { return nil }
        cache[name] = img
        return img
    }
}

/// Transformed weapon sprites, cached per weapon + orientation.
enum WeaponSpriteCache {
    private static var cache: [String: CGImage] = [:]
    static func image(_ weapon: String, _ m: WeaponMount, _ catalog: GameCatalog) -> CGImage? {
        let key = "\(weapon)|\(m.rotate)|\(m.mirror)"
        if let c = cache[key] { return c }
        guard let art = catalog.weaponArt(forWeapon: weapon) else { return nil }
        let img = art.transformed(for: m)
        cache[key] = img
        return img
    }
}

func speciesColor(_ s: String) -> Color {
    switch s {
    case "human": return Color(red: 0.93, green: 0.78, blue: 0.62)
    case "engi": return Color(red: 0.55, green: 0.85, blue: 0.35)
    case "mantis": return Color(red: 0.75, green: 0.9, blue: 0.3)
    case "rock": return Color(red: 0.8, green: 0.45, blue: 0.2)
    case "slug": return Color(red: 0.7, green: 0.5, blue: 0.85)
    case "energy": return Color(red: 0.95, green: 0.95, blue: 0.4)
    case "crystal": return Color(red: 0.5, green: 0.75, blue: 1)
    case "anaerobic": return Color(red: 0.6, green: 0.62, blue: 0.68)
    default: return .white
    }
}

extension SystemKind {
    var symbol: String {
        switch self {
        case .pilot: return "steeringwheel"
        case .doors: return "door.left.hand.closed"
        case .sensors: return "eye"
        case .medbay: return "cross.case"
        case .clonebay: return "person.2"
        case .oxygen: return "wind"
        case .shields: return "shield"
        case .engines: return "flame"
        case .weapons: return "scope"
        case .drones: return "antenna.radiowaves.left.and.right"
        case .teleporter: return "arrow.up.and.down.circle"
        case .cloaking: return "eye.slash"
        case .artillery: return "burst"
        case .battery: return "battery.100"
        case .mind: return "brain.head.profile"
        case .hacking: return "network"
        }
    }
    var shortName: String {
        switch self {
        case .pilot: return "Pilot"
        case .clonebay: return "Clone"
        case .drones: return "Drones"
        case .teleporter: return "Telep."
        case .battery: return "Battery"
        case .mind: return "Mind"
        default: return displayName
        }
    }
}
