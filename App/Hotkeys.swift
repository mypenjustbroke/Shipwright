import SwiftUI
import AppKit

/// Everything that can have a keyboard shortcut. Shown in the menus and editable in Settings ▸ Shortcuts.
enum HotkeyAction: String, CaseIterable, Identifiable, Codable {
    case viewEditor, viewExterior, viewDestruction, animateWeapons, playDestruction
    case toolSelect, toolRooms, toolShape, toolDoors, toolMounts, toolEngines, toolArt
    case zoomIn, zoomOut, zoomActual, centre, toggleGrid, toggleShield
    case joinRooms, addMissingDoors, exportFile, exportToMods

    var id: String { rawValue }

    var title: String {
        switch self {
        case .viewEditor: return "Editor View"
        case .viewExterior: return "Exterior View"
        case .viewDestruction: return "Destruction View"
        case .animateWeapons: return "Animate Weapons"
        case .playDestruction: return "Play Destruction"
        case .toolSelect: return "Select Tool"
        case .toolRooms: return "Rooms Tool"
        case .toolShape: return "Shape Tool"
        case .toolDoors: return "Doors Tool"
        case .toolMounts: return "Mounts Tool"
        case .toolEngines: return "Engines Tool"
        case .toolArt: return "Move Art Tool"
        case .zoomIn: return "Zoom In"
        case .zoomOut: return "Zoom Out"
        case .zoomActual: return "Actual Size"
        case .centre: return "Centre on Ship"
        case .toggleGrid: return "Show/Hide Grid"
        case .toggleShield: return "Show/Hide Shield Outline"
        case .joinRooms: return "Join Selected Rooms"
        case .addMissingDoors: return "Add Missing Doors"
        case .exportFile: return "Export .ftl Mod…"
        case .exportToMods: return "Export to Mods Folder"
        }
    }

    var group: String {
        switch self {
        case .viewEditor, .viewExterior, .viewDestruction, .animateWeapons, .playDestruction: return "Views"
        case .toolSelect, .toolRooms, .toolShape, .toolDoors, .toolMounts, .toolEngines, .toolArt: return "Tools"
        case .zoomIn, .zoomOut, .zoomActual, .centre, .toggleGrid, .toggleShield: return "Canvas"
        case .joinRooms, .addMissingDoors, .exportFile, .exportToMods: return "Ship"
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .viewEditor: return KeyCombo("1", .command, .option)
        case .viewExterior: return KeyCombo("2", .command, .option)
        case .viewDestruction: return KeyCombo("3", .command, .option)
        case .animateWeapons: return KeyCombo("a", .command, .option)
        case .playDestruction: return KeyCombo("b", .command, .option)
        case .toolSelect: return KeyCombo("1", .command)
        case .toolRooms: return KeyCombo("2", .command)
        case .toolShape: return KeyCombo("3", .command)
        case .toolDoors: return KeyCombo("4", .command)
        case .toolMounts: return KeyCombo("5", .command)
        case .toolEngines: return KeyCombo("6", .command)
        case .toolArt: return KeyCombo("7", .command)
        case .zoomIn: return KeyCombo("=", .command)
        case .zoomOut: return KeyCombo("-", .command)
        case .zoomActual: return KeyCombo("0", .command)
        case .centre: return KeyCombo("c", .command, .option)
        case .toggleGrid: return KeyCombo("g", .command, .option)
        case .toggleShield: return KeyCombo("s", .command, .option)
        case .joinRooms: return KeyCombo("j", .command)
        case .addMissingDoors: return KeyCombo("m", .command, .option)
        case .exportFile: return KeyCombo("e", .command)
        case .exportToMods: return KeyCombo("e", .command, .shift)
        }
    }

    static var groups: [String] { ["Views", "Tools", "Canvas", "Ship"] }
}

struct KeyCombo: Codable, Hashable {
    enum Mod: String, Codable, CaseIterable { case command, shift, option, control }
    var key: String               // single character, lower-case
    var mods: Set<Mod>

    init(_ key: String, _ mods: Mod...) { self.key = key.lowercased(); self.mods = Set(mods) }
    init(key: String, mods: Set<Mod>) { self.key = key.lowercased(); self.mods = mods }

    var display: String {
        var s = ""
        if mods.contains(.control) { s += "⌃" }
        if mods.contains(.option) { s += "⌥" }
        if mods.contains(.shift) { s += "⇧" }
        if mods.contains(.command) { s += "⌘" }
        let names: [String: String] = [" ": "Space", "\r": "↩", "\t": "⇥", "\u{1b}": "⎋", "\u{7f}": "⌫"]
        return s + (names[key] ?? key.uppercased())
    }

    var equivalent: KeyEquivalent { KeyEquivalent(Character(key)) }

    var modifiers: EventModifiers {
        var m: EventModifiers = []
        if mods.contains(.command) { m.insert(.command) }
        if mods.contains(.shift) { m.insert(.shift) }
        if mods.contains(.option) { m.insert(.option) }
        if mods.contains(.control) { m.insert(.control) }
        return m
    }

    /// Build from a key-down event (nil for bare modifier presses).
    init?(event: NSEvent) {
        guard let chars = event.charactersIgnoringModifiers?.lowercased(), let c = chars.first else { return nil }
        var m = Set<Mod>()
        let f = event.modifierFlags
        if f.contains(.command) { m.insert(.command) }
        if f.contains(.shift) { m.insert(.shift) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.control) { m.insert(.control) }
        self.init(key: String(c), mods: m)
    }
}

/// User-customisable shortcuts, persisted in UserDefaults. `nil` in the map = deliberately unassigned.
@MainActor
final class Hotkeys: ObservableObject {
    static let shared = Hotkeys()
    private static let storeKey = "hotkeys.v1"

    @Published private var overrides: [HotkeyAction: KeyCombo?] = [:]

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.storeKey),
           let raw = try? JSONDecoder().decode([String: KeyCombo?].self, from: d) {
            for (k, v) in raw { if let a = HotkeyAction(rawValue: k) { overrides[a] = v } }
        }
    }

    func combo(_ a: HotkeyAction) -> KeyCombo? {
        if let o = overrides[a] { return o }
        return a.defaultCombo
    }

    func set(_ a: HotkeyAction, _ c: KeyCombo?) {
        overrides[a] = .some(c)
        save()
    }

    func reset(_ a: HotkeyAction) { overrides[a] = nil; save() }
    func resetAll() { overrides = [:]; save() }

    func isCustom(_ a: HotkeyAction) -> Bool { overrides[a] != nil }

    /// Other actions already using this combo.
    func conflicts(for a: HotkeyAction) -> [HotkeyAction] {
        guard let c = combo(a) else { return [] }
        return HotkeyAction.allCases.filter { $0 != a && combo($0) == c }
    }

    private func save() {
        var raw: [String: KeyCombo?] = [:]
        for (k, v) in overrides { raw[k.rawValue] = v }
        if let d = try? JSONEncoder().encode(raw) { UserDefaults.standard.set(d, forKey: Self.storeKey) }
    }
}

extension View {
    /// Attach a (possibly unassigned) customisable shortcut.
    @ViewBuilder
    func hotkey(_ combo: KeyCombo?) -> some View {
        if let combo { keyboardShortcut(combo.equivalent, modifiers: combo.modifiers) } else { self }
    }
}

// MARK: - menus

struct EditorActions {
    var perform: (HotkeyAction) -> Void
}

private struct EditorActionsKey: FocusedValueKey { typealias Value = EditorActions }

extension FocusedValues {
    var editorActions: EditorActions? {
        get { self[EditorActionsKey.self] }
        set { self[EditorActionsKey.self] = newValue }
    }
}

/// Menu items for a group of actions, using the current shortcuts.
struct HotkeyMenuItems: View {
    @ObservedObject var hotkeys = Hotkeys.shared
    @FocusedValue(\.editorActions) var actions
    let group: String

    var body: some View {
        ForEach(HotkeyAction.allCases.filter { $0.group == group }) { a in
            Button(a.title) { actions?.perform(a) }
                .hotkey(hotkeys.combo(a))
                .disabled(actions == nil)
        }
    }
}

// MARK: - Settings ▸ Shortcuts

struct ShortcutsSettingsView: View {
    @ObservedObject var hotkeys = Hotkeys.shared
    @State private var recording: HotkeyAction?
    @State private var monitor: Any?

    var body: some View {
        Form {
            ForEach(HotkeyAction.groups, id: \.self) { g in
                Section(g) {
                    ForEach(HotkeyAction.allCases.filter { $0.group == g }) { a in
                        row(a)
                    }
                }
            }
            Section {
                Button("Restore All Defaults") { hotkeys.resetAll() }
                Text("Click a shortcut, then press the new key combination. Esc cancels, Delete clears it. Shortcuts also appear in the Tools, View and File menus.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onDisappear { stopRecording() }
    }

    private func row(_ a: HotkeyAction) -> some View {
        HStack {
            Text(a.title)
            Spacer()
            let conflicts = hotkeys.conflicts(for: a)
            if !conflicts.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help("Also used by: " + conflicts.map(\.title).joined(separator: ", "))
            }
            Button {
                recording == a ? stopRecording() : startRecording(a)
            } label: {
                Text(recording == a ? "Press keys…" : (hotkeys.combo(a)?.display ?? "None"))
                    .monospaced()
                    .frame(minWidth: 90)
            }
            .buttonStyle(.bordered)
            .tint(recording == a ? .accentColor : nil)
            Button { hotkeys.reset(a) } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.borderless)
                .help("Restore default (\(a.defaultCombo?.display ?? "none"))")
                .opacity(hotkeys.isCustom(a) ? 1 : 0)
                .disabled(!hotkeys.isCustom(a))
        }
    }

    private func startRecording(_ a: HotkeyAction) {
        stopRecording()
        recording = a
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stopRecording(); return nil }                         // Esc: cancel
            if e.keyCode == 51 || e.keyCode == 117 { hotkeys.set(a, nil); stopRecording(); return nil }   // Delete: clear
            if let c = KeyCombo(event: e) {
                hotkeys.set(a, c)
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = nil
    }
}
