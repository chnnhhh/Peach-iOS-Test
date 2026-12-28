import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import PeachTestCore

private final class HighlightFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let args = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let params = Dictionary(uniqueKeysWithValues: args.map { ($0.name, $0.value ?? "") })
        var status = 200
        let payload: String
        switch url.path {
        case "/api/player/recent":
            XCTAssertEqual(url.host, "fallback.invalid")
            status = 503
            payload = "{}"
        case "/api/items":
            XCTAssertEqual(params["offset"], "0")
            XCTAssertEqual(params["count"], "0")
            XCTAssertEqual(params["dir"], "desc")
            if params["sort"] == "new" {
                XCTAssertEqual(params["library"], "A+B")
                XCTAssertEqual(params["jav"], "1")
                XCTAssertNil(params["state"])
                XCTAssertNil(params["tag"])
                XCTAssertEqual(params["limit"], "12")
            } else {
                XCTAssertEqual(params["sort"], "played")
                XCTAssertEqual(params["state"], "played")
                XCTAssertNil(params["jav"])
                XCTAssertNil(params["library"])
                XCTAssertEqual(params["limit"], "16")
            }
            payload = """
                {"items":[
                    {"id":2,"duration":600,"leave_ratio":0.4},
                    {"id":3,"duration":360,"leave_ratio":0.5},
                    {"id":4,"duration":360,"leave_ratio":0.99},
                    {"id":5,"duration":240,"leave_ratio":0.2,"location":"online"},
                    {"id":6,"duration":90,"leave_ratio":0.5}
                ],"has_more":true}
                """
        default:
            XCTFail("Unexpected request \(url.path)")
            payload = "{}"
        }
        let http = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class LibraryHighlightsTests: XCTestCase {
    private func api(_ host: String) -> PeachAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HighlightFixture.self]
        return PeachAPI(baseURL: URL(string: "https://" + host)!, session: URLSession(configuration: config))
    }

    func testOlderServerAndFailedHistoryBothUseGlobalPlayedRows() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = PlayerMemory(defaults: defaults)
        for host in ["legacy.invalid", "fallback.invalid"] {
            let client = api(host)
            memory.record(74.125, for: 2, on: client.baseURL)
            memory.record(0, for: 3, on: client.baseURL)
            let rows = try await client.unfinishedItems(useHistory: host == "fallback.invalid", memory: memory)
            XCTAssertEqual(rows.map(\.id), [2, 6])
            XCTAssertEqual(rows.map(\.seconds), [74.125, 45])
        }
    }

    func testArrivalsKeepScopeAndHideWhileFiltering() async throws {
        var current = LibraryFilter(libraryID: "A+B", sort: .size, ascending: true)
        XCTAssertTrue(current.showsHighlights)
        current.advanced.tags = ["nature"]
        XCTAssertFalse(current.showsHighlights)
        let page = try await api("feed.invalid").firstItems(current.arrivalsFilter, limit: 12)
        XCTAssertTrue(page.hasMore == true)
        current.tag = nil
        current.javOnly = false
        XCTAssertTrue(current.showsHighlights)
        XCTAssertFalse(current.arrivalsFilter.javOnly)
        current.query = "sun"
        XCTAssertFalse(current.showsHighlights)
    }

    func testMixStartsWithChosenWorkAndHasOnlyItsOwnReasons() throws {
        let items = try JSONDecoder().decode([PeachItem].self, from: Data("""
            [{"id":1,"duration":90,"feedback":"dislike","liked":true},{"id":2,"duration":30},
             {"id":3,"duration":60,"liked":true},{"id":4,"duration":0}]
            """.utf8))
        let start = try XCTUnwrap(HomeMix.seed(in: items))
        XCTAssertEqual(start.id, 3)
        XCTAssertEqual(HomeMix.candidates(in: items).map(\.id), [3, 2])
        XCTAssertNil(HomeMix.seed(in: [items[0], items[3]]))
        let entries = [
            PeachMixEntry(item: items[1], reason: "同系列"), PeachMixEntry(item: items[1], reason: "重复"),
            PeachMixEntry(item: start), PeachMixEntry(item: items[3])
        ]
        let queue = PlaybackQueue.mix(start: start, entries: entries)
        XCTAssertTrue(queue.isMix)
        XCTAssertEqual(queue.items.map(\.id), [3, 2])
        XCTAssertEqual(queue.mixReasons, [2: "同系列"])
        XCTAssertNil(queue.continuation)
        XCTAssertFalse(PlaybackQueue(start: start, source: items).isMix)
    }
}
