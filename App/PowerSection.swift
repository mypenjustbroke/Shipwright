import SwiftUI
import ShipwrightCore

/// Systems ▸ Power: the reactor and every installed system's starting level as clickable bars.
/// Click a cell to set the level; colours show which bars the reactor covers and which it can't.
struct PowerSection: View {
    @Binding var ship: Ship
    @State private var hover: Hover?
    @State private var pulse: UUID?          // row that just changed, for a brief flash

    private struct Hover: Equatable { var row: UUID?; var index: Int }   // row nil = reactor
    private static let reactorRow = UUID()

    var body: some View {
        let b = PowerBudget(ship)
        let over = overflow(b)
        Section {
            reactorRow(b)
            status(b)
            VStack(spacing: 3) {
                ForEach(b.consumers) { line in
                    systemRow(line, overFrom: over[line.id] ?? line.level)
                }
            }
            if b.consumers.isEmpty {
                Text("No installed systems draw reactor power yet. Assign systems to rooms below.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !b.subsystems.isEmpty {
                Text("SUBSYSTEMS · NO REACTOR POWER").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 2)
                VStack(spacing: 3) {
                    ForEach(b.subsystems) { line in systemRow(line, overFrom: line.level) }
                }
            }
            HStack(spacing: 12) {
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(LinearGradient(colors: [SystemKind.shields.powerColor, SystemKind.engines.powerColor, SystemKind.oxygen.powerColor], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 14, height: 8)
                    Text("powered").foregroundStyle(.secondary)
                }
                legend(Self.spare, "spare")
                legend(Self.short, "short")
                legend(Color.secondary.opacity(0.25), "unused")
                Spacer()
                if b.spare < 0 {
                    Button("Grow Reactor to \(min(30, b.demand))") { withAnimation(.snappy) { ship.fitReactorToSystems() }; flash(Self.reactorRow) }
                        .controlSize(.small)
                        .help("Make the reactor big enough to run every installed system at full level")
                }
            }
            .font(.caption2)
        } header: { header("Power") }
        .onChange(of: pulse) { _, v in
            guard v != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation(.easeOut(duration: 0.3)) { pulse = nil } }
        }
    }

    // MARK: rows

    private func reactorRow(_ b: PowerBudget) -> some View {
        // reactor bars, coloured by the system each one feeds (HUD order)
        let fills: [Color] = b.consumers.flatMap { Array(repeating: $0.kind.powerColor, count: $0.level) }
        let hovered = hover?.row == nil ? hover?.index : nil
        return HStack(spacing: 6) {
            Image(systemName: "bolt.fill").frame(width: 16).foregroundStyle(.yellow)
            Text("Reactor").frame(width: 82, alignment: .leading)
            cells(count: 30, gap: 1.5, height: 16) { i in
                let inReactor = i < ship.maxPower
                let preview = hovered.map { i <= $0 }
                let color: Color
                if i < fills.count { color = inReactor ? fills[i] : Self.short }
                else { color = inReactor ? Self.spare : Color.secondary.opacity(0.12) }
                return Cell(color: color,
                            outline: preview == true ? .white : nil,
                            dim: preview == false && inReactor)
            } onHover: { hover = $0.map { Hover(row: nil, index: $0) } }
              onClick: { i in withAnimation(.snappy) { ship.maxPower = i + 1 }; flash(Self.reactorRow) }
            Text("\(ship.maxPower)").monospacedDigit().frame(width: 20, alignment: .trailing)
        }
        .scaleEffect(pulse == Self.reactorRow ? 1.02 : 1)
        .help("Click a cell to set the reactor size. Each cell is coloured by the system that bar powers; light grey cells are spare; muted red cells are power you're short.")
    }

    private func systemRow(_ line: PowerBudget.Line, overFrom: Int) -> some View {
        let maxLevel = line.kind.maxPower
        let hovered = hover?.row == line.id ? hover?.index : nil
        return HStack(spacing: 6) {
            Image(systemName: line.kind.symbol).frame(width: 16).foregroundStyle(line.kind.powerColor)
            Text(line.kind.displayName).lineLimit(1).frame(width: 82, alignment: .leading)
            cells(count: 8, gap: 2, height: 14) { i in
                guard i < maxLevel else { return Cell(color: .clear, outline: nil, dim: false, hidden: true) }
                let filled = i < line.level
                let willFill = hovered.map { i <= $0 }
                let color: Color = filled ? (i >= overFrom ? Self.short : line.kind.powerColor)
                                          : (willFill == true ? line.kind.powerColor.opacity(0.45) : Color.secondary.opacity(0.18))
                return Cell(color: color, outline: hovered == i ? .white : nil, dim: willFill == false && filled)
            } onHover: { hover = $0.map { Hover(row: line.id, index: $0) } }
              onClick: { i in
                guard i < maxLevel else { return }
                withAnimation(.snappy) { ship.setStartingLevel(i + 1, of: line.id) }
                flash(line.id)
            }
            Text("\(line.level)").monospacedDigit().frame(width: 20, alignment: .trailing)
                .foregroundStyle(overFrom < line.level ? Self.shortText : .primary)
        }
        .scaleEffect(pulse == line.id ? 1.03 : 1, anchor: .leading)
        .help(overFrom < line.level
              ? "\(line.level - overFrom) of \(line.kind.displayName)'s \(line.level) bars aren't covered by the reactor (muted red). Click a cell to change the level."
              : "Click a cell to set \(line.kind.displayName)'s starting level (max \(maxLevel)).")
    }

    private func status(_ b: PowerBudget) -> some View {
        Group {
            if b.spare >= 0 {
                Label("Systems use \(b.demand) of \(b.reactor) reactor bars — \(b.spare) spare", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Label("Systems want \(b.demand) bars, reactor has \(b.reactor) — \(-b.spare) short. You'll choose what to power in game.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Self.shortText)
            }
        }
        .font(.caption).monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .animation(.snappy, value: b.spare)
    }

    // MARK: helpers

    /// For each consumer, the level index at which its bars stop fitting in the reactor (HUD order).
    private func overflow(_ b: PowerBudget) -> [UUID: Int] {
        var used = 0, out: [UUID: Int] = [:]
        for l in b.consumers {
            out[l.id] = max(0, min(l.level, b.reactor - used))
            used += l.level
        }
        return out
    }

    /// Bars the reactor can't cover: a muted red. No system uses red, so it only ever means "short".
    static let short = Color(red: 0.72, green: 0.36, blue: 0.36).opacity(0.75)
    static let shortText = Color(red: 0.78, green: 0.45, blue: 0.45)
    static let spare = Color.white.opacity(0.28)

    private func flash(_ id: UUID) { withAnimation(.spring(duration: 0.2)) { pulse = id } }

    private func legend(_ c: Color, _ s: String) -> some View {
        HStack(spacing: 3) { RoundedRectangle(cornerRadius: 1.5).fill(c).frame(width: 8, height: 8); Text(s).foregroundStyle(.secondary) }
    }

    private struct Cell { var color: Color; var outline: Color?; var dim: Bool; var hidden = false }

    private func cells(count: Int, gap: CGFloat, height: CGFloat,
                       style: @escaping (Int) -> Cell,
                       onHover: @escaping (Int?) -> Void,
                       onClick: @escaping (Int) -> Void) -> some View {
        GeometryReader { g in
            let w = max(2, (g.size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            HStack(spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    let c = style(i)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(c.color.opacity(c.dim ? 0.55 : 1))
                        .overlay(c.outline.map { RoundedRectangle(cornerRadius: 2).strokeBorder($0, lineWidth: 1.5) })
                        .frame(width: w, height: height)
                        .opacity(c.hidden ? 0 : 1)
                        .contentShape(Rectangle())
                        .onHover { inside in if inside { onHover(c.hidden ? nil : i) } else { onHover(nil) } }
                        .onTapGesture { onClick(i) }
                }
            }
        }
        .frame(height: height)
        .onHover { if !$0 { onHover(nil) } }
    }
}

extension SystemKind {
    var powerColor: Color {
        switch self {
        case .shields: return Color(red: 0.30, green: 0.62, blue: 0.95)
        case .engines: return Color(red: 0.95, green: 0.58, blue: 0.20)
        case .oxygen: return Color(red: 0.45, green: 0.80, blue: 0.85)
        case .medbay, .clonebay: return Color(red: 0.40, green: 0.78, blue: 0.40)
        case .weapons: return Color(red: 0.95, green: 0.84, blue: 0.30)
        case .drones: return Color(red: 0.58, green: 0.52, blue: 0.95)
        case .teleporter: return Color(red: 0.80, green: 0.45, blue: 0.85)
        case .cloaking: return Color(red: 0.55, green: 0.60, blue: 0.70)
        case .artillery: return Color(red: 0.62, green: 0.70, blue: 0.32)
        case .mind: return Color(red: 0.95, green: 0.65, blue: 0.88)
        case .hacking: return Color(red: 0.35, green: 0.75, blue: 0.55)
        default: return Color(red: 0.75, green: 0.75, blue: 0.75)
        }
    }
}
