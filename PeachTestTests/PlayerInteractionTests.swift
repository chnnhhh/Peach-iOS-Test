import XCTest
@testable import PeachTestCore

final class PlayerInteractionTests: XCTestCase {
    func testSingleTapsHideAndRevealControlsWithAFreshDeadline() throws {
        var controls = PlayerControlsVisibility()
        func token() -> Int? {
            controls.autoHideToken(active: true, ready: true, interacting: false)
        }
        XCTAssertEqual(PlayerControlsVisibility.idleDelay, .seconds(5))
        let initial = try XCTUnwrap(token())
        controls.toggle()
        XCTAssertFalse(controls.visible)
        XCTAssertNil(token())
        controls.toggle()
        controls.autoHide(ifCurrent: initial)
        XCTAssertTrue(controls.visible)

        let afterReveal = try XCTUnwrap(token())
        controls.noteActivity()
        controls.autoHide(ifCurrent: afterReveal)
        XCTAssertTrue(controls.visible)
        controls.autoHide(ifCurrent: try XCTUnwrap(token()))
        XCTAssertFalse(controls.visible)
        XCTAssertNil(token())
    }

    func testAutoHideWaitsForAnActiveReadyIdlePage() throws {
        var controls = PlayerControlsVisibility()
        XCTAssertNil(controls.autoHideToken(active: false, ready: true, interacting: false))
        XCTAssertNil(controls.autoHideToken(active: true, ready: false, interacting: false))
        XCTAssertNil(controls.autoHideToken(active: true, ready: true, interacting: true))
        let beforeScrub = try XCTUnwrap(controls.autoHideToken(active: true, ready: true, interacting: false))
        controls.show()
        controls.autoHide(ifCurrent: beforeScrub)
        XCTAssertTrue(controls.visible)
        XCTAssertNotNil(controls.autoHideToken(active: true, ready: true, interacting: false))
    }

    func testDemuxSelectionForRemoteUHDMatroska() throws {
        func prefersAVFormat(_ name: String, _ width: Int, _ height: Int) throws -> Bool {
            let data = Data(#"{"id":1,"name":"\#(name)","width":\#(width),"height":\#(height)}"#.utf8)
            return try JSONDecoder().decode(PeachItem.self, from: data).prefersAVFormatDemux
        }
        XCTAssertTrue(try prefersAVFormat("sample.MKV", 3840, 2160))
        XCTAssertTrue(try prefersAVFormat("sample.mkv", 2160, 3840))
        XCTAssertFalse(try prefersAVFormat("sample.mp4", 3840, 2160))
        XCTAssertFalse(try prefersAVFormat("sample.mkv", 1920, 1080))
    }

    func testDirectionAndVerticalZones() {
        func pan(_ x: Double, _ dx: Double, _ dy: Double, paging: Bool = false) -> PlayerPan? {
            PlayerPan.resolve(x: x, dx: dx, dy: dy, seek: true, levels: true, dismiss: !paging, paging: paging)
        }
        XCTAssertEqual(pan(0.2, 1, 40), .brightness)
        XCTAssertEqual(pan(0.8, 1, -40), .volume)
        XCTAssertEqual(pan(0.5, 1, 40), .dismiss)
        XCTAssertNil(pan(0.5, 1, -40, paging: true))
        XCTAssertNil(pan(0.1, 20, 20))
        XCTAssertEqual(pan(0.9, -30, 5), .seek)
        XCTAssertEqual(PlayerPan.level(start: 0.5, translation: 65, height: 400), 0.25)
        XCTAssertEqual(PlayerPan.level(start: 0.9, translation: -100, height: 400), 1)
        XCTAssertEqual(PlayerPan.level(start: 0.1, translation: 100, height: 400), 0)
    }

    func testTimelineRejectsTapsVerticalAndEdgeSwipes() {
        func drag(_ dx: Double, _ dy: Double, y: Double = 22) -> TimelineDrag? {
            TimelineDrag(x: 30, y: y, dx: dx, dy: dy, width: 200, fraction: 0.5)
        }
        XCTAssertNil(drag(0, 0))
        XCTAssertNil(drag(7, 1))
        XCTAssertNil(drag(12, 32))
        XCTAssertNil(drag(12, 11))
        XCTAssertNil(drag(32, 0, y: 2))
        XCTAssertEqual(drag(-10, 2)?.fraction(at: 20, width: 200), 0.1)
    }

    func testThumbPickupHasNoJumpAndClampsAtEnds() throws {
        let drag = try XCTUnwrap(TimelineDrag(x: 112, y: 22, dx: 10, dy: 0, width: 200, fraction: 0.5))
        XCTAssertEqual(drag.fraction(at: 122, width: 200), 0.55)
        XCTAssertEqual(drag.fraction(at: -12, width: 200), 0)
        XCTAssertEqual(drag.fraction(at: 240, width: 200), 1)
    }

    func testSwipeSeekSensitivityDefaultMonotonicAndDirectional() {
        XCTAssertEqual(SwipeSeekSensitivity.multiplier(for: 50), 1.0, accuracy: 0.0001)
        XCTAssertLessThan(SwipeSeekSensitivity.multiplier(for: 1), SwipeSeekSensitivity.multiplier(for: 49))
        XCTAssertLessThan(SwipeSeekSensitivity.multiplier(for: 49), SwipeSeekSensitivity.multiplier(for: 50))
        XCTAssertLessThan(SwipeSeekSensitivity.multiplier(for: 50), SwipeSeekSensitivity.multiplier(for: 51))
        XCTAssertLessThan(SwipeSeekSensitivity.multiplier(for: 51), SwipeSeekSensitivity.multiplier(for: 100))
        XCTAssertEqual(SwipeSeekSensitivity.clamped(0), 1)
        XCTAssertEqual(SwipeSeekSensitivity.clamped(150), 100)

        // Default 50 matches the exact legacy base scale
        let defaultForward = SwipeSeekSensitivity.targetTime(
            origin: 100, dx: 200, width: 400, duration: 2000, baseScale: 0.05,
            forwardCoefficient: 50, backwardCoefficient: 50
        )
        XCTAssertEqual(defaultForward, 150, accuracy: 0.0001)

        // Separate forward vs backward coefficients apply by drag sign
        let fasterForward = SwipeSeekSensitivity.targetTime(
            origin: 100, dx: 200, width: 400, duration: 2000, baseScale: 0.05,
            forwardCoefficient: 80, backwardCoefficient: 20
        )
        let slowerBackward = SwipeSeekSensitivity.targetTime(
            origin: 100, dx: -200, width: 400, duration: 2000, baseScale: 0.05,
            forwardCoefficient: 80, backwardCoefficient: 20
        )
        XCTAssertGreaterThan(fasterForward - 100, 50)
        XCTAssertLessThan(100 - slowerBackward, 50)
    }
}
