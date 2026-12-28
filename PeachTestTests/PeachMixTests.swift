import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import PeachTestCore

private final class MixFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(url.path, "/api/related")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "id" }?.value, "45")
        XCTAssertEqual(query.first { $0.name == "limit" }?.value, "60")
        let json = """
        {"items":[
          {"id":45,"duration":300},
          {"id":18,"duration":340,"why":"同出演者","why_tags":["晨光","海边"],"related_score":0.51},
          {"id":17,"duration":300,"feedback":"dislike"},
          {"id":15,"duration":300,"location":"online"},
          {"id":14,"duration":300,"cost":"metered"},
          {"id":20,"duration":300,"disposal":"trash"},
          {"id":16,"duration":0},
          {"id":18,"duration":340,"why":"同系列"},
          {"id":46,"duration":400,"why":"","why_codes":[],"why_tags":["纪录片"],"related_score":0.95}
        ]}
        """
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class PeachMixTests: XCTestCase {
    func testMixHonorsServerOrderAndKeepsOnlyDistinctPlayableRecommendations() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MixFixture.self]
        let api = PeachAPI(baseURL: URL(string: "https://mix.invalid")!, session: URLSession(configuration: config))
        let entries = try await api.mix(id: 45, limit: 100)
        XCTAssertEqual(entries.map(\.id), [18, 46])
        XCTAssertEqual(entries.map(\.reason), ["同出演者 · 晨光 · 海边", "纪录片"])
    }

    func testReasonsFallBackWithoutInferringPrivateOrUnknownTags() throws {
        let entries = try JSONDecoder().decode([PeachMixEntry].self, from: Data("""
        [
          {"id":1,"why":"同系列 · 同演员"},
          {"id":2,"why_codes":["labels.related.sameStudio","unknown","labels.related.sameCreator"]},
          {"id":3,"tags":["一个标签"],"shared_tags":[23,42]},
          {"id":4,"why":"  同系列  ","why_tags":[null],"why_codes":["labels.related.sameSeries"]}
        ]
        """.utf8))
        XCTAssertEqual(entries.map(\.reason), ["同系列 · 同演员", "同厂牌 · 同创作者", "", "同系列"])
    }
}
