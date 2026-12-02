import XCTest
@testable import ShipwrightCore

final class MedicalTests: XCTestCase {
    private func shipWithEmptyRoom() -> (Ship, UUID) {
        var s = sampleShip()
        let r = Room(x: 0, y: 2, w: 2, h: 2)
        s.rooms.append(r)
        return (s, r.id)
    }

    func testStartWithCloneBayKeepsMedbayAlternativeInSameRoom() {
        var (s, room) = shipWithEmptyRoom()
        s.setMedical(.clonebay, inRoom: room, catalog: nil)
        let clone = s.systems.first { $0.kind == .clonebay }, med = s.systems.first { $0.kind == .medbay }
        XCTAssertEqual(clone?.start, true); XCTAssertEqual(clone?.roomID, room); XCTAssertNil(clone?.interiorImage)
        XCTAssertEqual(med?.start, false); XCTAssertEqual(med?.roomID, room)
        XCTAssertFalse(Validator.check(s, catalog: nil).contains { $0.message.contains("Clone Bay") && $0.severity == .error })
    }

    func testSwitchingBackToMedbay() {
        var (s, room) = shipWithEmptyRoom()
        s.setMedical(.clonebay, inRoom: room, catalog: nil)
        s.setMedical(.medbay, inRoom: room, catalog: nil)
        XCTAssertEqual(s.systems.first { $0.kind == .medbay }?.start, true)
        XCTAssertEqual(s.systems.first { $0.kind == .clonebay }?.start, false)
        XCTAssertEqual(s.systems.filter { [.medbay, .clonebay].contains($0.kind) }.count, 2)
    }

    func testMovingTheMedicalPairToAnotherRoom() {
        var (s, room) = shipWithEmptyRoom()
        s.setMedical(.medbay, inRoom: room, catalog: nil)
        let room2 = Room(x: 2, y: 2, w: 2, h: 2); s.rooms.append(room2)
        s.setMedical(.clonebay, inRoom: room2.id, catalog: nil)
        XCTAssertTrue(s.systems.filter { [.medbay, .clonebay].contains($0.kind) }.allSatisfy { $0.roomID == room2.id })
    }

    func testNoAlternative() {
        var (s, room) = shipWithEmptyRoom()
        s.setMedical(.clonebay, inRoom: room, catalog: nil, keepAlternative: false)
        XCTAssertNil(s.systems.first { $0.kind == .medbay })
        // export still reserves the Medbay alternative in the Clone Bay's room, like stock ships
        let placed = BuyableSystems.plan(s, catalog: nil).placed
        XCTAssertEqual(placed.first { $0.kind == .medbay }?.roomID, room)
        XCTAssertEqual(placed.filter { $0.kind == .medbay }.count, 1)
    }

    func testExportWritesStockStylePair() {
        var (s, room) = shipWithEmptyRoom()
        s.setMedical(.clonebay, inRoom: room, catalog: nil)
        let xml = ModExporter.blueprintAppend(s, assetName: "sw_test")
        XCTAssertTrue(xml.contains("<clonebay power=\"1\""), xml)
        XCTAssertTrue(xml.range(of: #"<clonebay [^>]*start="true""#, options: .regularExpression) != nil)
        XCTAssertTrue(xml.range(of: #"<medbay [^>]*start="false""#, options: .regularExpression) != nil)
    }
}
