import XCTest
@testable import PeachTestCore

final class NavigationRailLayoutTests: XCTestCase {
    func testClosedUsesStatusStripAndOpenKeepsRail() throws {
        XCTAssertEqual(NavigationRailLayout.itemCount, 4)
        XCTAssertEqual(NavigationRailLayout.height, 238)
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
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 879, density: .big), 2)
        XCTAssertEqual(CatalogGridLayout.columnCount(width: 951, density: .big), 2)
    }

    func testRightBackButtonLayoutFollowsDuoStatusOcclusionAndWidePosture() throws {
        // Folded Duo outer screen (full window 466x678, trailing 81) with top-right status/Wi-Fi occlusion
        let folded = try XCTUnwrap(RightBackButtonLayout(
            windowSize: CGSize(width: 466, height: 678),
            trailing: 81,
            topSafeArea: 0,
            regular: false,
            obstructions: [DuoOcclusionRegion(
                frame: CGRect(x: 396, y: 12, width: 46, height: 144),
                paddedFrame: CGRect(x: 390, y: 0, width: 76, height: 170)
            )]
        ))
        XCTAssertEqual(folded.centerX, 419)
        XCTAssertEqual(folded.centerY, 170 + RightBackButtonLayout.occlusionGap + RightBackButtonLayout.diameter / 2)

        // Unfolded Duo inner screen (full window 951x669) with bezel-flush occlusion (867..951)
        let unfoldedWithOcclusion = try XCTUnwrap(RightBackButtonLayout(
            windowSize: CGSize(width: 951, height: 669),
            trailing: 0,
            topSafeArea: 0,
            regular: true,
            obstructions: [DuoOcclusionRegion(
                frame: CGRect(x: 867, y: 0, width: 84, height: 124),
                paddedFrame: CGRect(x: 867, y: 0, width: 84, height: 124)
            )]
        ))
        XCTAssertEqual(unfoldedWithOcclusion.centerX, 903)
        XCTAssertEqual(unfoldedWithOcclusion.centerY, 124 + RightBackButtonLayout.occlusionGap + RightBackButtonLayout.diameter / 2)

        // Unfolded Duo / wide screen with status bar hidden (no occlusion)
        let unfoldedNoOcclusion = try XCTUnwrap(RightBackButtonLayout(
            windowSize: CGSize(width: 951, height: 669),
            trailing: 0,
            topSafeArea: 0,
            regular: true,
            obstructions: []
        ))
        XCTAssertEqual(unfoldedNoOcclusion.centerX, 903)
        XCTAssertEqual(unfoldedNoOcclusion.centerY, 14 + 12 + RightBackButtonLayout.diameter / 2)

        // Standard narrow iPhone keeps default nav back unless alwaysUseRight is set
        XCTAssertNil(RightBackButtonLayout(
            windowSize: CGSize(width: 390, height: 844),
            trailing: 0,
            topSafeArea: 59,
            regular: false,
            obstructions: []
        ))
        let forced = try XCTUnwrap(RightBackButtonLayout(
            windowSize: CGSize(width: 390, height: 844),
            trailing: 0,
            topSafeArea: 59,
            regular: false,
            obstructions: [],
            alwaysUseRight: true
        ))
        XCTAssertEqual(forced.centerX, 342)
        XCTAssertEqual(forced.centerY, 59 + 12 + RightBackButtonLayout.diameter / 2)
    }
}
