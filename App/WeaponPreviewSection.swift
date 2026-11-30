import SwiftUI
import ShipwrightCore

/// Loadout ▸ close-ups of each weapon on its mount, retracted (unpowered) vs extended (powered + charged).
struct WeaponPreviewSection: View {
    @EnvironmentObject var app: AppModel
    let ship: Ship
    let preview: Preview?
    @AppStorage("slidePreviewDistance") private var slide = WeaponPreview.defaultSlideDistance
    @State private var shots: [Int: (retracted: CGImage, extended: CGImage)] = [:]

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
                        Text("Mount \(i + 1) — \(app.catalog?.weapon(ship.weapons[i])?.title ?? ship.weapons[i])")
                            .font(.callout.weight(.medium))
                        if i >= ship.mounts.count {
                            Label("No mount for this weapon — add one on the Hull tab.", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        } else if let pair = shots[i] {
                            HStack(alignment: .top, spacing: 10) {
                                shot(pair.retracted, "Retracted", "unpowered")
                                shot(pair.extended, "Extended", slideLabel(ship.mounts[i].slide))
                            }
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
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
        .task(id: key) { await render() }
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
    }
}
