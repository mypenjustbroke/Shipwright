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
            ("setup", AnyView(SetupView(document: .constant(ShipDocument()))), CGSize(width: 520, height: 420)),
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

        for (name, view, size) in shots {
            let host = NSHostingView(rootView: view.environmentObject(app).preferredColorScheme(.dark))
            host.frame = CGRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: size.width, height: size.height),
                               styleMask: [.titled], backing: .buffered, defer: false)
            win.appearance = NSAppearance(named: .darkAqua)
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

    var body: some View {
        EditorView(document: $doc, initialTab: tab, initialSelection: selectFirstRoom ? doc.ship.rooms.dropFirst(6).first.map { .room($0.id) } : nil)
    }
}
