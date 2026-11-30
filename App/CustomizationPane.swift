import SwiftUI
import ShipwrightCore

/// Look & flair for generated hulls: style, pixel scale, colours, stripes, greebles, decals.
struct CustomizationPane: View {
    @Binding var ship: Ship
    @State private var showEmblemEditor = false

    var body: some View {
        if case .generated(let p) = ship.art {
            editor(p)
                .sheet(isPresented: $showEmblemEditor) {
                    EmblemEditor(params: Binding(get: {
                        if case .generated(let q) = ship.art { return q }; return p
                    }, set: { ship.art = .generated($0) }))
                }
        } else {
            Text("Customization applies to generated hulls. Switch the Hull tab's art to “Generated” to use it.")
                .foregroundStyle(.secondary)
        }
    }

    private func set(_ p: HullParams) { ship.art = .generated(p) }

    private func lookBinding<T>(_ p: HullParams, _ kp: WritableKeyPath<HullLook, T>) -> Binding<T> {
        Binding(get: { p.look[keyPath: kp] }, set: { var q = p; q.look[keyPath: kp] = $0; set(q) })
    }

    @ViewBuilder
    private func editor(_ p: HullParams) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(HullStyle.allCases) { style in
                    let hx = HullGenerator.paletteHexes(style)
                    Button {
                        var q = p; q.style = style; set(q)
                    } label: {
                        VStack(spacing: 4) {
                            HStack(spacing: 0) {
                                swatch(hx.hull); swatch(hx.accent); swatch(hx.glow)
                            }
                            .frame(height: 16)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                            Text(style.displayName).font(.caption)
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(p.style == style ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: p.style == style ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: { header("Style") }

        Section {
            Picker("Contour", selection: lookBinding(p, \.contour)) {
                ForEach(HullContour.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            if p.look.contour == .sloped {
                Slider(value: Binding(get: { Double(p.look.slope) }, set: { var q = p; q.look.slope = Int($0); set(q) }), in: 4...40, step: 2) {
                    Text("Slope size: \(p.look.slope) px")
                }
            }
            if p.look.contour != .rounded {
                Slider(value: Binding(get: { Double(p.look.softness) }, set: { var q = p; q.look.softness = Int($0); set(q) }), in: 0...20, step: 1) {
                    Text("Corner softness: \(p.look.softness == 0 ? "sharp" : "\(p.look.softness) px")")
                }
            }
            Slider(value: Binding(get: { Double(p.look.fillGaps) }, set: { var q = p; q.look.fillGaps = Int($0); set(q) }), in: 0...150, step: 5) {
                Text("Fill gaps: \(p.look.fillGaps == 0 ? "off" : "\(p.look.fillGaps * 2) px")")
            }
            HStack {
                Toggle("Custom hull thickness", isOn: Binding(get: { p.look.margin != nil },
                                                             set: { var q = p; q.look.margin = $0 ? 16 : nil; set(q) }))
                if let m = p.look.margin {
                    Stepper("\(m) px", value: Binding(get: { m }, set: { var q = p; q.look.margin = $0; set(q) }), in: 8...36, step: 2)
                }
            }
            Text("Sloped cuts bevels at every step; corner softness rounds where bevels meet the straight hull so it reads as a natural curve rather than sharp facets. Fill gaps plates over notches and openings up to the size shown.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { header("Hull shape") }

        Section {
            Picker("Rendering", selection: Binding(get: { p.look.render == .smooth ? .pixel : p.look.render },
                                                   set: { var q = p; q.look.render = $0; set(q) })) {
                ForEach(HullRender.choices, id: \.self) { Text($0.displayName).tag($0) }
            }
            Text("FTL pixel art matches the base game's ships pixel-for-pixel: hard edges, flat top-lit shading bands, 1-px outlines. The chunky modes double/triple the pixel size for a retro look.")
                .font(.caption).foregroundStyle(.secondary)
            Stepper("Outline: \(p.look.outline) px", value: lookBinding(p, \.outline), in: 1...3)
        } header: { header("Pixel art") }

        Section {
            colorRow("Hull", p.look.primaryHex, fallback: HullGenerator.paletteHexes(p.style).hull) { var q = p; q.look.primaryHex = $0; set(q) }
            colorRow("Accent", p.look.accentHex, fallback: HullGenerator.paletteHexes(p.style).accent) { var q = p; q.look.accentHex = $0; set(q) }
            colorRow("Engine glow", p.look.glowHex, fallback: HullGenerator.paletteHexes(p.style).glow) { var q = p; q.look.glowHex = $0; set(q) }
            Picker("Stripes", selection: lookBinding(p, \.stripe)) {
                ForEach(StripeStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
        } header: { header("Paint") }

        Section {
            Toggle("System hardware on the hull", isOn: lookBinding(p, \.roomDetail))
                .help("Deck plating per room, machinery that matches each room's system, and conduits through empty rooms")
            amountPicker("Panel lines", lookBinding(p, \.panelLines))
            amountPicker("Greebles (vents, rivets, antenna)", lookBinding(p, \.greebles))
            amountPicker("Lit windows", lookBinding(p, \.windows))
            amountPicker("Weathering", lookBinding(p, \.weathering))
        } header: { header("Detail") }

        Section {
            Picker("Fin emblem", selection: lookBinding(p, \.emblem)) {
                ForEach(Emblem.allCases.filter { $0 != .custom || p.look.customEmblem != nil }, id: \.self) { Text($0.displayName).tag($0) }
            }
            Button { showEmblemEditor = true } label: {
                Label(p.look.customEmblem == nil ? "Design Custom Emblem…" : "Edit Custom Emblem…", systemImage: "paintbrush.pointed")
            }
            TextField("Hull registration (e.g. D-761)", text: Binding(
                get: { p.look.registration },
                set: { var q = p; q.look.registration = String($0.prefix(10)); set(q) }))
            Text("Painted on the engine block.").font(.caption).foregroundStyle(.secondary)
        } header: { header("Decals") }

        Section {
            HStack {
                Button { randomizeFlair(p) } label: { Label("Randomize Flair", systemImage: "dice") }
                Button("Reset to Style Defaults") { var q = p; q.look = HullLook(); set(q) }
            }
        }
    }

    private func swatch(_ hex: String) -> some View {
        Rectangle().fill(Color(hex: hex) ?? .gray)
    }

    private func amountPicker(_ title: String, _ b: Binding<Amount>) -> some View {
        Picker(title, selection: b) {
            ForEach(Amount.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private func colorRow(_ title: String, _ hex: String?, fallback: String, set: @escaping (String?) -> Void) -> some View {
        HStack {
            ColorPicker(title, selection: Binding(
                get: { Color(hex: hex ?? fallback) ?? .gray },
                set: { set($0.hexString) }), supportsOpacity: false)
            if hex != nil {
                Button("Reset") { set(nil) }.buttonStyle(.borderless).font(.caption)
            } else {
                Text("style").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func randomizeFlair(_ p: HullParams) {
        var q = p
        q.look.stripe = StripeStyle.allCases.randomElement()!
        q.look.panelLines = Amount.allCases.randomElement()!
        q.look.greebles = Amount.allCases.randomElement()!
        q.look.windows = Amount.allCases.randomElement()!
        q.look.weathering = Amount.allCases.randomElement()!
        q.look.emblem = Emblem.allCases.randomElement()!
        set(q)
    }
}

extension Color {
    init?(hex: String) {
        guard let c = RGB(hex: hex) else { return nil }
        self.init(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    var hexString: String? {
        guard let ns = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int(ns.redComponent * 255), Int(ns.greenComponent * 255), Int(ns.blueComponent * 255))
    }
}
