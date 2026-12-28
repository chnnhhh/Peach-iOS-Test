import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import PeachTestCore

private final class ShortcutFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        do {
            let url = try XCTUnwrap(request.url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let args = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
            let payload: [String: Any]
            switch (url.path, request.httpMethod) {
            case ("/api/library-shortcuts", "GET"):
                payload = ["filters": [
                    ["id": "server+1", "name": "常用", "href": "/watch-later?loc=local%2C115&q=A+B%2BC&sort=name&dir=asc&folder=opaque&folder_recursive=0&thumb=1"],
                    ["id": "server+1", "name": "重复", "href": "/"],
                    ["id": "web", "name": "其他", "href": "/?future_filter=1"],
                    ["id": "old", "name": "排序", "href": "/flagged?sort=plays&dir=desc&loc="]
                ]]
            case ("/api/library-shortcuts", "POST"):
                XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
                let object: Any
                if let stream = request.httpBodyStream {
                    stream.open()
                    defer { stream.close() }
                    object = try JSONSerialization.jsonObject(with: stream)
                } else {
                    object = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody))
                }
                let body = try XCTUnwrap(object as? [String: String])
                if body["action"] == "delete_filter" {
                    XCTAssertEqual(body["id"], "saved")
                    payload = ["ok": true, "filters": []]
                } else {
                    XCTAssertEqual(body["action"], "save_filter")
                    XCTAssertEqual(body["name"], "新筛选")
                    let href = try XCTUnwrap(body["href"])
                    XCTAssertTrue(href.hasPrefix("/unseen?"))
                    XCTAssertTrue(href.contains("q=A%2BB%20%26%20C"))
                    XCTAssertTrue(href.contains("thumb=0"))
                    XCTAssertTrue(href.contains("loc="))
                    XCTAssertFalse(href.contains("offset="))
                    XCTAssertFalse(href.contains("seed="))
                    payload = ["ok": true, "filters": [["id": "saved", "name": "新筛选", "href": href]]]
                }
            case ("/api/library-shortcuts/queue", "GET"):
                XCTAssertEqual(args, ["id": "server+1"])
                payload = ["items": [["id": 5, "duration": 20]], "has_more": true]
            case ("/api/items", "GET"):
                if args["state"] == "flagged" {
                    XCTAssertEqual(args["sort"], "plays")
                    payload = ["items": [["id": 2, "duration": 20]], "total": 1]
                } else {
                    XCTAssertEqual(args["library"], "A+B")
                    XCTAssertEqual(args["performer"], "A")
                    XCTAssertEqual(args["state"], "liked")
                    XCTAssertNotNil(args["column_filters"])
                    switch args["offset"] {
                    case "0":
                        payload = ["items": [["id": 10, "duration": 30, "location": "online"]], "total": 5]
                    case "1":
                        payload = ["items": [["id": 11, "duration": 20]], "has_more": true]
                    default:
                        XCTFail("Unexpected page"); payload = [:]
                    }
                }
            default:
                XCTFail("Unexpected request"); payload = [:]
            }
            let data = try JSONSerialization.data(withJSONObject: payload)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

@MainActor
final class SavedLibraryFiltersTests: XCTestCase {
    private func api(_ host: String = "filters.invalid") -> PeachAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ShortcutFixture.self]
        return PeachAPI(baseURL: URL(string: "https://" + host)!, session: URLSession(configuration: config))
    }

    func testOfficialRoundTripIncludingFormEscapingAndStatePath() async throws {
        let client = api()
        var filter = LibraryFilter(query: "A+B & C", studio: "厂牌", state: .fresh)
        filter.advanced.tags = ["Nature", "雨"]
        filter.advanced.matchAny = true
        filter.advanced[.duration] = CatalogBounds(minimum: "1.5", maximum: "60")
        filter.advanced.regions = ["jp"]
        filter.advanced.years = ["none", "2025"]
        XCTAssertTrue(client.canSyncFilter(filter))
        let entry = try await client.saveFilter(filter, name: " 新筛选 ")
        XCTAssertFalse(entry.isLocal)
        XCTAssertEqual(entry.filter, filter)
        try await client.deleteFilter(entry)
    }

    func testWebConditionsAndCappedPlaybackQueue() async throws {
        let client = api()
        let rows = try await client.serverFilters()
        XCTAssertEqual(rows.map(\.name), ["常用", "其他", "排序"])
        let entry = try XCTUnwrap(rows.first)
        var filter = try XCTUnwrap(entry.filter)
        XCTAssertEqual(filter.state, .later)
        XCTAssertEqual(filter.sort, .name)
        XCTAssertTrue(filter.ascending)
        XCTAssertFalse(filter.javOnly)
        XCTAssertEqual(filter.query, "A B+C")
        let query = try client.itemQuery(filter, offset: 0, limit: 60)
        let args = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(args["loc"], "local,115")
        XCTAssertEqual(args["folder"], "opaque")
        XCTAssertEqual(args["folder_recursive"], "0")
        XCTAssertEqual(args["thumb"], "1")
        XCTAssertTrue(client.canSyncFilter(filter))
        filter.advanced.clearWebScope()
        XCTAssertNil(filter.advanced.webScopeLabel)
        XCTAssertNil(rows[1].filter)
        XCTAssertFalse(rows[1].isSupported(on: PeachVersion("0.62.0")))
        let queue = try await client.filterQueue(entry, version: PeachVersion("0.63.0"))
        XCTAssertEqual(queue.items.map(\.id), [5])
        XCTAssertTrue(queue.truncated)
        XCTAssertNil(queue.continuation)
        let legacy = try await client.filterQueue(rows[2], version: PeachVersion("0.52.0"))
        XCTAssertEqual(legacy.items.map(\.id), [2])
        XCTAssertFalse(legacy.truncated)
    }

    func testDeviceScopeAndPaginationPastOnlinePage() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = api()
        let other = api("other.invalid")
        var filter = LibraryFilter(libraryID: "A+B", performer: "A", javOnly: false, state: .liked, sort: .size)
        filter.advanced.excludedTags = ["One"]
        filter.advanced.ratings = ["5"]
        filter.advanced.resolutions = ["3840x2160"]
        filter.advanced[.size] = CatalogBounds(minimum: "1,5")
        XCTAssertFalse(client.canSyncFilter(filter))
        let row = try await client.saveFilter(filter, name: "本地", defaults: defaults)
        XCTAssertTrue(row.isLocal)
        XCTAssertFalse(row.isSupported(on: PeachVersion("0.64.0")))
        let saved = try XCTUnwrap(api().localFilters(defaults: defaults).first)
        XCTAssertEqual(saved.id, row.id)
        XCTAssertEqual(saved.filter, filter)
        XCTAssertTrue(try other.localFilters(defaults: defaults).isEmpty)
        do {
            try await other.deleteFilter(row, defaults: defaults)
            XCTFail("Must reject a different server")
        } catch is PeachAPIError {}
        let result = try await client.filterQueue(saved, version: PeachVersion("0.65.0"))
        XCTAssertEqual(result.continuation, filter)
        let start = try XCTUnwrap(result.items.first(where: \.canPreviewVideo))
        let queue = PlaybackQueue(start: start, source: result.items, continuation: result.continuation)
        XCTAssertEqual(queue.items.map(\.id), [11])
        XCTAssertEqual(queue.offset, 2)
        try await client.deleteFilter(saved, defaults: defaults)
        XCTAssertTrue(try client.localFilters(defaults: defaults).isEmpty)
    }

    func testSyncLimitsAndUnsupportedPredicates() async throws {
        let client = api()
        XCTAssertFalse(client.canSyncFilter(LibraryFilter(libraryID: "A")))
        XCTAssertFalse(client.canSyncFilter(LibraryFilter(performer: "A")))
        XCTAssertFalse(client.canSyncFilter(LibraryFilter(query: String(repeating: "剧", count: 500))))
        var f = LibraryFilter()
        f.advanced[.plays] = CatalogBounds(maximum: "3")
        XCTAssertFalse(client.canSyncFilter(f))
        f.advanced[.plays] = CatalogBounds(minimum: "2", maximum: "1")
        do {
            try await client.saveFilter(f, name: "无效")
            XCTFail("Invalid bounds must not be saved locally")
        } catch is PeachAPIError {}
        for name in ["  ", String(repeating: "x", count: 81)] {
            do {
                try await client.saveFilter(LibraryFilter(), name: name)
                XCTFail("Invalid name must be rejected before sending")
            } catch is PeachAPIError {}
        }
    }
}
