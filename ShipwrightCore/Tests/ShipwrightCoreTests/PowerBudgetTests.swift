import XCTest
@testable import ShipwrightCore

final class PowerBudgetTests: XCTestCase {
    func testSubsystemsDontDrawReactorPower() {
        var s = sampleShip()                 // engines, oxygen, shields, weapons, pilot — all level 2
        s.maxPower = 5
        let b = PowerBudget(s)
        XCTAssertEqual(b.consumers.map(\.kind), [.shields, .engines, .oxygen, .weapons])   // HUD order
        XCTAssertEqual(b.subsystems.map(\.kind), [.pilot])
        XCTAssertEqual(b.demand, 8)
        XCTAssertEqual(b.spare, -3)
    }

    func testBuyableSystemsAreIgnored() {
        var s = sampleShip()
        s.systems[0].start = false           // engines become buyable
        XCTAssertFalse(PowerBudget(s).consumers.contains { $0.kind == .engines })
    }

    func testSetLevelClampsAndFitReactor() {
        var s = sampleShip()
        let shields = s.systems.first { $0.kind == .shields }!.id
        s.setStartingLevel(12, of: shields)
        XCTAssertEqual(s.systems.first { $0.id == shields }?.power, 8)
        s.setStartingLevel(0, of: shields)
        XCTAssertEqual(s.systems.first { $0.id == shields }?.power, 1)
        s.fitReactorToSystems()
        XCTAssertEqual(s.maxPower, PowerBudget(s).demand)
        XCTAssertEqual(PowerBudget(s).spare, 0)
    }

    func testExportWritesReactorAndLevels() throws {
        var s = sampleShip()
        s.maxPower = 13
        s.setStartingLevel(5, of: s.systems.first { $0.kind == .shields }!.id)
        let xml = ModExporter.blueprintAppend(s, assetName: "sw_test")
        XCTAssertTrue(xml.contains("<maxPower amount=\"13\"/>"))
        XCTAssertTrue(xml.contains("<shields power=\"5\""))
    }
}
