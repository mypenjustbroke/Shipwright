import SwiftUI
import ShipwrightCore

/// Pixel editor for a custom fin emblem. Colours are palette tokens, so the emblem follows the
/// hull style; two custom colours are available for anything else.
struct EmblemEditor: View {
    @Binding var params: HullParams
    @Environment(\.dismiss) private var dismiss

    enum PaintTool: String, CaseIterable { case pencil, eraser, fill }
    @State private var emblem: PixelEmblem
    @State private var token: PixelEmblem.Token = .accent
    @State private var paintTool: PaintTool = .pencil
    @State private var mirror = true
    @State private var strokeToken: PixelEmblem.Token?

    private let n = PixelEmblem.gridSize
    private let cell: CGFloat = 22

    init(params: Binding<HullParams>) {
        _params = params
        let p = params.wrappedValue
        _emblem = State(initialValue: p.look.customEmblem
                        ?? HullGenerator.pixelEmblem(from: p.look.emblem == .none ? .star : p.look.emblem, style: p.style))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Custom Fin Emblem").font(.title2.bold())
            HStack(alignment: .top, spacing: 20) {
                grid
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Tool", selection: $paintTool) {
                        Label("Pencil", systemImage: "pencil").tag(PaintTool.pencil)
                        Label("Eraser", systemImage: "eraser").tag(PaintTool.eraser)
                        Label("Fill", systemImage: "drop.fill").tag(PaintTool.fill)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Toggle("Mirror left ↔ right while drawing", isOn: $mirror)

                    Text("Colour").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(PixelEmblem.Token.allCases.filter { $0 != .clear }, id: \.self) { t in
                            Button { token = t; if paintTool == .eraser { paintTool = .pencil } } label: {
                                HStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 3).fill(color(t)).frame(width: 16, height: 16)
                                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary.opacity(0.5)))
                                    Text(t.name).font(.caption).lineLimit(1)
                                }
                                .padding(4)
                                .background(RoundedRectangle(cornerRadius: 5).strokeBorder(token == t ? Color.accentColor : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack {
                        ColorPicker("Custom 1", selection: hexBinding(\.custom1), supportsOpacity: false)
                        ColorPicker("Custom 2", selection: hexBinding(\.custom2), supportsOpacity: false)
                    }
                    Text("Accent, outline and hull colours follow the ship's style and paint, so the emblem recolours with it.")
                        .font(.caption).foregroundStyle(.secondary)

                    Divider()
                    Picker("Size on hull", selection: $emblem.scale) {
                        Text("16 px").tag(1); Text("32 px").tag(2)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Menu("Start From…") {
                            ForEach(Emblem.allCases.filter { $0 != .none && $0 != .custom }, id: \.self) { e in
                                Button(e.displayName) { emblem.pixels = HullGenerator.pixelEmblem(from: e, style: params.style).pixels }
                            }
                        }
                        Button("Clear") { emblem.pixels = Array(repeating: 0, count: n * n) }
                        Button("Flip ↔") { flip() }
                    }
                    Text("Preview").font(.headline)
                    HStack(spacing: 16) {
                        preview(scale: 1).frame(width: 40, height: 40)
                        preview(scale: 2).frame(width: 72, height: 72)
                    }
                }
                .frame(width: 300)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use Emblem") {
                    params.look.customEmblem = emblem
                    params.look.emblem = .custom
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
    }

    // MARK: grid

    private var grid: some View {
        Canvas { ctx, _ in
            // checkerboard for transparency
            for y in 0..<n { for x in 0..<n {
                let r = CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell)
                ctx.fill(Path(r), with: .color((x + y) % 2 == 0 ? Color(white: 0.82) : Color(white: 0.72)))
                if emblem[x, y] != .clear { ctx.fill(Path(r), with: .color(color(emblem[x, y]))) }
            } }
            var lines = Path()
            for i in 0...n {
                lines.move(to: CGPoint(x: CGFloat(i) * cell, y: 0)); lines.addLine(to: CGPoint(x: CGFloat(i) * cell, y: CGFloat(n) * cell))
                lines.move(to: CGPoint(x: 0, y: CGFloat(i) * cell)); lines.addLine(to: CGPoint(x: CGFloat(n) * cell, y: CGFloat(i) * cell))
            }
            ctx.stroke(lines, with: .color(.black.opacity(0.15)), lineWidth: 1)
            if mirror {
                var m = Path(); m.move(to: CGPoint(x: CGFloat(n) * cell / 2, y: 0)); m.addLine(to: CGPoint(x: CGFloat(n) * cell / 2, y: CGFloat(n) * cell))
                ctx.stroke(m, with: .color(.cyan.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
        .frame(width: CGFloat(n) * cell, height: CGFloat(n) * cell)
        .border(Color.secondary.opacity(0.5))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in paint(at: v.location, first: strokeToken == nil) }
            .onEnded { _ in strokeToken = nil })
    }

    private func paint(at p: CGPoint, first: Bool) {
        let x = Int(p.x / cell), y = Int(p.y / cell)
        guard x >= 0, y >= 0, x < n, y < n else { return }
        let t: PixelEmblem.Token = paintTool == .eraser ? .clear : token
        if first { strokeToken = t }
        switch paintTool {
        case .fill:
            guard first else { return }
            emblem.fill(x: x, y: y, with: t)
            if mirror { emblem.fill(x: n - 1 - x, y: y, with: t) }
        default:
            emblem[x, y] = t
            if mirror { emblem[n - 1 - x, y] = t }
        }
    }

    private func flip() {
        var e = emblem
        for y in 0..<n { for x in 0..<n { e[x, y] = emblem[n - 1 - x, y] } }
        emblem = e
    }

    private func preview(scale: Int) -> some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color(.dark)))
            let k = CGFloat(scale) * 2   // shown at 2× so it's visible; true size is 16/32 px
            let x0 = (size.width - CGFloat(n) * k) / 2, y0 = (size.height - CGFloat(n) * k) / 2
            for y in 0..<n { for x in 0..<n where emblem[x, y] != .clear {
                ctx.fill(Path(CGRect(x: x0 + CGFloat(x) * k, y: y0 + CGFloat(y) * k, width: k, height: k)), with: .color(color(emblem[x, y])))
            } }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: colours

    private func color(_ t: PixelEmblem.Token) -> Color {
        guard let c = HullGenerator.emblemColor(t, emblem: emblem, style: params.style, look: params.look) else { return .clear }
        return Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    private func hexBinding(_ kp: WritableKeyPath<PixelEmblem, String>) -> Binding<Color> {
        Binding(get: { Color(hex: emblem[keyPath: kp]) ?? .white },
                set: { if let h = $0.hexString { emblem[keyPath: kp] = h } })
    }
}
