import SwiftUI
import ShipwrightCore

/// Loadout ▸ Power: the reactor the ship starts with and how its bars are spread over the
/// installed systems (each system's starting level), all in one place.
struct PowerSection: View {
    @Binding var ship: Ship

    var body: some View {
        let b = PowerBudget(ship)
        Section {
            Stepper(value: $ship.maxPower, in: 1...30) {
                HStack {
                    Text("Reactor")
                    Spacer()
                    Text("\(ship.maxPower) bars").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if ship.maxPower > PowerBudget.upgradeCap {
                Label("Above \(PowerBudget.upgradeCap), FTL's normal reactor upgrade cap. The game accepts it, but the reactor can't be upgraded further.",
                      systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ReactorMeter(budget: b)
                .frame(height: 16)
                .padding(.vertical, 2)

            summary(b)

            if b.consumers.isEmpty {
                Text("No installed systems draw reactor power yet. Assign systems to rooms on the Rooms tab.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(b.consumers) { line in levelRow(line) }

            if !b.subsystems.isEmpty {
                Text("Subsystems (no reactor power)").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                ForEach(b.subsystems) { line in levelRow(line) }
            }

            if b.spare < 0 {
                Button("Grow Reactor to \(min(30, b.demand)) Bars") { ship.fitReactorToSystems() }
                    .help("Make the reactor big enough to run every installed system at full level")
            }

            Text("FTL starts each system at the level set here and gives it reactor bars automatically. Weapons and Drones start switched off, so their bars are free until you power a weapon or drone. Systems you can buy later aren't listed: they start at level 1 once bought.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: { header("Power") }
    }

    @ViewBuilder
    private func summary(_ b: PowerBudget) -> some View {
        if b.spare >= 0 {
            Text("Systems use \(b.demand) of \(b.reactor) bars — \(b.spare) spare.")
                .font(.caption).monospacedDigit()
        } else {
            Label("Systems want \(b.demand) bars but the reactor has \(b.reactor). In game you'll have to choose what to power (\(-b.spare) short).",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func levelRow(_ line: PowerBudget.Line) -> some View {
        Stepper(value: Binding(get: { line.level }, set: { ship.setStartingLevel($0, of: line.id) }),
                in: 1...line.kind.maxPower) {
            HStack(spacing: 6) {
                Image(systemName: line.kind.symbol).frame(width: 18).foregroundStyle(line.kind.powerColor)
                Text(line.kind.displayName)
                Spacer()
                PowerPips(level: line.level, max: line.kind.maxPower, color: line.kind.powerColor)
                Text("\(line.level)").monospacedDigit().frame(width: 16, alignment: .trailing)
            }
        }
    }
}

/// One bar per reactor unit, coloured by the system it feeds (FTL's reactor column, laid flat).
private struct ReactorMeter: View {
    let budget: PowerBudget

    var body: some View {
        let cells = max(budget.reactor, budget.demand)
        let fills: [Color] = budget.consumers.flatMap { Array(repeating: $0.kind.powerColor, count: $0.level) }
        GeometryReader { g in
            let gap: CGFloat = cells > 20 ? 1 : 2
            let w = max(1, (g.size.width - gap * CGFloat(cells - 1)) / CGFloat(cells))
            HStack(spacing: gap) {
                ForEach(0..<cells, id: \.self) { i in
                    let over = i >= budget.reactor
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i < fills.count ? fills[i].opacity(over ? 0.35 : 1) : Color.secondary.opacity(0.18))
                        .overlay(over ? RoundedRectangle(cornerRadius: 1.5).strokeBorder(.orange, lineWidth: 1) : nil)
                        .frame(width: w)
                }
            }
        }
        .help("Each cell is one reactor bar. Orange-outlined cells are power the systems want beyond the reactor.")
    }
}

private struct PowerPips: View {
    let level: Int, max: Int, color: Color
    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<max, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < level ? color : Color.secondary.opacity(0.2))
                    .frame(width: 5, height: 10)
            }
        }
    }
}

extension SystemKind {
    var powerColor: Color {
        switch self {
        case .shields: return Color(red: 0.30, green: 0.62, blue: 0.95)
        case .engines: return Color(red: 0.95, green: 0.55, blue: 0.20)
        case .oxygen: return Color(red: 0.45, green: 0.80, blue: 0.85)
        case .medbay, .clonebay: return Color(red: 0.40, green: 0.78, blue: 0.40)
        case .weapons: return Color(red: 0.90, green: 0.30, blue: 0.30)
        case .drones: return Color(red: 0.70, green: 0.50, blue: 0.90)
        case .teleporter: return Color(red: 0.85, green: 0.40, blue: 0.75)
        case .cloaking: return Color(red: 0.55, green: 0.60, blue: 0.70)
        case .artillery: return Color(red: 0.80, green: 0.65, blue: 0.30)
        case .mind: return Color(red: 0.95, green: 0.45, blue: 0.60)
        case .hacking: return Color(red: 0.35, green: 0.75, blue: 0.55)
        default: return Color(red: 0.75, green: 0.75, blue: 0.75)
        }
    }
}
