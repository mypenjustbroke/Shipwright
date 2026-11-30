import SwiftUI
import ShipwrightCore

struct SettingsView: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        Form {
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
            Section("Slipstream Mod Manager") {
                LabeledContent("mods folder") {
                    Text(app.modsFolderPath.isEmpty ? "Not set" : app.modsFolderPath)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                }
                Button("Choose Mods Folder…") { app.chooseModsFolder() }
                Text("“Export to Mods Folder” (⇧⌘E) writes the .ftl straight into this folder. Then tick it in Slipstream and press Patch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .padding()
    }
}
