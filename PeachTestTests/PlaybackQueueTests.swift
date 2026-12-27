import Foundation
import XCTest
@testable import PeachTestCore

final class PlaybackQueueTests: XCTestCase {
    private func item(_ id: Int, _ fields: String = "") throws -> PeachItem {
        try JSONDecoder().decode(PeachItem.self, from: Data("{\"id\":\(id),\"duration\":100\(fields)}".utf8))
    }

    func testPreservesSourceOrderAndStartDetailWhileSkippingUnavailableRows() throws {
        let source = try [item(6), item(2, #","medium":"image""#), item(6), item(8),
                          item(7, #","location":"online""#), item(4, #","cost":"metered""#), item(1)]
        let queue = PlaybackQueue(start: try item(8, #","name":"detail.mp4""#), source: source)
        XCTAssertEqual(queue.items.map(\.id), [6, 8, 1])
        XCTAssertEqual(queue.items[1].name, "detail.mp4")
        XCTAssertNil(queue.continuation)
    }

    func testUnrelatedListIsNeverUsedForStandalonePlayback() throws {
        let queue = PlaybackQueue(start: try item(42), source: try [item(1)], continuation: LibraryFilter())
        XCTAssertEqual(queue.items.map(\.id), [42])
        XCTAssertNil(queue.continuation)
    }

    func testPaginationKeepsFilterAndCountsAllRows() throws {
        let filter = LibraryFilter(query: "video", performer: "A", tag: "B", state: .later, seed: 7)
        var queue = PlaybackQueue(start: try item(1), source: try [item(1), item(2)], continuation: filter)
        queue.append(try PeachPage(total: 6, items: [item(2), item(3, #","medium":"image""#)], hasMore: nil), limit: 2)
        XCTAssertEqual(queue.offset, 4)
        XCTAssertEqual(queue.continuation, filter)
        queue.append(try PeachPage(total: 6, items: [item(4), item(4)], hasMore: nil), limit: 2)
        XCTAssertEqual(queue.items.map(\.id), [1, 2, 4])
        XCTAssertNil(queue.continuation)
    }

    func testEmptyPageEndsPaginationEvenWithStaleTotal() throws {
        var queue = PlaybackQueue(start: try item(1), source: try [item(1)], continuation: LibraryFilter())
        queue.append(PeachPage(total: 100, items: [], hasMore: true), limit: 60)
        XCTAssertNil(queue.continuation)
    }

    func testPlaybackSpecsUseActualMetadata() throws {
        XCTAssertEqual(try item(1, #","name":"video.mkv","width":3840,"height":2160"#).playbackSpecs, "4K · MKV")
        XCTAssertEqual(try item(2, #","name":"video.Mp4","width":1080,"height":1920"#).playbackSpecs, "1080p · MP4")
        XCTAssertEqual(try item(3).playbackSpecs, "")
    }

    func testReadRateUsesElapsedTimeAndSmoothsBursts() {
        var rate = PlaybackReadRate()
        rate.record(bytes: 100, at: 1)
        XCTAssertNil(rate.bytesPerSecond)
        rate.record(bytes: 3_000_100, at: 2.5)
        XCTAssertEqual(rate.text, "2.00 MB/s")
        rate.record(bytes: 3_000_100, at: 4)
        XCTAssertEqual(rate.text, "1.00 MB/s")
        rate.record(bytes: 3_000_100, at: 5)
        XCTAssertEqual(rate.text, "0 KB/s")
        rate.record(bytes: 4_250_100, at: 6)
        XCTAssertEqual(rate.text, "357 KB/s")
    }

    func testReadRateRejectsResetsMissingMeasurementsAndLongGaps() {
        var rate = PlaybackReadRate()
        rate.record(bytes: 300, at: 1)
        rate.record(bytes: 100, at: 2)
        XCTAssertNil(rate.bytesPerSecond)
        rate.record(bytes: 625_100, at: 3)
        XCTAssertEqual(rate.text, "625 KB/s")
        rate.record(bytes: 800_100, at: 20)
        XCTAssertNil(rate.bytesPerSecond)
        rate.record(bytes: nil, at: 21)
        rate.record(bytes: 900_100, at: 22)
        XCTAssertNil(rate.bytesPerSecond)
    }
}
