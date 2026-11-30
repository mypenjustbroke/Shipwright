import SwiftUI
import ShipwrightCore

/// Shown for a brand-new document: start blank, from a starter layout, or from a game ship.
struct SetupView: View {
    @EnvironmentObject var app: AppModel
    @Binding var document: ShipDocument
    @State private var slot = "PLAYER_SHIP_HARD_2"
    @State private var importChoice = "PLAYER_SHIP_HARD"
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New Ship").font(.title2.bold())

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Design from scratch").font(.headline)
                    Picker("Replaces", selection: $slot) {
                        ForEach(app.slotChoices, id: \.id) { Text($0.label).tag($0.id) }
                    }
                    HStack {
                        Button("Starter Layout") { start(Ship.starter(slot: slot, catalog: app.catalog)) }
                            .buttonStyle(.borderedProminent)
                        Button("Empty Grid") { start(Ship(targetSlot: slot)) }
                    }
                    Text("The hull art is generated around your rooms — pick a style on the Hull tab.")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tweak an existing ship").font(.headline)
                    if let c = app.catalog {
                        Picker("Ship", selection: $importChoice) {
                            ForEach(c.playerShips) { Text($0.label).tag($0.blueprintName) }
                        }
                        Button("Open Game Ship") {
                            do { start(try ShipImporter.importShip(importChoice, from: c)) }
                            catch { self.error = "\(error)" }
                        }
                        Text("Keeps the ship's original art. The mod replaces that same slot unless you change it.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if app.isLoading {
                        ProgressView("Reading FTL game data…")
                    } else {
                        Text(app.loadError ?? "FTL game data not loaded.").foregroundStyle(.red).font(.caption)
                        Button("Locate FTL…") { app.chooseDat() }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func start(_ ship: Ship) {
        document.ship = ship
        document.needsSetup = false
    }
}
