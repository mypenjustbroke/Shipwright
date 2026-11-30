import SwiftUI
import ShipwrightCore

struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @State private var testResult: String?

    @ViewBuilder
    private func pathStatus(_ url: URL?, isFolder: Bool) -> some View {
        if let url {
            var dir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &dir)
            let ok = exists && dir.boolValue == isFolder
            Label(ok ? url.path : (exists ? (isFolder ? "That's a file, not a folder" : "That's a folder — point to the command file inside it") : "Not found: \(url.path)"),
                  systemImage: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.caption).foregroundStyle(ok ? .green : .red)
                .lineLimit(2).truncationMode(.middle)
        }
    }

    var body: some View {
        Form {
            Section("You") {
                TextField("Your name", text: $app.username)
                Text("Used for attribution: ships you create are credited to you; ships you edit credit you as the customizer. Existing creators are never changed.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Terms of Use") { LegalWindows.show(.terms) }
                    Button("Privacy Policy") { LegalWindows.show(.privacy) }
                    Spacer()
                    if let d = app.agreedDate {
                        Text("Agreed \(d.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("FTL game data") {
                LabeledContent("ftl.dat") {
                    Text(app.resolvedDatURL?.path ?? "Not found")
                        .font(.caption).foregroundStyle(app.resolvedDatURL == nil ? .red : .secondary)
                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    Button("Choose FTL.app or ftl.dat…") { app.chooseDat() }
                    if !app.datPath.isEmpty { Button("Use Steam Default") { app.datPath = ""; app.reload() } }
                    Button("Reload") { app.reload() }
                }
                if let e = app.loadError { Text(e).foregroundStyle(.red).font(.caption) }
                if let c = app.catalog {
                    Text("\(c.playerShips.count) player ships · \(c.weapons.count) weapons · \(c.drones.count) drones · \(c.augments.count) augments")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                TextField("Mods folder", text: $app.modsFolderPath, prompt: Text("Paste a folder path, e.g. ~/Games/SlipstreamModManager/mods"))
                    .onSubmit { app.modsFolderPath = AppModel.cleanPath(app.modsFolderPath) }
                pathStatus(app.modsFolder, isFolder: true)
                HStack {
                    Button("Choose Folder…") { app.chooseModsFolder() }
                    if let m = app.modsFolder { Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([m]) } }
                }
                Text("“Export to Mods Folder” (⇧⌘E) saves the .ftl straight here — normally Slipstream Mod Manager's mods folder. Paste a path (quotes, ~ and Terminal-style escapes are fine) or choose one.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                HStack { Text("Export destination"); PathHelpButton(topic: .modsFolder) }
            }
            Section {
                TextField("Slipstream command", text: $app.slipstreamCommand, prompt: Text("Paste the path to modman.command, Slipstream.app or modman.jar"))
                    .onSubmit { app.slipstreamCommand = AppModel.cleanPath(app.slipstreamCommand) }
                pathStatus(app.slipstreamURL, isFolder: false)
                Picker("When you choose to open Slipstream", selection: $app.slipstreamMode) {
                    Text("Open Slipstream").tag("open")
                    Text("Patch this ship and launch FTL").tag("patch")
                }
                .pickerStyle(.radioGroup)
                if app.slipstreamMode == "patch" {
                    Label("Patching uses only the ship you just exported (Slipstream's --patch). Other mods you normally tick in Slipstream won't be applied in that run.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    Button("Choose…") { app.chooseSlipstream() }
                    Button("Test: Open Slipstream") {
                        let mode = app.slipstreamMode
                        app.slipstreamMode = "open"
                        defer { app.slipstreamMode = mode }
                        do { testResult = try app.runSlipstream(mod: nil) } catch { testResult = error.localizedDescription }
                    }
                    .disabled(app.slipstreamURL == nil)
                }
                if let t = testResult { Text(t).font(.caption).foregroundStyle(.secondary) }
                Text("After an export to the mods folder, Shipwright offers to open Slipstream using this. Leave it empty to skip.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                HStack { Text("Slipstream"); PathHelpButton(topic: .slipstream) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .padding()
    }
}


/// "?" button beside a path field, with step-by-step instructions and Slipstream links.
struct PathHelpButton: View {
    enum Topic { case modsFolder, slipstream }
    let topic: Topic
    @State private var shown = false

    static let forumGuide = URL(string: "https://subsetgames.com/forum/viewtopic.php?p=53693")!
    static let github = URL(string: "https://github.com/Vhati/Slipstream-Mod-Manager")!

    var body: some View {
        Button { shown.toggle() } label: { Image(systemName: "questionmark.circle") }
            .buttonStyle(.borderless)
            .help("How do I set this?")
            .popover(isPresented: $shown, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(topic == .modsFolder ? "Finding Slipstream's mods folder" : "Finding Slipstream's command")
                        .font(.headline)
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1).").monospacedDigit().foregroundStyle(.secondary)
                            Text(step).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Tip: in Finder, hold ⌥ (Option) and right-click the item ▸ “Copy … as Pathname”, then paste it here.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Text("Don't have Slipstream yet?").font(.subheadline.weight(.semibold))
                    HStack {
                        Link("Download & guide (FTL forum)", destination: Self.forumGuide)
                        Link("Slipstream on GitHub", destination: Self.github)
                    }
                    .font(.callout)
                }
                .padding(16)
                .frame(width: 380)
            }
    }

    private var steps: [String] {
        switch topic {
        case .modsFolder:
            return ["Download Slipstream Mod Manager and unzip it somewhere you'll keep it (for example your Documents folder).",
                    "Open the unzipped “SlipstreamModManager” folder. Inside it is a folder named “mods” — that's the one.",
                    "Paste its path here, or click “Choose Folder…” and select that “mods” folder.",
                    "A green tick means Shipwright found it. Export (⇧⌘E) will now save your ship straight into it."]
        case .slipstream:
            return ["In the same “SlipstreamModManager” folder, find “modman.command” (the Mac launcher).",
                    "The first time, right-click it ▸ Open and confirm, so macOS allows it to run.",
                    "Paste its path here, or click “Choose…” and select “modman.command”. (A Slipstream app or modman.jar also works.)",
                    "Click “Test: Open Slipstream” to check. After each export, Shipwright will offer to open it so you can tick your ship and press Patch."]
        }
    }
}
