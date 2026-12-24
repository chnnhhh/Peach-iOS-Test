import XCTest
@testable import PeachTestCore

final class NavigationRailLayoutTests: XCTestCase {
    func testClosedUsesStatusStripAndOpenKeepsRail() throws {
        let outer = try XCTUnwrap(NavigationRailLayout(
            size: CGSize(width: 385, height: 678), trailing: 81, regular: false,
            obstructions: [CGRect(x: 390, y: 0, width: 64, height: 170)]))
        XCTAssertEqual(outer.width, 81)
        XCTAssertEqual(outer.centerY, 339)
        let inner = try XCTUnwrap(NavigationRailLayout(
            size: CGSize(width: 951, height: 669), trailing: 0, regular: true, obstructions: []))
        XCTAssertEqual(inner.centerY, 334.5)
    }

    func testAvoidsOccupiedPartsOfRightEdge() throws {
        let rail = try XCTUnwrap(NavigationRailLayout(
            size: CGSize(width: 385, height: 500), trailing: 81, regular: false,
            obstructions: [CGRect(x: 0, y: 0, width: 60, height: 500),
                           CGRect(x: 399, y: 0, width: 60, height: 215)]))
        XCTAssertGreaterThanOrEqual(rail.centerY - NavigationRailLayout.height / 2, 215)
        XCTAssertLessThanOrEqual(rail.centerY + NavigationRailLayout.height / 2, 500)
    }

    func testFallbackWhenNarrowOrObstructed() {
        XCTAssertNil(NavigationRailLayout(size: CGSize(width: 390, height: 844),
                                          trailing: 0, regular: false, obstructions: []))
        XCTAssertNil(NavigationRailLayout(size: CGSize(width: 385, height: 330),
                                          trailing: 81, regular: false,
                                          obstructions: [CGRect(x: 390, y: 0, width: 64, height: 170)]))
    }

    func testCatalogGridColumnCountAcrossFoldedAndUnfoldedPostures() {
        // Folded Duo / standard iPhone (~385-390pt)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 385, density: .dense), 2)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 385, density: .big), 1)

        // Intermediate / Split View (~600pt)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 600, density: .dense), 3)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 600, density: .big), 2)

        // Unfolded Duo inner display (~879pt with side rail, ~951pt full width)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 879, density: .dense), 4)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 951, density: .dense), 4)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 879, density: .big), 3)
    }
}
