import SwiftUI
import UniformTypeIdentifiers
import ShipwrightCore

enum Tool: String, CaseIterable, Identifiable {
    case select, room, shape, door, mount, engine, art
    var id: String { rawValue }
    var label: String {
        switch self {
        case .select: return "Select"
        case .room: return "Rooms"
        case .shape: return "Shape"
        case .door: return "Doors"
        case .mount: return "Mounts"
        case .engine: return "Engines"
        case .art: return "Move Art"
        }
    }
    var icon: String {
        switch self {
        case .select: return "cursorarrow"
        case .room: return "square.dashed"
        case .shape: return "scribble.variable"
        case .door: return "door.left.hand.open"
        case .mount: return "scope"
        case .engine: return "flame"
        case .art: return "hand.draw"
        }
    }
    var help: String {
        switch self {
        case .select: return "Click to select rooms, doors and mounts. Drag rooms to move them; drag a room's corner to resize."
        case .room: return "Drag on empty grid to draw a room. Drag an existing room to move it."
        case .shape: return "Paint tiles to sketch any room shape (drag over painted tiles or ⌥-drag to erase). Press Return or “Create Room”."
        case .door: return "Click a wall between two rooms (or a room and space) to add/remove a door or airlock."
        case .mount: return "Click to add a weapon mount; drag to move one."
        case .engine: return "Click where an engine should join the hull (it faces backwards); drag to move. Switches engines to Custom placement."
        case .art: return "Drag to position your imported hull image under the rooms."
        }
    }
}

enum Selection: Equatable {
    case none, room(UUID), door(UUID), mount(UUID), engine(UUID)
}

enum ViewMode: String, CaseIterable, Identifiable {
    case editor, exterior, destruction
    var id: String { rawValue }
    var label: String { switch self { case .editor: return "Editor"; case .exterior: return "Exterior"; case .destruction: return "Destruction" } }
    var icon: String { switch self { case .editor: return "square.grid.3x3"; case .exterior: return "airplane"; case .destruction: return "burst" } }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case ship = "Ship", rooms = "Systems", loadout = "Loadout", hull = "Hull", customize = "Customization", check = "Check"
    var id: String { rawValue }
}

/// Live hull preview for the canvas.
struct Preview {
    var hull: CGImage
    var x: Int, y: Int
    var floor: CGImage?
    var fx: Int, fy: Int
}

struct PreviewKey: Hashable {
    var rooms: [Room]
    var mounts: [WeaponMount]
    var weapons: [String]
    var art: ArtMode
    var catalogLoaded: Bool
}

struct EditorView: View {
    @EnvironmentObject var app: AppModel
    @Binding var document: ShipDocument
    @Environment(\.undoManager) private var undo

    @State private var tool: Tool = .select
    @State private var hostWindow: NSWindow?
    @State private var selection: Selection = .none
    @State private var zoom: CGFloat = 1.0
    @State private var tab: InspectorTab = .ship
    @State private var preview: Preview?
    @State private var draft: Ship?            // in-flight drag edits (committed on mouse-up)
    @State private var alert: AlertInfo?
    @State private var toastText: String?
    @State private var banner: ExportBanner?
    @State private var lastExport: URL?
    @State private var showGrid = true
    @State private var showShield = true
    @State private var recenter = 0
    @State private var pendingShape: Set<Tile> = []
    @State private var multiSelect: Set<UUID> = []
    @State private var mirrorMode: MirrorMode = .off
    @State private var mirrorAxisOverride: Int?        // doubled tiles; nil = ship centre
    @State private var viewMode: ViewMode = .editor
    @State private var animateToken = 0
    @State private var destroyToken = 0

    struct AlertInfo: Identifiable { let id = UUID(); let title: String; let message: String }

    init(document: Binding<ShipDocument>, initialTab: InspectorTab = .ship, initialSelection: Selection? = nil,
         initialTool: Tool = .select, initialShape: Set<Tile> = [], initialMirror: MirrorMode = .off,
         initialMultiSelect: Set<UUID> = [], initialViewMode: ViewMode = .editor) {
        _document = document
        _tab = State(initialValue: initialTab)
        _selection = State(initialValue: initialSelection ?? .none)
        _tool = State(initialValue: initialTool)
        _pendingShape = State(initialValue: initialShape)
        _mirrorMode = State(initialValue: initialMirror)
        _multiSelect = State(initialValue: initialMultiSelect)
        _viewMode = State(initialValue: initialViewMode)
    }

    private var ship: Ship { draft ?? document.ship }

    var body: some View {
        VStack(spacing: 0) {
        exportBanner
        HSplitView {
            VStack(spacing: 0) {
                switch viewMode {
                case .editor:
                    CanvasView(ship: ship, preview: preview, tool: tool, selection: $selection, zoom: zoom,
                               showGrid: showGrid, showShield: showShield, catalog: app.catalog,
                               draft: $draft, commit: commit, recenterToken: recenter, pendingShape: $pendingShape,
                               mirrorMode: mirrorMode, mirrorAxis2: mirrorAxis2, multiSelect: $multiSelect)
                    Divider()
                    HStack {
                        Image(systemName: tool.icon)
                        Text(tool.help).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Text("\(ship.rooms.count) rooms · \(ship.doors.count) doors · \(ship.mounts.count) mounts")
                            .font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                case .exterior:
                    ExteriorView(ship: document.ship, zoom: zoom, animateToken: animateToken)
                case .destruction:
                    DestructionView(ship: document.ship, zoom: zoom, playToken: destroyToken,
                                    wreck: Binding(get: { document.ship.wreckSettings }, set: { if $0 != document.ship.wreckSettings { document.ship.wreckSettings = $0 } }))
                }
            }
            .frame(minWidth: 620)

            // SwiftUI marks the document edited on any write, even an identical one, so only write real changes
            InspectorView(ship: Binding(get: { document.ship }, set: { if $0 != document.ship { document.ship = $0 } }), preview: preview,
                          pendingShape: $pendingShape, createShape: createShape, tool: tool,
                          mirrorMode: $mirrorMode, mirrorAxisOverride: $mirrorAxisOverride, mirrorAxis2: mirrorAxis2,
                          multiSelect: $multiSelect, joinRooms: joinSelected,
                          selection: $selection, tab: $tab, export: exportFile, exportToMods: exportToMods)
                .frame(minWidth: 330, idealWidth: 360, maxWidth: 460)
        }
        }
        .overlay(alignment: .top) { toastView }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("View", selection: $viewMode) {
                    ForEach(ViewMode.allCases) { m in Label(m.label, systemImage: m.icon).tag(m) }
                }
                .pickerStyle(.segmented)
                .help("Editor / Exterior / Destruction view")
            }
            ToolbarItem(placement: .navigation) {
                Picker("Tool", selection: $tool) {
                    ForEach(availableTools) { t in Label(t.label, systemImage: t.icon).tag(t) }
                }
                .pickerStyle(.segmented)
                .help("Editing tool")
                .disabled(viewMode != .editor)
            }
            ToolbarItemGroup {
                Button { exportToMods() } label: { Label("Export", systemImage: "shippingbox").labelStyle(.titleAndIcon) }
                    .help("Export to Slipstream's mods folder (⇧⌘E)")
                Button { recenter += 1 } label: { Label("Centre", systemImage: "scope") }.help("Scroll to the ship")
                Toggle(isOn: $showGrid) { Label("Grid", systemImage: "grid") }.help("Show grid")
                Toggle(isOn: $showShield) { Label("Shield", systemImage: "shield") }.help("Show shield ellipse")
                Button { zoom = max(0.4, zoom / 1.25) } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                Button { zoom = 1 } label: { Text("\(Int(zoom * 100))%").monospacedDigit().frame(width: 44) }
                    .help("Actual size")
                Button { zoom = min(3, zoom * 1.25) } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
                Menu {
                    Button("Export to Slipstream Mods Folder") { exportToMods() }
                    Button("Export to Custom Location…") { exportFile() }
                } label: { Label("Share", systemImage: "square.and.arrow.up") }
                    .help("Export the ship as a .ftl mod")
            }
        }
        .overlay {
            if !app.hasAgreed {
                ZStack {
                    Rectangle().fill(.regularMaterial)
                    OnboardingView().environmentObject(app)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)).shadow(radius: 20))
                }
            }
        }
        .onChange(of: document.ship) { _, new in
            // credit whoever is editing: first person = creator (fixed), anyone else = latest customizer
            guard app.hasAgreed, !document.needsSetup else { return }
            var s = new
            s.recordEdit(by: app.username)
            if s.creator != new.creator || s.lastEditor != new.lastEditor { document.ship = s }
        }
        .focusedSceneValue(\.editorActions, EditorActions(perform: perform))
        .background(WindowAccessor { window in hostWindow = window; SingleDocumentWindow.adopt(window); keepBlankDocumentClean() })
        .onChange(of: document.ship) { _, _ in keepBlankDocumentClean() }
        .onChange(of: document.needsSetup) { _, _ in keepBlankDocumentClean() }
        .onDeleteCommand(perform: deleteSelection)
        .onExitCommand { multiSelect = [] }
        .onChange(of: multiSelect) { _, m in if m.count >= 2 { tab = .rooms } }
        .onKeyPress(.return) {
            guard tool == .shape, !pendingShape.isEmpty else { return .ignored }
            createShape(); return .handled
        }
        .task(id: PreviewKey(rooms: ship.rooms, mounts: ship.mounts, weapons: ship.weapons, art: ship.art, catalogLoaded: app.catalog != nil)) {
            let snapshot = ship
            let catalog = app.catalog
            try? await Task.sleep(nanoseconds: draft == nil ? 30_000_000 : 90_000_000)
            if Task.isCancelled { return }
            let p = await Task.detached(priority: .userInitiated) { () -> Preview? in
                guard let r = ArtRenderer.preview(snapshot, catalog: catalog) else { return nil }
                return Preview(hull: r.hull, x: r.x, y: r.y, floor: r.floor, fx: r.fx, fy: r.fy)
            }.value
            if !Task.isCancelled { preview = p }
        }
        .onChange(of: tool) { _, t in if t == .door || t == .room || t == .shape { tab = .rooms } }
        .onChange(of: selection) { _, s in
            if case .room = s { tab = .rooms } else if case .mount = s { tab = .hull } else if case .engine = s { tab = .hull }
        }
        .sheet(isPresented: Binding(get: { document.needsSetup && app.hasAgreed }, set: { _ in })) {
            SetupView(document: $document, cancel: closeBlankDocument).environmentObject(app)
        }
        .alert(item: $alert) { a in Alert(title: Text(a.title), message: Text(a.message)) }
    }

    /// A document still on the New Ship screen has nothing to save: keep it un-edited so closing or
    /// quitting never asks "Save Untitled?" (that prompt can't show over the setup sheet, which
    /// used to leave Quit stuck).
    private func keepBlankDocumentClean() {
        guard document.needsSetup, let w = hostWindow else { return }
        DispatchQueue.main.async {
            (w.windowController?.document as? NSDocument)?.updateChangeCount(.changeCleared)
            w.isDocumentEdited = false
        }
    }

    /// New Ship ▸ Cancel: close this blank window without a save prompt.
    private func closeBlankDocument() {
        guard let w = hostWindow else { return }
        if let doc = w.windowController?.document as? NSDocument {
            doc.updateChangeCount(.changeCleared)
            doc.close()
        } else {
            w.close()
        }
    }

    private var availableTools: [Tool] {
        if case .imported = ship.art { return Tool.allCases.filter { $0 != .engine } }
        return Tool.allCases.filter { $0 != .art }
    }

    func perform(_ a: HotkeyAction) {
        switch a {
        case .viewEditor: viewMode = .editor
        case .viewExterior: viewMode = .exterior
        case .viewDestruction: viewMode = .destruction
        case .animateWeapons: viewMode = .exterior; animateToken += 1
        case .playDestruction: viewMode = .destruction; destroyToken += 1
        case .toolSelect: pick(.select)
        case .toolRooms: pick(.room)
        case .toolShape: pick(.shape)
        case .toolDoors: pick(.door)
        case .toolMounts: pick(.mount)
        case .toolEngines: pick(.engine)
        case .toolArt: pick(.art)
        case .zoomIn: zoom = min(3, zoom * 1.25)
        case .zoomOut: zoom = max(0.4, zoom / 1.25)
        case .zoomActual: zoom = 1
        case .centre: viewMode = .editor; recenter += 1
        case .toggleGrid: showGrid.toggle()
        case .toggleShield: showShield.toggle()
        case .joinRooms: joinSelected()
        case .addMissingDoors:
            var s = document.ship
            if s.addMissingDoors() > 0 { document.ship = s } else { NSSound.beep() }
        case .exportFile: exportFile()
        case .exportToMods: exportToMods()
        }
    }

    private func pick(_ t: Tool) {
        guard availableTools.contains(t) else { NSSound.beep(); return }
        viewMode = .editor
        tool = t
    }

    func joinSelected() {
        guard multiSelect.count >= 2 else { return }
        var s = document.ship
        do {
            let r = try s.joinRooms(multiSelect)
            document.ship = s
            multiSelect = []
            selection = .room(r.main)
            tab = .rooms
            if !r.dropped.isEmpty {
                let names = r.dropped.map(\.displayName).joined(separator: ", ")
                alert = AlertInfo(title: "Rooms joined", message: "A room can only hold one system (Medbay + Clone Bay can share), so the largest room's system was kept and \(names) was removed. Press ⌘Z to undo, or assign \(names) to another room.")
            }
        } catch {
            alert = AlertInfo(title: "Can't join those rooms", message: "\(error)")
        }
    }

    /// Effective mirror axis (doubled tiles).
    var mirrorAxis2: Int {
        mirrorAxisOverride ?? Mirror.autoAxis2(document.ship, mode: mirrorMode, fallback: pendingShape)
    }

    func createShape() {
        var s = document.ship
        do {
            let id = try s.makeShapedRoom(pendingShape, mirror: mirrorMode, axis2: mirrorAxis2)
            document.ship = s
            pendingShape = []
            selection = .room(id)
            tab = .rooms
        } catch {
            alert = AlertInfo(title: "Can't make that room", message: "\(error)")
        }
    }

    private func commit(_ s: Ship) {
        draft = nil
        if s != document.ship { document.ship = s }
    }

    private func deleteSelection() {
        var s = document.ship
        switch selection {
        case .room(let id): s.deleteRoomOrGroup(id: id)
        case .door(let id): s.doors.removeAll { $0.id == id }
        case .mount(let id): s.mounts.removeAll { $0.id == id }
        case .engine(let id):
            if case .generated(var p) = s.art { p.customEngines.removeAll { $0.id == id }; s.art = .generated(p) }
        case .none: return
        }
        selection = .none
        document.ship = s
    }

    // MARK: export

    private func exportData() -> Data? {
        do { return try ModExporter.ftlData(for: document.ship, catalog: app.catalog) }
        catch {
            tab = .check
            alert = AlertInfo(title: "Can't export yet", message: "\(error)")
            return nil
        }
    }

    private var exportFileName: String {
        let base = document.ship.name.replacingOccurrences(of: "[^A-Za-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return (base.isEmpty ? "Ship" : base) + ".ftl"
    }

    /// Custom location (Save panel). Success shows a toast, not a dialog.
    func exportFile() {
        guard let data = exportData() else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = [.ftlMod]
        p.nameFieldStringValue = exportFileName
        if let m = app.modsFolder { p.directoryURL = m }
        guard p.runModal() == .OK, let url = p.url else { return }
        if write(data, to: url) { toast("Exported \(url.lastPathComponent) to \(url.deletingLastPathComponent().lastPathComponent)") }
    }

    /// Toolbar Export: straight into Slipstream's mods folder, then offer to open Slipstream.
    func exportToMods() {
        guard let data = exportData() else { return }
        guard let folder = app.modsFolder, FileManager.default.fileExists(atPath: folder.path) else {
            // no mods folder: keep the work safe in Downloads and send them to Preferences
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
            let url = downloads.appendingPathComponent(exportFileName)
            let saved = write(data, to: url)
            let a = NSAlert()
            a.alertStyle = .warning
            a.messageText = "No Slipstream mods folder set"
            a.informativeText = (saved ? "Your ship was saved to your Downloads folder as \(url.lastPathComponent) instead.\n\n" : "")
                + "To export straight into Slipstream, set its mods folder in Preferences ▸ General ▸ Export destination."
            a.addButton(withTitle: "Open Preferences")
            a.addButton(withTitle: saved ? "Show in Finder" : "OK")
            a.addButton(withTitle: "Close")
            switch a.runModal() {
            case .alertFirstButtonReturn: openPreferences()
            case .alertSecondButtonReturn where saved: NSWorkspace.shared.activateFileViewerSelecting([url])
            default: break
            }
            return
        }
        let url = folder.appendingPathComponent(exportFileName)
        guard write(data, to: url) else { return }
        toast("Exported \(url.lastPathComponent) to Slipstream's mods folder")
        lastExport = url
        banner = app.slipstreamURL != nil ? .openSlipstream : .needSlipstreamPath
    }

    private func openPreferences() {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    private func toast(_ text: String) {
        withAnimation { toastText = text }
        let mine = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { if toastText == mine { withAnimation { toastText = nil } } }
    }

    @discardableResult
    private func write(_ data: Data, to url: URL) -> Bool {
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            alert = AlertInfo(title: "Export failed", message: error.localizedDescription)
            return false
        }
    }

    // MARK: export banner (top of window)

    enum ExportBanner { case openSlipstream, needSlipstreamPath }

    @ViewBuilder
    private var exportBanner: some View {
        if let b = banner {
            HStack(spacing: 12) {
                Image(systemName: b == .openSlipstream ? "shippingbox.and.arrow.backward" : "questionmark.folder")
                    .foregroundStyle(.secondary)
                switch b {
                case .openSlipstream:
                    Text("Open Slipstream to patch your ship into FTL?")
                    Spacer()
                    Button("Not Now") { withAnimation { banner = nil } }
                    Button("Open Slipstream") {
                        withAnimation { banner = nil }
                        do { toast(try app.runSlipstream(mod: lastExport)) }
                        catch { alert = AlertInfo(title: "Couldn't start Slipstream", message: error.localizedDescription) }
                    }
                    .buttonStyle(.borderedProminent)
                case .needSlipstreamPath:
                    Text("Set Slipstream's path in Preferences to open it from here and patch your ship into FTL.")
                    Spacer()
                    Button("Not Now") { withAnimation { banner = nil } }
                    Button("Open Preferences") { withAnimation { banner = nil }; openPreferences() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let t = toastText {
            Label(t, systemImage: "checkmark.circle.fill")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(.regularMaterial))
                .overlay(Capsule().strokeBorder(.green.opacity(0.5)))
                .shadow(radius: 6, y: 2)
                .padding(.top, banner == nil ? 12 : 56)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }
}
