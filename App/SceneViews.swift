import SwiftUI
import ShipwrightCore

/// Builds a ShipScene off the main thread whenever the ship changes.
@MainActor
final class SceneModel: ObservableObject {
    @Published var scene: ShipScene?
    @Published var building = false
    private var task: Task<Void, Never>?

    func build(_ ship: Ship, catalog: GameCatalog?, slide: Int) {
        task?.cancel()
        building = true
        task = Task {
            let s = await Task.detached(priority: .userInitiated) { ShipScene(ship: ship, catalog: catalog, slideDistance: slide) }.value
            if !Task.isCancelled { scene = s; building = false }
        }
    }
}

/// Plays pre-rendered frames; holds the last frame when `loop` is false.
struct FramePlayer: View {
    let frames: [CGImage]
    let fps: Double
    let loop: Bool
    let start: Date
    let zoom: CGFloat
    var onFrame: ((Int) -> Void)? = nil

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps)) { ctx in
            let raw = Int(ctx.date.timeIntervalSince(start) * fps)
            let i = loop ? raw % max(1, frames.count) : min(raw, frames.count - 1)
            SceneImage(image: frames[max(0, i)], zoom: zoom)
        }
    }
}

struct SceneImage: View {
    let image: CGImage
    let zoom: CGFloat
    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: CGFloat(image.width) * zoom, height: CGFloat(image.height) * zoom)
                .padding(20)
        }
        .defaultScrollAnchor(.center)
    }
}

// MARK: - Exterior

struct ExteriorView: View {
    @EnvironmentObject var app: AppModel
    let ship: Ship
    let zoom: CGFloat
    let animateToken: Int
    @AppStorage("slidePreviewDistance") private var slide = WeaponPreview.defaultSlideDistance
    @StateObject private var model = SceneModel()
    @State private var showShield = false
    @State private var showCloak = false
    @State private var loop = false
    @State private var frames: [CGImage] = []
    @State private var playStart: Date?
    @State private var still: CGImage?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.1)
                if let start = playStart, !frames.isEmpty {
                    FramePlayer(frames: frames, fps: 12, loop: loop, start: start, zoom: zoom)
                } else if let still {
                    SceneImage(image: still, zoom: zoom)
                } else {
                    ProgressView("Building ship…")
                }
            }
            Divider()
            HStack(spacing: 14) {
                Button { animate() } label: {
                    Label(playStart == nil ? "Animate Weapons" : "Replay", systemImage: "play.fill")
                }
                .disabled(model.scene?.weapons.isEmpty ?? true)
                if playStart != nil { Button("Stop") { playStart = nil } }
                Toggle("Loop", isOn: $loop)
                Divider().frame(height: 16)
                Toggle("Shield bubble", isOn: $showShield)
                Toggle("Cloaked", isOn: $showCloak)
                Spacer()
                Text("Exterior: how the ship looks in game, rooms hidden. Weapons slide out, charge, fire and retract.")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
        }
        .task(id: ExteriorKey(ship: ship, slide: slide, catalog: app.catalog != nil)) { model.build(ship, catalog: app.catalog, slide: slide) }
        .onChange(of: model.scene?.frame) { _, _ in refresh() }
        .onChange(of: showShield) { _, _ in refresh() }
        .onChange(of: showCloak) { _, _ in refresh() }
        .onChange(of: animateToken) { _, _ in animate() }
        .onAppear { if animateToken > 0 { pendingAnimate = true } }
    }

    @State private var pendingAnimate = false

    private struct ExteriorKey: Hashable { var ship: Ship; var slide: Int; var catalog: Bool }

    private func refresh() {
        guard let sc = model.scene else { return }
        let sh = showShield, cl = showCloak
        still = sc.exterior(shield: sh, cloak: cl)
        if playStart != nil || pendingAnimate { pendingAnimate = false; animate() }
    }

    private func animate() {
        guard let sc = model.scene else { pendingAnimate = true; return }
        let sh = showShield, cl = showCloak
        Task {
            let f = await Task.detached(priority: .userInitiated) {
                sc.weaponAnimation().map { sc.exterior(weapons: $0, shield: sh, cloak: cl) }
            }.value
            frames = f
            playStart = Date()
        }
    }
}

// MARK: - Destruction

struct DestructionView: View {
    @EnvironmentObject var app: AppModel
    let ship: Ship
    let zoom: CGFloat
    let playToken: Int
    @StateObject private var model = SceneModel()
    @State private var frames: [CGImage] = []
    @State private var playStart = Date()
    @State private var speed = 1.0

    private let fps = 20.0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.1)
                if frames.isEmpty {
                    ProgressView("Blowing it up…")
                } else {
                    FramePlayer(frames: frames, fps: fps * speed, loop: false, start: playStart, zoom: zoom)
                }
            }
            Divider()
            HStack(spacing: 14) {
                Button { playStart = Date() } label: { Label("Replay", systemImage: "arrow.counterclockwise") }
                    .disabled(frames.isEmpty)
                Text("Speed").fixedSize()
                Picker("Speed", selection: $speed) {
                    Text("¼×").tag(0.25); Text("½×").tag(0.5); Text("1×").tag(1.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 130)
                Spacer()
                Text("Explosions, then the six wreckage pieces fly apart using the layout's explosion data (weapons ride with their piece). Timing is approximate.")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
        }
        .task(id: ship) { model.build(ship, catalog: app.catalog, slide: WeaponPreview.defaultSlideDistance) }
        .onChange(of: model.scene?.frame) { _, _ in render() }
        .onChange(of: speed) { _, _ in playStart = Date() }
        .onChange(of: playToken) { _, _ in playStart = Date() }
    }

    private func render() {
        guard let sc = model.scene else { return }
        let rate = fps
        Task {
            let f = await Task.detached(priority: .userInitiated) { sc.destructionFrames(fps: rate) }.value
            frames = f
            playStart = Date()
        }
    }
}
