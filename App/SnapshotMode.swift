import SwiftUI
import AppKit
import ShipwrightCore

/// Headless UI verification: `SHIPWRIGHT_SNAPSHOT=/out/dir Shipwright` renders the main views in
/// off-screen windows, writes PNGs, and exits — without ever showing or activating the app.
enum SnapshotMode {
    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["SHIPWRIGHT_SNAPSHOT"] else { return }
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        NSApplication.shared.setActivationPolicy(.prohibited)
        MainActor.assumeIsolated { run(out) }
        exit(0)
    }

    @MainActor
    private static func run(_ out: URL) {
        let app = AppModel.shared
        spin(until: { app.catalog != nil || app.loadError != nil }, timeout: 20)
        let catalog = app.catalog

        var generated = ShipDocument()
        generated.needsSetup = false
        generated.ship = Ship.starter(slot: "PLAYER_SHIP_CIRCLE", catalog: catalog)
        generated.ship.name = "The Stiletto"
        generated.ship.art = .generated(HullParams(style: .engi, nose: 0, tail: 0, fins: 0, pods: 0))
        generated.ship.weapons = ["LASER_BURST_3", "MISSILES_2_PLAYER", "BOMB_BREACH_1"].filter { catalog?.weapon($0) != nil }
        generated.ship.crew = [CrewEntry(species: "crystal", count: 1, station: .pilot),
                               CrewEntry(species: "engi", count: 1, station: .weapons),
                               CrewEntry(species: "rock", count: 2)]
        generated.ship.systems.indices.forEach { if generated.ship.systems[$0].kind == .weapons { generated.ship.systems[$0].power = 4 } }

        var shots: [(String, AnyView, CGSize)] = [
            ("editor_generated", AnyView(EditorHarness(doc: generated, tab: .hull)), CGSize(width: 1400, height: 820)),
            ("editor_systems", AnyView(EditorHarness(doc: generated, tab: .rooms, selectFirstRoom: true)), CGSize(width: 1400, height: 820)),
            ("editor_loadout", AnyView(EditorHarness(doc: generated, tab: .loadout)), CGSize(width: 1400, height: 1500)),
            ("editor_check", AnyView(EditorHarness(doc: generated, tab: .check)), CGSize(width: 1400, height: 820)),
            ("setup", AnyView(SetupView(document: .constant(ShipDocument()))), CGSize(width: 520, height: 640)),
            ("settings", AnyView(SettingsView()), CGSize(width: 560, height: 420)),
        ]
        if let c = catalog, let kestrel = try? ShipImporter.importShip("PLAYER_SHIP_HARD", from: c) {
            var d = ShipDocument(); d.needsSetup = false; d.ship = kestrel
            shots.append(("editor_imported_kestrel", AnyView(EditorHarness(doc: d, tab: .ship)), CGSize(width: 1400, height: 820)))
        }
        shots.append(("editor_customize", AnyView(EditorHarness(doc: generated, tab: .customize)), CGSize(width: 1400, height: 1000)))
        let looks: [(String, HullStyle, (inout HullLook) -> Void)] = [
            ("look_fed_plain", .federation, { _ in }),
            ("look_pirate_weathered", .pirate, { $0.weathering = .heavy; $0.emblem = .skull; $0.registration = "D-761"; $0.greebles = .heavy }),
            ("look_crystal_chunky", .crystal, { $0.render = .pixel2; $0.windows = .heavy; $0.emblem = .star }),
            ("look_mantis_rails", .mantis, { $0.stripe = .double; $0.panelLines = .heavy }),
        ]
        for (name, style, tweak) in looks {
            var d = generated
            var look = HullLook(); tweak(&look)
            d.ship.art = .generated(HullParams(style: style, nose: name.count % 3, tail: name.count % 3, fins: 1, pods: name == "look_mantis_rails" ? 2 : 1, look: look))
            shots.append((name, AnyView(EditorHarness(doc: d, tab: .hull)), CGSize(width: 1400, height: 820)))
        }

        // the user's arch as one shaped room, with hull-shape options
        do {
            var arch = Ship(targetSlot: "PLAYER_SHIP_CIRCLE")
            var tiles = Set<Tile>()
            for x in 0..<10 { for y in 0..<2 { tiles.insert(Tile(x, y)) } }
            for y in 2..<5 { for x in [0, 1, 8, 9] { tiles.insert(Tile(x, y)) } }
            if let id = try? arch.makeShapedRoom(tiles) { arch.assign(.weapons, toRoom: id, catalog: catalog) }
            let pilot = Room(x: 10, y: 1, w: 1, h: 2); arch.rooms.append(pilot); arch.assign(.pilot, toRoom: pilot.id, catalog: catalog)
            arch.doors.append(Door(x: 10, y: 1, vertical: true))
            let eng = Room(x: -2, y: 2, w: 2, h: 2); arch.rooms.append(eng); arch.assign(.engines, toRoom: eng.id, catalog: catalog)
            arch.doors.append(Door(x: 0, y: 3, vertical: true))
            arch.weaponSlots = 2; arch.autoPlaceMounts(.sides)
            for (name, contour, fill) in [("arch_rounded_open", HullContour.rounded, 0), ("arch_sloped_filled", .sloped, 95), ("arch_blocky_filled", .blocky, 95)] {
                var look = HullLook(); look.contour = contour; look.fillGaps = fill; look.slope = 26
                var d = ShipDocument(); d.needsSetup = false; d.ship = arch
                d.ship.art = .generated(HullParams(style: .federation, nose: 1, tail: 0, fins: 0, pods: 1, look: look))
                let sel = d.ship.rooms.first { $0.groupID != nil }.map { Selection.room($0.id) }
                shots.append((name, AnyView(EditorHarness(doc: d, tab: .rooms, selectRoom: sel)), CGSize(width: 1400, height: 820)))
            }
        }

        // Y-wing style: two long nacelle prongs, engines per prong
        do {
            var y = Ship(targetSlot: "PLAYER_SHIP_CIRCLE")
            let specs: [(Int, Int, Int, Int, SystemKind?)] = [(0, 0, 6, 1, .engines), (0, 4, 6, 1, .oxygen), (5, 1, 2, 3, .shields), (7, 1, 2, 3, .weapons), (9, 2, 1, 1, .pilot)]
            for (x, yy, w, h, k) in specs { let r = Room(x: x, y: yy, w: w, h: h); y.rooms.append(r); if let k { y.assign(k, toRoom: r.id, catalog: catalog) } }
            y.doors = [Door(x: 5, y: 1, vertical: false), Door(x: 5, y: 4, vertical: false), Door(x: 7, y: 2, vertical: true), Door(x: 9, y: 2, vertical: true)]
            y.weaponSlots = 2; y.autoPlaceMounts(.sides)
            let variants: [(String, Int, Amount)] = [("ywing_ion", 4, .heavy), ("ywing_bell", 3, .light), ("ywing_quad", 5, .none)]
            for (name, tail, plume) in variants {
                var p = HullParams(style: .rebel, nose: 0, tail: tail, fins: 1, pods: 1)
                p.engineLayout = .perProng; p.plume = plume; p.look.contour = .sloped
                var d = ShipDocument(); d.needsSetup = false; d.ship = y; d.ship.art = .generated(p)
                shots.append((name, AnyView(EditorHarness(doc: d, tab: .hull)), CGSize(width: 1400, height: 820)))
            }
        }

        // drawing a mirrored nacelle with the Shape tool
        do {
            var base = Ship(targetSlot: "PLAYER_SHIP_CIRCLE")
            let core = Room(x: 4, y: 0, w: 3, h: 4); base.rooms.append(core); base.assign(.shields, toRoom: core.id, catalog: catalog)
            let pending: Set<Tile> = [Tile(0, -2), Tile(1, -2), Tile(2, -2), Tile(3, -2), Tile(3, -1), Tile(3, 0)]
            var d = ShipDocument(); d.needsSetup = false; d.ship = base
            shots.append(("mirror_drawing", AnyView(MirrorHarness(doc: d, shape: pending)), CGSize(width: 1400, height: 820)))
        }

        // shift-selected rooms ready to join
        do {
            var d = generated
            let pick = Set(d.ship.rooms.filter { ($0.x, $0.y) == (2, 1) || ($0.x, $0.y) == (2, 3) }.map(\.id))
            shots.append(("join_selection", AnyView(JoinHarness(doc: d, pick: pick)), CGSize(width: 1400, height: 820)))
            _ = d.ship.rooms.count
            d.needsSetup = false
        }

        shots.append(("view_exterior", AnyView(ViewModeHarness(doc: generated, mode: .exterior)), CGSize(width: 1400, height: 820)))
        shots.append(("view_exterior_narrow", AnyView(ViewModeHarness(doc: generated, mode: .exterior)), CGSize(width: 1100, height: 700)))
        shots.append(("view_destruction", AnyView(ViewModeHarness(doc: generated, mode: .destruction)), CGSize(width: 1400, height: 820)))
        shots.append(("settings_shortcuts", AnyView(ShortcutsSettingsView().frame(width: 560, height: 900)), CGSize(width: 560, height: 900)))

        do {
            var p = HullParams(style: .pirate, nose: 1, tail: 0, fins: 0, pods: 1)
            p.look.weathering = .heavy
            var e = HullGenerator.pixelEmblem(from: .skull, style: .pirate); e.scale = 2
            p.look.customEmblem = e; p.look.emblem = .custom
            shots.append(("emblem_editor", AnyView(EmblemEditor(params: .constant(p))), CGSize(width: 760, height: 560)))
            var d = generated; d.ship.art = .generated(p)
            shots.append(("emblem_weathered_exterior", AnyView(ViewModeHarness(doc: d, mode: .exterior)), CGSize(width: 1400, height: 820)))
        }

        shots.append(("onboarding", AnyView(OnboardingView()), CGSize(width: 520, height: 430)))
        shots.append(("legal_terms", AnyView(LegalDocumentView(doc: .terms)), CGSize(width: 560, height: 480)))
        shots.append(("about", AnyView(AboutView().fixedSize()), CGSize(width: 400, height: 420)))

        for (name, view, size) in shots {
            let light = ProcessInfo.processInfo.environment["SHIPWRIGHT_SNAPSHOT_LIGHT"] != nil
            if let only = ProcessInfo.processInfo.environment["SHIPWRIGHT_SNAPSHOT_ONLY"], !name.hasPrefix(only) { continue }
            let host = NSHostingView(rootView: view.environmentObject(app).preferredColorScheme(light ? .light : .dark))
            host.frame = CGRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: size.width, height: size.height),
                               styleMask: [.titled], backing: .buffered, defer: false)
            win.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
            win.backgroundColor = .windowBackgroundColor
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            win.contentView = host
            win.orderBack(nil)          // off-screen; never key, never front
            spin(seconds: 1.5)
            host.layoutSubtreeIfNeeded()
            spin(seconds: 0.5)
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
            }
            win.orderOut(nil)
        }
    }

    @MainActor
    private static func spin(seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    @MainActor
    private static func spin(until done: () -> Bool, timeout: Double) {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
}

/// Hosts EditorView with local document state, optionally pre-selecting a tab.
private struct EditorHarness: View {
    @State var doc: ShipDocument
    var tab: InspectorTab
    var selectFirstRoom = false
    var selectRoom: Selection? = nil

    var body: some View {
        EditorView(document: $doc, initialTab: tab,
                   initialSelection: selectRoom ?? (selectFirstRoom ? doc.ship.rooms.dropFirst(6).first.map { .room($0.id) } : nil))
    }
}

private struct MirrorHarness: View {
    @State var doc: ShipDocument
    var shape: Set<Tile>
    var body: some View {
        EditorView(document: $doc, initialTab: .rooms, initialTool: .shape, initialShape: shape, initialMirror: .topBottom)
    }
}

private struct JoinHarness: View {
    @State var doc: ShipDocument
    var pick: Set<UUID>
    var body: some View { EditorView(document: $doc, initialTab: .rooms, initialMultiSelect: pick) }
}

private struct ViewModeHarness: View {
    // (destruction view reads/writes wreck settings through the document)
    @State var doc: ShipDocument
    var mode: ViewMode
    var body: some View { EditorView(document: $doc, initialTab: .loadout, initialViewMode: mode) }
}
