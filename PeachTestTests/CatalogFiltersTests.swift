import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import PeachTestCore

private final class CatalogFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let json: String
        switch url.path {
        case "/api/client-updates":
            json = url.host == "legacy.invalid" ? #"{"release":{"version":"1.0.0"}}"#
                : #"{"runtime":{"version":"0.65.0"},"release":{"version":"0.71.0"},"userscript":{"version":"2.1.0"}}"#
        case "/api/configuration":
            json = #"{"facts":[{"term":"版本","value":"0.52.0"}]}"#
        case "/api/facets":
            let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let args = Dictionary(uniqueKeysWithValues: params.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(args["column"], "resolution")
            XCTAssertEqual(args["library"], "A+B")
            XCTAssertEqual(args["column_q"], "2160")
            XCTAssertEqual(args["column_offset"], "100")
            XCTAssertEqual(args["jav"], "0")
            XCTAssertNil(args["state"])
            json = #"{"items":[{"k":"3840x2160","n":3}],"has_more":false}"#
        case "/api/preference", "/api/feedback", "/api/play", "/api/watch-later":
            json = #"{"ok":true,"watch_later":true}"#
        default: XCTFail("Unexpected endpoint: " + url.path); json = "{}"
        }
        let response = HTTPURLResponse(url: url, statusCode: url.host == "failure.invalid" ? 409 : 200,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class CatalogFiltersTests: XCTestCase {
    private func api(_ host: String = "fixture.invalid") -> PeachAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CatalogFixture.self]
        return PeachAPI(baseURL: URL(string: "https://" + host)!, session: URLSession(configuration: config))
    }

    private func query(_ filter: LibraryFilter, offset: Int = 0) throws -> [String: String] {
        let client = api()
        let items = try client.itemQuery(filter, offset: offset, limit: 60)
        let url = client.url(path: "/api/items", query: items)
        let parsed = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        return Dictionary(uniqueKeysWithValues: parsed.map { ($0.name, $0.value ?? "") })
    }

    func testRunningVersionWinsOverReleaseAndFallsBackToConfig() async throws {
        let current = await api().serverVersion()
        XCTAssertEqual(current?.text, "0.65.0")
        let old = await api("legacy.invalid").serverVersion()
        XCTAssertEqual(old?.text, "0.52.0")
        XCTAssertNil(PeachVersion("unknown"))
        XCTAssertFalse(CatalogState.available(on: nil).contains(.liked))
        XCTAssertFalse(CatalogState.available(on: old).contains(.dislike))
        XCTAssertEqual(PeachVersion("v0.59.0")?.supportsColumns, true)
        XCTAssertEqual(PeachVersion("0.59.1")?.supportsRanges, false)
        XCTAssertEqual(PeachVersion("0.60.0")?.supportsRanges, true)
        XCTAssertEqual(PeachVersion("0.64.0")?.supportsPersonalLists, false)
        XCTAssertEqual(CatalogState.available(on: current), CatalogState.allCases)
        XCTAssertEqual(PeachVersion("0.100.0")?.supportsPersonalLists, true)
    }

    func testSeparateListsAndManualVsPlayed() throws {
        for (state, key) in [(CatalogState.liked, "liked"), (.dislike, "dislike"), (.played, "played"), (.seen, "seen")] {
            let filter = LibraryFilter(javOnly: false, state: state)
            let params = try query(filter)
            XCTAssertEqual(params["state"], key)
            XCTAssertNil(params["jav"])
            XCTAssertNil(params["library"])
            XCTAssertTrue(filter.hasActiveFilter)
        }
    }

    func testCompoundQueryAndQueuePagination() throws {
        var f = LibraryFilter(libraryID: "A+B", query: " abc ", performer: "A & B", studio: "Studio", state: .liked, seed: 17)
        f.advanced.tags = ["Tag+1", "Tag2"]
        f.advanced.excludedTags = ["C&D"]
        f.advanced.regions = ["cn", "jp"]
        f.advanced.years = ["2025", "none"]
        f.advanced.orientation = "landscape"
        f.advanced.thumbnailsOnly = true
        f.advanced.ratings = ["5", "4"]
        f.advanced.resolutions = ["3840x2160"]
        f.advanced[.duration] = CatalogBounds(minimum: "1.5", maximum: "120")
        f.advanced[.size] = CatalogBounds(minimum: "0,5")
        f.advanced[.plays] = CatalogBounds(maximum: "0")
        f.advanced[.climax] = CatalogBounds(minimum: "2")
        XCTAssertNil(try query(f)["tag_match"])
        f.advanced.matchAny = true
        let params = try query(f)
        XCTAssertEqual(params["tag_match"], "any")
        XCTAssertEqual(params["tag"], "Tag+1,Tag2")
        XCTAssertEqual(params["year"], "2025,none")
        XCTAssertEqual(params["region"], "cn,jp")
        XCTAssertEqual(params["orient"], "landscape")
        XCTAssertEqual(params["thumb"], "1")
        XCTAssertEqual(params["dur_min"].flatMap(Double.init), 90)
        XCTAssertEqual(params["dur_max"].flatMap(Double.init), 7200)
        XCTAssertEqual(params["q"], "abc")
        XCTAssertEqual(params["performer"], "A & B")
        XCTAssertEqual(params["jav"], "1")
        XCTAssertEqual(params["state"], "liked")
        let data = Data(try XCTUnwrap(params["column_filters"]).utf8)
        let columns = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let expected: NSDictionary = [
            "tags": ["exclude": ["C&D"]], "rating": ["4", "5"], "resolution": ["3840x2160"],
            "size": ["range": ["min": 536870912]], "plays": ["range": ["max": 0]], "o": ["range": ["min": 2]]
        ]
        XCTAssertEqual(columns, expected)
        let row = try JSONDecoder().decode(PeachItem.self, from: Data(#"{"id":1,"duration":20}"#.utf8))
        let queue = PlaybackQueue(start: row, source: [row], continuation: f)
        var next = try query(XCTUnwrap(queue.continuation), offset: 60)
        XCTAssertEqual(next.updateValue("0", forKey: "offset"), "60")
        XCTAssertEqual(next.updateValue("1", forKey: "count"), "0")
        XCTAssertEqual(next, params)
    }

    func testValidationAndClearingPreserveDefaultQuery() throws {
        var f = LibraryFilter(tag: "single")
        XCTAssertEqual(try query(f)["tag"], "single")
        f.tag = nil
        for bad in ["-1", "1.2", "abc", "1000000000000000000000"] {
            f.advanced[.plays] = CatalogBounds(minimum: bad)
            XCTAssertNotNil(f.advanced.validationError)
            XCTAssertThrowsError(try query(f))
        }
        f.advanced[.plays] = CatalogBounds(minimum: "3", maximum: "2")
        XCTAssertThrowsError(try query(f))
        f.advanced[.plays] = CatalogBounds()
        XCTAssertFalse(f.hasActiveFilter)
        XCTAssertNil(try query(f)["tag"])
        XCTAssertNil(try query(f)["column_filters"])
    }

    func testFacetsUseRawKeysNotTranslatedNames() async throws {
        let result = try await api().columnOptions("resolution", scope: LibraryFilter(libraryID: "A+B", javOnly: false,
            state: .liked), search: "2160", offset: 100)
        XCTAssertEqual(result.items.first?.key, "3840x2160")
        XCTAssertEqual(result.hasMore, false)
        let facets = try JSONDecoder().decode(PeachFacets.self, from: Data("""
        {"years":[{"k":"none","label":"未知","n":1}],"regions":[{"k":"jp","label":"日本","n":4}]}
        """.utf8))
        XCTAssertEqual(facets.regions.first?.key, "jp")
        XCTAssertEqual(facets.regions.first?.label, "日本")
        XCTAssertEqual(facets.years.first?.key, "none")
    }

    func testRatingEntityRouteFiltersByStarAndPreservesScopeOnTagSelection() throws {
        let route = EntityRoute(kind: "rating", name: "5")
        let params = try query(route.filter)
        let data = Data(try XCTUnwrap(params["column_filters"]).utf8)
        let columns = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        XCTAssertEqual(columns, ["rating": ["5"]] as NSDictionary)
        XCTAssertNil(params["tag"])

        let scoped = route.selectingTag("剧情")
        XCTAssertEqual(scoped.kind, "rating")
        XCTAssertEqual(scoped.name, "5")
        XCTAssertEqual(scoped.tag, "剧情")
        let scopedParams = try query(scoped.filter)
        XCTAssertEqual(scopedParams["tag"], "剧情")
        let scopedData = Data(try XCTUnwrap(scopedParams["column_filters"]).utf8)
        let scopedColumns = try XCTUnwrap(JSONSerialization.jsonObject(with: scopedData) as? NSDictionary)
        XCTAssertEqual(scopedColumns, ["rating": ["5"]] as NSDictionary)
    }

    func testOnlySuccessfulPersonalWritesInvalidateLists() async throws {
        let failing = api("failure.invalid")
        do {
            try await failing.setLiked(id: 7, liked: true)
            XCTFail("A rejected preference change must throw")
        } catch is PeachAPIError {}
        XCTAssertEqual(failing.recordVersion, 0)

        let client = api()
        try await client.setLiked(id: 7, liked: false)
        try await client.feedback(id: 7, kind: "dislike")
        try await client.toggleWatchLater(id: 7)
        XCTAssertEqual(client.recordVersion, 3)
        XCTAssertEqual(client.playVersion, 0)
        try await client.markPlayed(id: 7)
        XCTAssertEqual(client.playVersion, 1)
        XCTAssertEqual(client.recordVersion, 3)
    }
}
