import SwiftUI
import ShipwrightCore

/// Loadout ▸ close-ups of each weapon on its mount, retracted (unpowered) vs extended (powered + charged).
struct WeaponPreviewSection: View {
    @EnvironmentObject var app: AppModel
    let ship: Ship
    let preview: Preview?
    @AppStorage("slidePreviewDistance") private var slide = WeaponPreview.defaultSlideDistance
    @State private var shots: [Int: (retracted: CGImage, extended: CGImage)] = [:]
    @State private var hidden: [Int: Double] = [:]
    @State private var playing: Set<Int> = []
    @State private var loops: [Int: [CGImage]] = [:]

    private struct Key: Hashable {
        var weapons: [String], mounts: [WeaponMount], slide: Int
        var hull: [Int]   // hull identity: x, y, w, h
    }

    var body: some View {
        Section {
            if app.catalog == nil {
                Text("Load FTL's game data (Settings) to preview weapons.").foregroundStyle(.secondary)
            } else if ship.weapons.isEmpty {
                Text("Add a weapon to preview it.").foregroundStyle(.secondary)
            } else {
                ForEach(ship.weapons.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Mount \(i + 1) — \(app.catalog?.weapon(ship.weapons[i])?.title ?? ship.weapons[i])")
                                .font(.callout.weight(.medium))
                            Spacer()
                            if i < ship.mounts.count {
                                Button { toggle(i) } label: {
                                    Label(playing.contains(i) ? "Stop" : "Animate", systemImage: playing.contains(i) ? "stop.fill" : "play.fill")
                                }
                                .controlSize(.small)
                                .help("Loop: resting → slides out when powered → charges → fires → slides back")
                            }
                        }
                        if i >= ship.mounts.count {
                            Label("No mount for this weapon — add one on the Hull tab.", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        } else if playing.contains(i) {
                            if let frames = loops[i], !frames.isEmpty {
                                AnimatedWeapon(frames: frames)
                            } else {
                                ProgressView().controlSize(.small)
                            }
                        } else if let pair = shots[i] {
                            HStack(alignment: .top, spacing: 10) {
                                shot(pair.retracted, "Retracted", "unpowered")
                                shot(pair.extended, "Extended", slideLabel(ship.mounts[i].slide))
                            }
                            if let h = hidden[i], h > 0.6 {
                                Label("\(Int(h * 100))% of this weapon stays under the hull even when powered — FTL draws weapons beneath the hull, so it'll barely show. Move mount \(i + 1) out to the hull edge (Hull tab ▸ Weapon mounts, or drag it with the Mounts tool).",
                                      systemImage: "eye.slash")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                }
                HStack {
                    Button(playing.isEmpty ? "Animate All" : "Stop All") {
                        if playing.isEmpty { ship.weapons.indices.filter { $0 < ship.mounts.count }.forEach { toggle($0) } }
                        else { playing = [] }
                    }
                    .controlSize(.small)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Slider(value: Binding(get: { Double(slide) }, set: { slide = Int($0) }), in: 0...40, step: 1) {
                        Text("Slide: \(slide) px")
                    }
                    Text("How far a powered weapon slides out. FTL doesn't publish the exact distance, so this is an approximation — the direction comes from each mount's “Slides out” setting.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: { header("Weapon preview") }
        .task(id: key) { loops = [:]; await render(); await renderLoops() }
    }

    private func toggle(_ i: Int) {
        if playing.contains(i) { playing.remove(i) } else {
            playing.insert(i)
            Task { await renderLoops() }
        }
    }

    /// Build animation loops for the weapons currently playing (cached until the ship changes).
    private func renderLoops() async {
        guard let catalog = app.catalog, let p = preview else { return }
        let todo = playing.filter { loops[$0] == nil }
        guard !todo.isEmpty else { return }
        let snapshot = ship, dist = slide
        let hull = (image: p.hull, x: p.x, y: p.y, floor: p.floor, fx: p.fx, fy: p.fy)
        let result = await Task.detached(priority: .userInitiated) { () -> [Int: [CGImage]] in
            var out: [Int: [CGImage]] = [:]
            for i in todo { out[i] = WeaponPreview.animationFrames(ship: snapshot, catalog: catalog, index: i, hull: hull, slideDistance: dist) }
            return out
        }.value
        if !Task.isCancelled { loops.merge(result) { $1 } }
    }

    private var key: Key {
        Key(weapons: ship.weapons, mounts: ship.mounts, slide: slide,
            hull: preview.map { [$0.x, $0.y, $0.hull.width, $0.hull.height] } ?? [])
    }

    private func slideLabel(_ s: MountSlide) -> String {
        s == .no ? "powered, doesn't slide" : "powered, slides \(s.rawValue)"
    }

    private func shot(_ img: CGImage, _ title: String, _ caption: String) -> some View {
        VStack(spacing: 3) {
            Image(decorative: img, scale: 1)
                .interpolation(.none)
                .resizable().scaledToFit()
                .frame(maxWidth: 170, maxHeight: 120)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary.opacity(0.3)))
            Text(title).font(.caption.weight(.semibold))
            Text(caption).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func render() async {
        guard let catalog = app.catalog, let p = preview else { shots = [:]; return }
        let snapshot = ship, dist = slide
        let hull = (image: p.hull, x: p.x, y: p.y, floor: p.floor, fx: p.fx, fy: p.fy)
        let result = await Task.detached(priority: .userInitiated) { () -> [Int: (CGImage, CGImage)] in
            var out: [Int: (CGImage, CGImage)] = [:]
            for i in snapshot.weapons.indices where i < snapshot.mounts.count {
                if let r = WeaponPreview.render(ship: snapshot, catalog: catalog, index: i, extended: false, hull: hull, slideDistance: dist),
                   let e = WeaponPreview.render(ship: snapshot, catalog: catalog, index: i, extended: true, hull: hull, slideDistance: dist) {
                    out[i] = (r, e)
                }
            }
            return out
        }.value
        if !Task.isCancelled { shots = result.mapValues { (retracted: $0.0, extended: $0.1) } }
        let hiddenResult = await Task.detached(priority: .utility) { () -> [Int: Double] in
            var out: [Int: Double] = [:]
            for i in snapshot.weapons.indices where i < snapshot.mounts.count {
                if let art = catalog.weaponArt(forWeapon: snapshot.weapons[i]) {
                    out[i] = WeaponPreview.hiddenFraction(art, mount: snapshot.mounts[i], hull: hull.image, hullX: hull.x, hullY: hull.y, slideDistance: dist)
                }
            }
            return out
        }.value
        if !Task.isCancelled { hidden = hiddenResult }
    }
}

/// Plays a frame loop at FTL-ish speed with crisp pixels.
struct AnimatedWeapon: View {
    let frames: [CGImage]
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12)) { ctx in
            let i = Int(ctx.date.timeIntervalSince(start) * 12) % frames.count
            VStack(spacing: 3) {
                Image(decorative: frames[i], scale: 1)
                    .interpolation(.none)
                    .resizable().scaledToFit()
                    .frame(maxWidth: 340, maxHeight: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary.opacity(0.3)))
                Text(phase(i)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    /// Rough label for the current part of the loop.
    private func phase(_ i: Int) -> String {
        let n = frames.count
        if i < 6 { return "Resting (unpowered)" }
        if i < 12 { return "Powering up — sliding out" }
        if i >= n - 6 { return "Depowered — sliding back" }
        if i >= n - 10 { return "Cooling down" }
        return "Charging / firing"
    }
}
