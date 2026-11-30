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
            Section("Export destination") {
                TextField("Mods folder", text: $app.modsFolderPath, prompt: Text("Paste a folder path, e.g. ~/Games/SlipstreamModManager/mods"))
                    .onSubmit { app.modsFolderPath = AppModel.cleanPath(app.modsFolderPath) }
                pathStatus(app.modsFolder, isFolder: true)
                HStack {
                    Button("Choose Folder…") { app.chooseModsFolder() }
                    if let m = app.modsFolder { Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([m]) } }
                }
                Text("“Export to Mods Folder” (⇧⌘E) saves the .ftl straight here — normally Slipstream Mod Manager's mods folder. Paste a path (quotes, ~ and Terminal-style escapes are fine) or choose one.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Run Slipstream after exporting") {
                TextField("Slipstream command", text: $app.slipstreamCommand, prompt: Text("Paste the path to modman.command, Slipstream.app or modman.jar"))
                    .onSubmit { app.slipstreamCommand = AppModel.cleanPath(app.slipstreamCommand) }
                pathStatus(app.slipstreamURL, isFolder: false)
                Picker("After exporting to the mods folder", selection: $app.slipstreamMode) {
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
                Text("Leave empty to skip. Runs only after “Export to Mods Folder”.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .padding()
    }
}
