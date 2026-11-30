import SwiftUI
import UniformTypeIdentifiers
import ShipwrightCore

extension UTType {
    static let shipwrightShip = UTType(exportedAs: "com.mypenjustbroke.shipwright.ship")
    static let ftlMod = UTType(exportedAs: "com.mypenjustbroke.shipwright.ftlmod")
}

/// A `.ftlship` project: the whole `Ship` as JSON (imported art is embedded).
struct ShipDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.shipwrightShip] }

    var ship: Ship
    /// True until the user picks how to start a brand-new document.
    var needsSetup: Bool

    init() {
        ship = Ship()
        needsSetup = true
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        ship = try JSONDecoder().decode(Ship.self, from: data)
        needsSetup = false
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try enc.encode(ship))
    }
}
