import SwiftUI
import AppKit
import ShipwrightCore

/// Shown for a brand-new document: start blank, from a starter layout, or from a game ship.
struct SetupView: View {
    @EnvironmentObject var app: AppModel
    @Binding var document: ShipDocument
    var cancel: () -> Void = {}
    @State private var slot = "PLAYER_SHIP_HARD_2"
    @State private var importChoice = "PLAYER_SHIP_HARD"
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("New Ship").font(.title2.bold())
                Spacer()
                Button { NSDocumentController.shared.openDocument(nil) } label: {
                    Label("Open…", systemImage: "folder")
                }
                .keyboardShortcut("o")
                .help("Open a saved .ftlship (or an exported .ftl mod)")
            }

            if !recents.isEmpty {
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Open a recent ship").font(.headline)
                        ForEach(recents, id: \.self) { url in
                            Button { open(url) } label: {
                                HStack {
                                    Image(systemName: "doc").foregroundStyle(.secondary)
                                    Text(url.deletingPathExtension().lastPathComponent)
                                    Spacer()
                                    Text(url.deletingLastPathComponent().lastPathComponent)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
            }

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
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .help("Close this window without making a ship")
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private var recents: [URL] {
        NSDocumentController.shared.recentDocumentURLs
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .prefix(5).map { $0 }
    }

    private func open(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, err in
            if let err { self.error = err.localizedDescription }
        }
    }

    private func start(_ ship: Ship) {
        document.ship = ship
        document.needsSetup = false
    }
}
