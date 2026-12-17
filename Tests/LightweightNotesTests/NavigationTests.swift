import XCTest
@testable import LightweightNotes

final class NavigationTests: XCTestCase {
    func testBackForwardSkipsRemovedNotesAndBranchesAtNewSelection() {
        let ids = (0..<4).map { _ in UUID() }
        var history = NoteHistory()
        for id in ids.prefix(3) {
            history.visit(id)
            history.visit(id)
            history.visit(nil)
        }
        XCTAssertEqual(history.recent, [ids[2], ids[1], ids[0]])
        let visible: Set<UUID> = [ids[0], ids[2], ids[3]]
        XCTAssertEqual(history.go(by: -1, available: visible), ids[0])
        XCTAssertNil(history.go(by: -1, available: visible))
        XCTAssertEqual(history.go(by: 1, available: visible), ids[2])
        XCTAssertEqual(history.go(by: -1, available: visible), ids[0])
        history.visit(ids[3])
        XCTAssertNil(history.go(by: 1, available: visible))
        XCTAssertEqual(history.current, ids[3])
        XCTAssertEqual(history.recent, [ids[3], ids[0], ids[2], ids[1]])
    }

    func testHistoryIsBoundedAndContainsNoDocumentBodies() {
        let ids = (0..<130).map { _ in UUID() }
        var history = NoteHistory()
        for id in ids { history.visit(id) }
        XCTAssertEqual(history.recent, Array(ids.reversed().prefix(12)))
        let available = Set(ids)
        for id in ids.suffix(100).reversed().dropFirst() {
            XCTAssertEqual(history.go(by: -1, available: available), id)
        }
        XCTAssertNil(history.go(by: -1, available: available))
    }
}
