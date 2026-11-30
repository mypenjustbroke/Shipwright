import XCTest
@testable import ShipwrightCore

/// Shared catalog loaded from the real game install (tests skip if FTL isn't installed).
enum Fixture {
    static let catalog: GameCatalog? = {
        guard let url = GameCatalog.resolveDat(GameCatalog.defaultDatURL) else { return nil }
        return try? GameCatalog(datURL: url)
    }()

    static func requireCatalog() throws -> GameCatalog {
        guard let c = catalog else { throw XCTSkip("FTL not installed at the default Steam path") }
        return c
    }
}

final class CatalogTests: XCTestCase {
    func testLoadsPlayerShipsAndItems() throws {
        let c = try Fixture.requireCatalog()
        XCTAssertGreaterThanOrEqual(c.playerShips.count, 28)
        let kestrel = try XCTUnwrap(c.entry("PLAYER_SHIP_HARD"))
        XCTAssertEqual(kestrel.displayName, "The Kestrel")
        // a modded install (e.g. The Stiletto patched over Engi A) is fine — just needs a name
        XCTAssertFalse(c.entry("PLAYER_SHIP_CIRCLE")?.displayName.isEmpty ?? true)
        XCTAssertEqual(c.entry("PLAYER_SHIP_HARD_3")?.sourceFile, "dlcBlueprintsOverwrite.xml")
        XCTAssertEqual(c.weapon("BOMB_BREACH_1")?.title, "Breach Bomb Mark I")
        XCTAssertTrue(c.crewSpecies.contains("engi"))
        XCTAssertTrue(c.augments.contains { $0.name == "FTL_BOOSTER" })
        XCTAssertGreaterThan(c.drones.count, 5)
    }

    func testInteriorImageChoices() throws {
        let c = try Fixture.requireCatalog()
        XCTAssertTrue(c.interiorChoices(for: .pilot, w: 1, h: 2).contains("room_pilot"))
        XCTAssertTrue(c.interiorChoices(for: .pilot, w: 2, h: 1).contains("room_pilot_2"))
        XCTAssertTrue(c.interiorChoices(for: .shields, w: 2, h: 2).contains("room_shields"))
    }
}
