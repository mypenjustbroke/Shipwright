import SwiftUI
import UniformTypeIdentifiers
import ShipwrightCore

struct InspectorView: View {
    @EnvironmentObject var app: AppModel
    @Binding var ship: Ship
    let preview: Preview?
    @Binding var pendingShape: Set<Tile>
    let createShape: () -> Void
    let tool: Tool
    @Binding var mirrorMode: MirrorMode
    @Binding var mirrorAxisOverride: Int?
    let mirrorAxis2: Int
    @Binding var multiSelect: Set<UUID>
    let joinRooms: () -> Void
    @Binding var selection: Selection
    @Binding var tab: InspectorTab
    let export: () -> Void
    let exportToMods: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(InspectorTab.allCases) { t in
                    if t == .check, errorCount > 0 { Text("Check (\(errorCount))").tag(t) } else { Text(t.rawValue).tag(t) }
                }
            }
            .pickerStyle(.segmented).labelsHidden().padding(8)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .ship: ShipPane(ship: $ship)
                    case .rooms: SystemsPane(ship: $ship, selection: $selection, pendingShape: $pendingShape, createShape: createShape, tool: tool,
                                             mirrorMode: $mirrorMode, mirrorAxisOverride: $mirrorAxisOverride, mirrorAxis2: mirrorAxis2,
                                             multiSelect: $multiSelect, joinRooms: joinRooms)
                    case .loadout: LoadoutPane(ship: $ship, preview: preview)
                    case .hull: HullPane(ship: $ship, selection: $selection)
                    case .customize: CustomizationPane(ship: $ship)
                    case .check: CheckPane(ship: $ship, export: export, exportToMods: exportToMods)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var errorCount: Int { Validator.check(ship, catalog: app.catalog).filter { $0.severity == .error }.count }
}

// MARK: - Ship

struct ShipPane: View {
    @EnvironmentObject var app: AppModel
    @Binding var ship: Ship

    var body: some View {
        Section {
            TextField("Name", text: $ship.name)
            TextField("Class", text: $ship.shipClass)
            TextField("Description (optional)", text: $ship.desc, axis: .vertical).lineLimit(3...6)
            VStack(alignment: .leading, spacing: 3) {
                if let c = ship.creator { Label("Built by \(c)", systemImage: "person.fill").font(.caption) }
                if let e = ship.lastEditor { Label("Customized by \(e)", systemImage: "paintbrush").font(.caption) }
                Text("Exported description: “\(ship.exportDescription)”")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("Replaces", selection: $ship.targetSlot) {
                ForEach(app.slotChoices, id: \.id) { Text($0.label).tag($0.id) }
            }
            Text("The mod swaps this hangar slot for your ship. Unlock it in-game the same way as the original.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { header("Identity") }

        Section {
            Toggle("Auto-centre on screen", isOn: Binding(
                get: { ship.offsets == nil },
                set: { ship.offsets = $0 ? nil : DerivedArt.autoOffsets(ship) }))
            if let o = ship.offsets {
                Stepper("Tiles from left: \(o.x)", value: Binding(get: { o.x }, set: { ship.offsets?.x = $0 }), in: -10...30)
                Stepper("Tiles from top: \(o.y)", value: Binding(get: { o.y }, set: { ship.offsets?.y = $0 }), in: -10...20)
                Stepper("Fine vertical: \(o.vertical) px", value: Binding(get: { o.vertical }, set: { ship.offsets?.vertical = $0 }), in: -100...100, step: 5)
                Stepper("Fine horizontal: \(o.horizontal) px", value: Binding(get: { o.horizontal }, set: { ship.offsets?.horizontal = $0 }), in: -100...100, step: 5)
            }
        } header: { header("Position in the game window") }

        Section {
            Toggle("Auto-fit shield bubble", isOn: Binding(
                get: { ship.ellipse == nil },
                set: { on in
                    if on { ship.ellipse = nil } else if let r = ArtRenderer.preview(ship, catalog: app.catalog) {
                        ship.ellipse = DerivedArt.autoEllipse(hullX: r.x, hullY: r.y, hullW: r.hull.width, hullH: r.hull.height, ship: ship)
                    } else { ship.ellipse = ShieldEllipse(a: 300, b: 180, x: 0, y: 0) }
                }))
            if let e = ship.ellipse {
                Stepper("Width radius: \(e.a)", value: Binding(get: { e.a }, set: { ship.ellipse?.a = $0 }), in: 40...900, step: 5)
                Stepper("Height radius: \(e.b)", value: Binding(get: { e.b }, set: { ship.ellipse?.b = $0 }), in: 40...600, step: 5)
                Stepper("Offset X: \(e.x)", value: Binding(get: { e.x }, set: { ship.ellipse?.x = $0 }), in: -400...400, step: 5)
                Stepper("Offset Y: \(e.y)", value: Binding(get: { e.y }, set: { ship.ellipse?.y = $0 }), in: -400...400, step: 5)
            }
        } header: { header("Shield ellipse") }
    }
}

// MARK: - Systems

struct SystemsPane: View {
    @EnvironmentObject var app: AppModel
    @Binding var ship: Ship
    @Binding var selection: Selection
    @Binding var pendingShape: Set<Tile>
    let createShape: () -> Void
    let tool: Tool
    @Binding var mirrorMode: MirrorMode
    @Binding var mirrorAxisOverride: Int?
    let mirrorAxis2: Int
    @Binding var multiSelect: Set<UUID>
    let joinRooms: () -> Void

    var body: some View {
        PowerSection(ship: $ship)
        if !multiSelect.isEmpty {
            let units = Set(ship.rooms.filter { multiSelect.contains($0.id) }.map { $0.groupID ?? $0.id })
            Section {
                Text(units.count < 2 ? "Shift-click another room to join it." : "\(units.count) rooms selected.")
                let sysNames = ship.rooms.filter { r in multiSelect.contains(r.id) || (r.groupID != nil && units.contains(r.groupID!)) }
                    .flatMap { ship.systems(inRoom: $0.id) }.map(\.kind.displayName)
                if Set(sysNames).count > 1 {
                    Text("They hold \(Set(sysNames).sorted().joined(separator: ", ")). A room can have one system (Medbay + Clone Bay can share), so the largest room's system is kept.")
                        .font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    Button("Join into One Room") { joinRooms() }
                        .buttonStyle(.borderedProminent)
                        .disabled(units.count < 2)
                    Button("Clear Selection") { multiSelect = [] }
                }
                Text("Shift-click rooms on the canvas to add or remove them (⌘J joins, Esc clears). Joined rooms become one shaped room; they must touch.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { header("Join rooms") }
        }
        if tool == .shape || tool == .room {
            Section {
                Picker("Mirror", selection: $mirrorMode) {
                    ForEach(MirrorMode.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                if mirrorMode != .off {
                    Toggle("Mirror across the ship's centre", isOn: Binding(
                        get: { mirrorAxisOverride == nil },
                        set: { mirrorAxisOverride = $0 ? nil : mirrorAxis2 }))
                    if mirrorAxisOverride != nil {
                        Stepper("Mirror line at \(mirrorMode == .topBottom ? "row" : "column") \(axisLabel)",
                                value: Binding(get: { mirrorAxisOverride ?? mirrorAxis2 }, set: { mirrorAxisOverride = $0 }), in: -60...120)
                    }
                    Text("New rooms get a mirror image across the cyan line. A shape that touches its mirror becomes one symmetric room; separate halves become two rooms.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: { header("Mirror while drawing") }
        }
        if tool == .shape || !pendingShape.isEmpty {
            Section {
                Text(pendingShape.isEmpty ? "Drag across the grid to paint the room's tiles." : "\(pendingShape.count) tiles painted → \(ShapedRooms.decompose(pendingShape).count) FTL room piece(s).")
                HStack {
                    Button("Create Room") { createShape() }.buttonStyle(.borderedProminent).disabled(pendingShape.isEmpty)
                    Button("Clear") { pendingShape = [] }.disabled(pendingShape.isEmpty)
                }
                Text("FTL only supports rectangular rooms, so a shaped room is saved as rectangles joined by doors. Shipwright keeps them together as one room here; in game you'll see thin walls with doors between the pieces.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { header("Shaped room") }
        }
        if case .room(let id) = selection, let room = ship.room(id: id) {
            roomEditor(room)
        } else if case .door(let id) = selection, let d = ship.doors.first(where: { $0.id == id }) {
            let (a, b) = ship.doorRooms(d)
            Section {
                Text(a == nil || b == nil ? "Airlock (opens to space)" : "Door between rooms \(a!) and \(b!)")
                Button("Delete Door", role: .destructive) { ship.doors.removeAll { $0.id == id }; selection = .none }
            } header: { header("Door") }
        } else {
            Text("Select a room on the canvas to assign its system.").foregroundStyle(.secondary)
        }

        Section {
            if ship.systems.isEmpty { Text("No systems yet.").foregroundStyle(.secondary) }
            ForEach(ship.systems.sorted { $0.kind.rawValue < $1.kind.rawValue }) { s in
                Button {
                    selection = .room(s.roomID)
                } label: {
                    HStack {
                        Image(systemName: s.kind.symbol).frame(width: 18)
                        Text(s.kind.displayName)
                        Spacer()
                        Text(s.start ? "level \(s.power)" : "buyable").foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        } header: { header("All systems") }

        Section {
            let plan = BuyableSystems.plan(ship, catalog: app.catalog)
            Label("This ship can buy \(plan.mainSlotsLeft) more system\(plan.mainSlotsLeft == 1 ? "" : "s") and \(plan.subSlotsLeft) more subsystem\(plan.subSlotsLeft == 1 ? "" : "s"). FTL caps every ship at 8 systems and 4 subsystems (Piloting, Sensors, Doors, Backup Battery); Medbay and Clone Bay count as one.",
                  systemImage: "info.circle")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            if plan.placed.isEmpty && plan.unplaced.isEmpty {
                Text("Every system is already placed.").foregroundStyle(.secondary)
            }
            ForEach(plan.placed) { s in
                let r = ship.room(id: s.roomID)
                Button { selection = .room(s.roomID) } label: {
                    HStack {
                        Image(systemName: s.kind.symbol).frame(width: 18)
                        Text(s.kind.displayName)
                        Spacer()
                        Text(r.map { "\($0.w)×\($0.h) room at (\($0.x), \($0.y))" } ?? "").foregroundStyle(.secondary).font(.caption)
                    }
                }.buttonStyle(.plain)
            }
            let blocking = plan.blockingMain + plan.blockingSub
            if !blocking.isEmpty {
                Label("No room for \(blocking.map(\.displayName).joined(separator: ", ")) — add \(blocking.count) empty room\(blocking.count == 1 ? "" : "s") so \(blocking.count == 1 ? "it" : "they") can be bought.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            if !plan.optionalMain.isEmpty {
                Text("Not reserved: \(plan.optionalMain.map(\.displayName).joined(separator: ", ")). That's fine — the rooms above already cover every system this ship can still buy. To make one of these buyable instead, assign it to a room yourself (untick “Installed at start”).")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("FTL shops sell systems you don't start with, but a bought system can only install into a room the ship reserves for it. Shipwright reserves these automatically on export (only Medbay and Clone Bay share a room).")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: { header("Buyable later") }
    }

    @ViewBuilder
    private func roomEditor(_ room: Room) -> some View {
        let idx = ship.rooms.firstIndex { $0.id == room.id } ?? 0
        let members = room.groupID.map { ship.groupMembers($0) } ?? [room]
        // systems live in one FTL room: use the piece that already has one, else the largest
        let target = members.first { !ship.systems(inRoom: $0.id).isEmpty } ?? members.max { $0.w * $0.h < $1.w * $1.h }!
        let current = ship.systems(inRoom: target.id)
        Section {
            if let g = room.groupID {
                Text("Shaped room: \(members.count) pieces, \(ship.tiles(ofRoom: room.id).count) tiles. In FTL these are \(members.count) rooms joined by doors; the system goes in the \(target.w)×\(target.h) piece.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Re-split Pieces") {
                        if let id = ship.resplit(g) { selection = .room(id) }
                    }
                    .help("Rebuild the pieces with the fewest, shortest inside walls")
                    Button("Ungroup into Separate Rooms") { ship.ungroup(g) }
                }
            } else {
                Text("\(room.w)×\(room.h) tiles at (\(room.x), \(room.y)) — room #\(idx)").foregroundStyle(.secondary)
            }
            // the medical pair shows whichever one is installed at start
            let currentKind = current.first { [.medbay, .clonebay].contains($0.kind) && $0.start }?.kind
                ?? current.first { $0.kind != .clonebay }?.kind ?? current.first?.kind
            LabeledContent("System") {
                Menu {
                    Button("Empty") { ship.assign(nil, toRoom: target.id, catalog: app.catalog) }
                    Divider()
                    let fits = SystemKind.allCases.filter { SystemSizes.fits($0, w: target.w, h: target.h, catalog: app.catalog) }
                    let misfits = SystemKind.allCases.filter { !fits.contains($0) }
                    ForEach(fits) { k in
                        Button {
                            if k == .medbay || k == .clonebay { ship.setMedical(k, inRoom: target.id, catalog: app.catalog) }
                            else { ship.assign(k, toRoom: target.id, catalog: app.catalog) }
                        } label: {
                            Label(k.displayName + (k == currentKind ? "  ✓" : ""), systemImage: k.symbol)
                        }
                    }
                    if !misfits.isEmpty {
                        Divider()
                        Section("Need a different room size") {
                            ForEach(misfits) { k in
                                Button { } label: { Label("\(k.displayName) — \(SystemSizes.describe(k, catalog: app.catalog))", systemImage: k.symbol) }
                                    .disabled(true)
                            }
                        }
                    }
                } label: {
                    Label(currentKind?.displayName ?? "Empty", systemImage: currentKind?.symbol ?? "square.dashed")
                }
                .fixedSize()
            }
            Text("Only systems FTL has \(target.w)×\(target.h) room art for are offered.")
                .font(.caption).foregroundStyle(.secondary)
            if let k = currentKind, !SystemSizes.fits(k, w: target.w, h: target.h, catalog: app.catalog) {
                Label("\(k.displayName) doesn't fit a \(target.w)×\(target.h) room (FTL has \(SystemSizes.describe(k, catalog: app.catalog))). Resize the room or pick another system.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let k = currentKind, k == .medbay || k == .clonebay {
                let other: SystemKind = k == .medbay ? .clonebay : .medbay
                Toggle("\(other.displayName) can be bought instead", isOn: Binding(
                    get: { current.contains { $0.kind == other } },
                    set: { on in ship.setMedical(k, inRoom: target.id, catalog: app.catalog, keepAlternative: on) }))
                Text("FTL lets a ship have a Medbay or a Clone Bay, not both, so they share this room — like the stock ships.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Delete Room", role: .destructive) { ship.deleteRoomOrGroup(id: room.id); selection = .none }
        } header: { header("Room") }

        ForEach(current) { sys in
            systemEditor(sys, room: target)
        }
    }

    @ViewBuilder
    private func systemEditor(_ sys: SystemAssignment, room: Room) -> some View {
        let i = ship.systems.firstIndex { $0.id == sys.id }!
        Section {
            Toggle("Installed at start", isOn: $ship.systems[i].start)
            Stepper("Starting level: \(sys.power)", value: $ship.systems[i].power, in: 1...sys.kind.maxPower)
            let choices = app.catalog?.interiorChoices(for: sys.kind, w: room.w, h: room.h) ?? []
            Picker("Interior art", selection: $ship.systems[i].interiorImage) {
                Text("None").tag(String?.none)
                ForEach(choices, id: \.self) { Text($0).tag(String?.some($0)) }
                if let cur = sys.interiorImage, !choices.contains(cur) { Text("\(cur) (doesn't fit)").tag(String?.some(cur)) }
            }
            if sys.kind.isManned {
                Toggle("Custom console position", isOn: Binding(
                    get: { ship.systems[i].slot != nil },
                    set: { ship.systems[i].slot = $0 ? ManningSlot(direction: "right", number: 0) : nil }))
                if let slot = sys.slot {
                    Picker("Console faces", selection: Binding(get: { slot.direction }, set: { ship.systems[i].slot?.direction = $0 })) {
                        ForEach(["up", "down", "left", "right"], id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    Stepper("Console tile: \(slot.number)", value: Binding(get: { slot.number }, set: { ship.systems[i].slot?.number = $0 }),
                            in: 0...max(0, room.w * room.h - 1))
                }
            }
        } header: { header(sys.kind.displayName) }
    }
}

// MARK: - Loadout

extension SystemsPane {
    /// Mirror line position in tiles (".5" = through the middle of a row/column).
    var axisLabel: String {
        let v = mirrorAxisOverride ?? mirrorAxis2
        return v % 2 == 0 ? "edge \(v / 2)" : "\(Double(v) / 2)"
    }
}

struct LoadoutPane: View {
    @EnvironmentObject var app: AppModel
    @Binding var ship: Ship
    let preview: Preview?

    var body: some View {
        Section {
            Stepper("Hull: \(ship.health)", value: $ship.health, in: 1...60)
            Stepper("Missiles: \(ship.missiles)", value: $ship.missiles, in: 0...99)
            Stepper("Drone parts: \(ship.droneParts)", value: $ship.droneParts, in: 0...99)
        } header: { header("Ship") }

        Section {
            Stepper("Weapon slots: \(ship.weaponSlots)", value: $ship.weaponSlots, in: 1...4)
            itemList($ship.weapons, all: app.catalog?.weapons ?? [], limit: ship.weaponSlots, noun: "weapon")
        } header: { header("Weapons") }

        WeaponPreviewSection(ship: ship, preview: preview)

        Section {
            Stepper("Drone slots: \(ship.droneSlots)", value: $ship.droneSlots, in: 0...4)
            itemList($ship.drones, all: app.catalog?.drones ?? [], limit: ship.droneSlots, noun: "drone")
        } header: { header("Drones") }

        Section {
            itemList($ship.augments, all: app.catalog?.augments ?? [], limit: 3, noun: "augment")
        } header: { header("Augments") }

        Section {
            let placement = CrewPlacement.resolve(ship)
            ForEach($ship.crew) { $c in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Circle().fill(speciesColor(c.species)).frame(width: 10, height: 10)
                        Picker("", selection: $c.species) {
                            ForEach(speciesList, id: \.self) { Text(speciesName($0)).tag($0) }
                        }.labelsHidden()
                        if c.station == nil {
                            Stepper("× \(c.count)", value: $c.count, in: 1...8)
                        }
                        Button { ship.crew.removeAll { $0.id == c.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                    Picker("Starts at", selection: Binding<SystemKind?>(
                        get: { c.station },
                        set: { st in
                            if let st { for i in ship.crew.indices where ship.crew[i].station == st { ship.crew[i].station = nil } }
                            c.station = st
                            if st != nil { c.count = 1 }
                        })) {
                        Text("Any free station").tag(SystemKind?.none)
                        ForEach(CrewPlacement.stationPriority) { k in
                            Text(k.displayName + (CrewPlacement.openStations(ship).contains(k) ? "" : " (not installed)")).tag(SystemKind?.some(k))
                        }
                    }
                    .font(.caption)
                }
            }
            Button("Add Crew Member") { ship.crew.append(CrewEntry(species: "human", count: 1)) }
                .disabled(ship.crewTotal >= 8)
            Text("\(ship.crewTotal) of 8. FTL seats starting crew in order: \(CrewPlacement.openStations(ship).map(\.displayName).joined(separator: " → ")). Shipwright orders your crew so each lands where you picked; the canvas shows where everyone starts.")
                .font(.caption).foregroundStyle(.secondary)
            if !placement.unmet.isEmpty {
                Text("Can't honour: \(Set(placement.unmet).map(\.displayName).sorted().joined(separator: ", ")) — see the Check tab.")
                    .font(.caption).foregroundStyle(.orange)
            }
        } header: { header("Crew") }
    }

    private func speciesName(_ s: String) -> String {
        ["energy": "Zoltan", "anaerobic": "Lanius", "jelly": "Slug"][s] ?? s.capitalized
    }

    private var speciesList: [String] {
        let s = app.catalog?.crewSpecies ?? ["human", "engi", "mantis", "rock", "slug", "energy", "crystal", "anaerobic"]
        return Array(Set(s + ship.crew.map(\.species))).sorted()
    }

    @ViewBuilder
    private func itemList(_ items: Binding<[String]>, all: [CatalogItem], limit: Int, noun: String) -> some View {
        ForEach(Array(items.wrappedValue.enumerated()), id: \.offset) { i, name in
            HStack {
                let item = all.first { $0.name == name }
                VStack(alignment: .leading) {
                    Text(item?.title ?? name)
                    if let item { Text("\(name)\(item.power > 0 ? " · \(item.power) power" : "")").font(.caption2).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { items.wrappedValue.remove(at: i) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
            }
        }
        if items.wrappedValue.count < limit {
            Menu("Add \(noun.capitalized)…") {
                ForEach(all.filter { !$0.enemyOnly }) { item in
                    Button("\(item.title)\(item.power > 0 ? " — \(item.power) power" : "")") { items.wrappedValue.append(item.name) }
                }
                let enemy = all.filter(\.enemyOnly)
                if !enemy.isEmpty {
                    Divider()
                    Menu("Enemy/flagship only (won't export)") {
                        ForEach(enemy) { item in Button(item.title) { items.wrappedValue.append(item.name) } }
                    }
                }
            }
            .disabled(all.isEmpty)
        }
    }
}

// MARK: - Hull

struct HullPane: View {
    @EnvironmentObject var app: AppModel
    @Binding var ship: Ship
    @Binding var selection: Selection

    static let noseNames = ["Spike", "Armoured prow", "Split mandibles", "Hammerhead", "Lance", "Bridge dome"]
    static let tailNames = ["Triple nozzles", "Twin nacelles", "Ring drive", "Bell thruster", "Ion drive", "Quad cluster"]
    static let finNames = ["Swept fins", "Stubby wings", "Forward-swept", "Delta wings", "Radiator panels", "Twin stabilisers"]
    static let podNames = ["Turret pads", "Pylon pods", "Rail cradles", "Armoured turrets", "Hardpoint clamps", "Recessed bays"]

    var body: some View {
        Section {
            Picker("Art", selection: Binding(
                get: { if case .generated = ship.art { return 0 } else { return 1 } },
                set: { v in
                    if v == 0 { ship.art = .generated(HullParams()) } else { importArt() }
                })) {
                Text("Generated").tag(0)
                Text("Imported image").tag(1)
            }.pickerStyle(.segmented)
        } header: { header("Hull art") }

        switch ship.art {
        case .generated(let p): generatedEditor(p)
        case .imported(let a): importedEditor(a)
        }

        mountsEditor
        WreckageSection(wreck: $ship.wreckSettings)
    }

    @ViewBuilder
    private func generatedEditor(_ p: HullParams) -> some View {
        let set: (HullParams) -> Void = { ship.art = .generated($0) }
        Section {
            partPicker("Nose", Self.noseNames, p.nose) { var q = p; q.nose = $0; set(q) }
            partPicker("Fins", Self.finNames, p.fins) { var q = p; q.fins = $0; set(q) }
            VStack(alignment: .leading, spacing: 2) {
                Slider(value: Binding(get: { p.finLength }, set: { var q = p; q.finLength = $0; set(q) }), in: 0.4...2.0, step: 0.05) {
                    Text("Wing length \(Int(p.finLength * 100))%").monospacedDigit()
                }
                Slider(value: Binding(get: { p.finSpan }, set: { var q = p; q.finSpan = $0; set(q) }), in: 0.4...2.5, step: 0.05) {
                    Text("Wing span \(Int(p.finSpan * 100))%").monospacedDigit()
                }
                Slider(value: Binding(get: { p.finPosition }, set: { var q = p; q.finPosition = $0; set(q) }), in: 0...0.85, step: 0.01) {
                    Text("Wing position \(Int(p.finPosition * 100))%").monospacedDigit()
                }
                Text("Wings always fit the stretch of hull edge they sit on — they shorten rather than overhang a notch or open space.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            partPicker("Weapon pods", Self.podNames, p.pods) { var q = p; q.pods = $0; set(q) }
            Button {
                var g = SystemRandomNumberGenerator()
                var q = HullParams.random(using: &g); q.look = p.look; q.style = p.style
                set(q)
            } label: { Label("Randomize Parts", systemImage: "dice") }
            Text("Style, colours, pixel-art mode and flair live on the Customization tab. \(HullParams.combinations) base shapes × all the flair options.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { header("Hull parts") }

        Section {
            Picker("Placement", selection: Binding(get: { p.engineLayout }, set: { var q = p; q.engineLayout = $0; set(q) })) {
                ForEach(EngineLayout.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            partPicker("Engine style", Self.tailNames, p.tail) { var q = p; q.tail = $0; set(q) }
            Slider(value: Binding(get: { p.engineScale }, set: { var q = p; q.engineScale = $0; set(q) }), in: 0.5...1.8, step: 0.05) {
                Text("Size \(Int(p.engineScale * 100))%")
            }
            Picker("Baked exhaust plume", selection: Binding(get: { p.plume }, set: { var q = p; q.plume = $0; set(q) })) {
                Text("Off").tag(Amount.none); Text("Short").tag(Amount.light); Text("Long").tag(Amount.heavy)
            }
            .pickerStyle(.segmented)
            switch p.engineLayout {
            case .single:
                Text("One engine block on the stern.").font(.caption).foregroundStyle(.secondary)
            case .perProng:
                Text("An engine on every part of the hull that reaches the back — e.g. one per nacelle on a Y-wing-style layout.")
                    .font(.caption).foregroundStyle(.secondary)
            case .custom:
                Toggle("Mirror top ↔ bottom", isOn: Binding(get: { p.symmetricEngines }, set: { var q = p; q.symmetricEngines = $0; set(q) }))
                if p.customEngines.isEmpty {
                    Text("Pick the Engines tool (flame) and click where each engine should join the hull.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(p.customEngines.enumerated()), id: \.element.id) { i, e in
                    HStack {
                        Text("Engine \(i + 1)").foregroundStyle(selection == .engine(e.id) ? Color.accentColor : .primary)
                        Stepper("size \(e.size)", value: Binding(get: { e.size }, set: { var q = p; q.customEngines[i].size = $0; set(q) }), in: 8...70, step: 2)
                        Button { var q = p; q.customEngines.remove(at: i); set(q) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selection = .engine(e.id) }
                }
                if !p.customEngines.isEmpty {
                    Button("Clear All Engines") { var q = p; q.customEngines = []; set(q) }
                }
            }
        } header: { header("Engines") }
    }

    private func partPicker(_ title: String, _ names: [String], _ value: Int, _ set: @escaping (Int) -> Void) -> some View {
        Picker(title, selection: Binding(get: { value }, set: set)) {
            ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) }
        }
    }

    @ViewBuilder
    private func importedEditor(_ a: ImportedArt) -> some View {
        Section {
            if let img = PNG.image(a.base) {
                Image(decorative: img, scale: 1).resizable().scaledToFit().frame(maxHeight: 110)
                Text("\(img.width)×\(img.height) px at (\(a.x), \(a.y)). Use the Move Art tool to drag it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Replace Image…") { importArt() }
            Toggle("Use original floor image", isOn: Binding(
                get: { a.floor != nil },
                set: { if !$0 { var b = a; b.floor = nil; ship.art = .imported(b) } }))
                .disabled(a.floor == nil)
            Toggle("Use original wreckage pieces", isOn: Binding(
                get: { !a.gibs.isEmpty },
                set: { if !$0 { var b = a; b.gibs = []; ship.art = .imported(b) } }))
                .disabled(a.gibs.isEmpty)
            Text("Turn these off after big layout changes — Shipwright regenerates them from your rooms and image.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { header("Imported hull") }
    }

    @State private var mountLayout: MountLayout = .sides

    private var mountsEditor: some View {
        Section {
            HStack {
                Picker("Layout", selection: $mountLayout) {
                    ForEach(MountLayout.allCases) { Text($0.displayName).tag($0) }
                }
                Button("Place \(ship.weaponSlots)") { ship.autoPlaceMounts(mountLayout) }
            }
            Text("Weapons are drawn on the canvas exactly where FTL will draw them. Drag a mount with the Mounts tool to fine-tune.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Array(ship.mounts.enumerated()), id: \.element.id) { i, m in
                DisclosureGroup(isExpanded: Binding(get: { selection == .mount(m.id) },
                                                    set: { selection = $0 ? .mount(m.id) : .none })) {
                    Picker("Hangs from", selection: Binding(get: { m.side }, set: { ship.mounts[i].side = $0 })) {
                        Text("Top of hull").tag(WeaponMount.Side.top)
                        Text("Bottom of hull").tag(WeaponMount.Side.bottom)
                        Text("Front (bow)").tag(WeaponMount.Side.front)
                    }
                    Toggle("Points forward (rotate)", isOn: $ship.mounts[i].rotate)
                    Toggle("Mirrored", isOn: $ship.mounts[i].mirror)
                    Picker("Slides out when powered", selection: $ship.mounts[i].slide) {
                        ForEach(MountSlide.allCases, id: \.self) { Text($0 == .no ? "Doesn't slide" : $0.rawValue.capitalized).tag($0) }
                    }
                    HStack {
                        Stepper("X \(m.x)", value: $ship.mounts[i].x, in: -600...2000)
                        Stepper("Y \(m.y)", value: $ship.mounts[i].y, in: -600...1200)
                    }
                    HStack {
                        Button("Move Up") { ship.mounts.swapAt(i, max(0, i - 1)) }.disabled(i == 0)
                        Button("Delete Mount", role: .destructive) { ship.mounts.remove(at: i); selection = .none }
                    }
                } label: {
                    Text("Mount \(i + 1)\(i < ship.weapons.count ? " — " + (app.catalog?.weapon(ship.weapons[i])?.title ?? ship.weapons[i]) : " — empty")")
                }
            }
            Button("Add Mount") {
                var m = ship.mounts.last ?? WeaponMount(x: 100, y: -12, mirror: true, slide: .up)
                m.id = UUID(); m.x += 40
                ship.mounts.append(m)
                selection = .mount(m.id)
            }
        } header: { header("Weapon mounts (mount N carries weapon N)") }
    }

    private func importArt() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.png]
        p.message = "Choose a hull image (PNG with transparency)"
        guard p.runModal() == .OK, let url = p.url, let data = try? Data(contentsOf: url),
              let img = PNG.image(data) else { return }
        // centre the image on the rooms
        let gb = ship.gridBounds ?? (0, 0, 4, 2)
        let cx = (gb.minX + gb.maxX) * tileSize / 2, cy = (gb.minY + gb.maxY) * tileSize / 2
        ship.art = .imported(ImportedArt(base: data, x: cx - img.width / 2, y: cy - img.height / 2))
    }
}

// MARK: - Check

struct CheckPane: View {
    @EnvironmentObject var app: AppModel
    @Binding var ship: Ship
    let export: () -> Void
    let exportToMods: () -> Void

    var body: some View {
        let issues = Validator.check(ship, catalog: app.catalog)
        Section {
            if issues.isEmpty {
                Label("Ready to export", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            }
            ForEach(issues) { i in
                Label(i.message, systemImage: i.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(i.severity == .error ? .red : .orange)
                    .font(.callout)
            }
            if issues.contains(where: { $0.message.contains("Optimise Shaped Rooms") }) {
                Button {
                    var t = ship; t.resplitAllShapes(); ship = t
                } label: { Label("Optimise Shaped Rooms", systemImage: "square.split.2x2") }
            }
            if !ship.strandedRooms.isEmpty {
                Button {
                    var t = ship
                    let n = t.addMissingDoors()
                    ship = t
                    if n == 0 { NSSound.beep() }
                } label: { Label("Add Missing Doors", systemImage: "door.left.hand.open") }
                Text("Adds one door from each cut-off room to a neighbouring room. Rooms that don't touch any other room need to be moved first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: { header("Validation") }

        Section {
            Button { export() } label: { Label("Export .ftl Mod…", systemImage: "square.and.arrow.up") }
                .disabled(issues.contains { $0.severity == .error })
            Button { exportToMods() } label: { Label("Export to Mods Folder", systemImage: "tray.and.arrow.down") }
                .disabled(issues.contains { $0.severity == .error } || app.modsFolder == nil)
            if app.modsFolder == nil {
                Text("Set Slipstream's mods folder in Settings (⌘,) to export straight into it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Then open Slipstream Mod Manager, tick the mod and press Patch. Errors block export; warnings are advice.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { header("Export") }
    }
}

func header(_ s: String) -> some View {
    Text(s.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
}

/// How the ship breaks apart when destroyed.
struct WreckageSection: View {
    @Binding var wreck: WreckSettings
    var body: some View {
        Section {
            Picker("Break style", selection: $wreck.style) {
                ForEach(BreakStyle.allCases) { Text($0.displayName).tag($0) }
            }
            Text(wreck.style.blurb).font(.caption).foregroundStyle(.secondary)
            Slider(value: $wreck.jaggedness, in: 0...1) { Text("Jaggedness") }
            Toggle("Scorched edges", isOn: $wreck.scorch)
            Toggle("Torn pipes & wires", isOn: $wreck.debris)
            HStack {
                Button { wreck.seed += 1 } label: { Label("Reshuffle", systemImage: "shuffle") }
                Spacer()
                Text("Preview it in the Destruction view (⌥⌘3).").font(.caption).foregroundStyle(.secondary)
            }
        } header: { header("Wreckage") }
    }
}
