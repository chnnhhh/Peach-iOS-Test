import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import PeachTestCore

private final class ResumeFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let arguments = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        var body = Data("{}".utf8)
        var status = 200
        switch (request.httpMethod, url.path) {
        case ("POST", "/api/external-playback"):
            body = Data(#"{"url":"/external-stream/1"}"#.utf8)
        case ("POST", "/api/activity"):
            body = Data(#"{"ok":true}"#.utf8)
        case ("GET", "/api/player/recent"):
            body = Data("""
            {"items":[
              {"kind":"item","key":"item:1","id":1,"duration":120,"leave_ratio":0.9,"position":{"seconds":30.25,"updated_at":32}},
              {"kind":"item","id":2,"duration":120,"leave_ratio":0.5,"position":{"seconds":0,"updated_at":33}},
              {"kind":"item","id":3,"duration":120,"leave_ratio":0.3},
              {"kind":"item","id":4,"duration":120,"position":{"seconds":115,"updated_at":38}},
              {"kind":"item","id":5,"duration":120,"position":{"seconds":4,"updated_at":35}},
              {"kind":"follow","key":"follow:1:main","id":1,"duration":120,"position":{"seconds":60,"updated_at":99}},
              {"kind":"item","id":6,"duration":120,"leave_ratio":0.4,"position":{"seconds":-1,"updated_at":47}},
              {"kind":"item","id":7,"duration":120,"position":{"seconds":41,"updated_at":44}}
            ]}
            """.utf8)
        case ("GET", "/api/player/memory"):
            XCTAssertEqual(arguments, [URLQueryItem(name: "video", value: "item:1")])
            XCTAssertEqual(request.timeoutInterval, 1.5, accuracy: 0.01)
            if url.host == "offline.invalid" { status = 503 }
            else { body = Data(#"{"position":{"seconds":39.75,"updated_at":40}}"#.utf8) }
        case ("PUT", "/api/player/memory"):
            XCTAssertEqual(arguments, [URLQueryItem(name: "video", value: "item:1")])
            XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
            if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 1024)
                body = Data()
                while true {
                    let n = stream.read(&bytes, maxLength: bytes.count)
                    if n <= 0 { break }
                    body.append(contentsOf: bytes.prefix(n))
                }
            } else { body = request.httpBody ?? Data() }
            // No unrelated preference or subtitle selection should change.
            let payload = try? JSONSerialization.jsonObject(with: body) as? NSDictionary
            if url.host == "controller.invalid" {
                let point = payload?["position"] as? NSDictionary
                XCTAssertTrue([0, 48.125].contains(point?["seconds"] as? Double ?? -1))
            } else {
                XCTAssertEqual(payload, ["position": ["seconds": 0, "updated_at": 62]] as NSDictionary)
            }
        default: XCTFail("Unexpected request " + url.path)
        }
        let http = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

#if canImport(AVFoundation)
@MainActor
private final class ResumeDecoder: LocalOriginalPlayer {
    var reportingPosition: Double?
    var inputBytes: UInt64?
    var onEvent: ((LocalPlaybackEvent) -> Void)?
    func setPlayback(_ shouldPlay: Bool, rate: Float) {}
    func setMuted(_ muted: Bool) {}
    func stop() {}
    func seek(to time: Double, completion: @escaping (Double?) -> Void) {
        reportingPosition = time
        completion(time)
    }
}
#endif

@MainActor
final class ServerResumeTests: XCTestCase {
    private func api(host: String = "resume.invalid") -> PeachAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ResumeFixture.self]
        let api = PeachAPI(baseURL: URL(string: "https://" + host)!, session: URLSession(configuration: config))
        api.supportsPlaybackMemory = true
        return api
    }

    private func isolatedMemory() -> PlayerMemory {
        let suite = UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return PlayerMemory(defaults: UserDefaults(suiteName: suite)!)
    }

    #if canImport(AVFoundation)
    func testControllerUsesExactTimeAndStopCannotUndoAnEnd() async throws {
        let client = api(host: "controller.invalid")
        let memory = isolatedMemory()
        let decoder = ResumeDecoder()
        let data = Data(#"{"id":1,"name":"sample.mkv","duration":120,"leave_ratio":0.5}"#.utf8)
        let item = try JSONDecoder().decode(PeachItem.self, from: data)
        let controller = PlaybackController(api: client, item: item, memory: memory) { _, _ in decoder }
        await controller.activate()
        XCTAssertEqual(decoder.reportingPosition, 39.75)
        decoder.reportingPosition = 48.125
        controller.pause()
        XCTAssertEqual(memory.resolve(1, on: client.baseURL)?.seconds, 48.125)
        decoder.reportingPosition = nil
        decoder.onEvent?(.ended)
        decoder.reportingPosition = 119.75
        controller.stop()
        XCTAssertEqual(memory.resolve(1, on: client.baseURL)?.seconds, 0)
    }
    #endif

    func testRecentUsesNewestExactPointExcludesFollowAndCompletedRows() async throws {
        let client = api()
        let memory = isolatedMemory()
        memory.record(58.75, for: 7, on: client.baseURL)
        let rows = try await client.recentPlayback(memory: memory)
        XCTAssertEqual(rows.map(\.id), [7, 1, 3, 6])
        XCTAssertEqual(rows.map(\.seconds), [58.75, 30.25, 36, 48])
        XCTAssertEqual(rows[1].progress, 30.25 / 120, accuracy: 0.0001)
        XCTAssertEqual(memory.resolve(1, on: client.baseURL)?.seconds, 30.25)
    }

    func testRemoteCheckpointReplacesLegacyAndCompletedZeroWinsOverRatio() async throws {
        let client = api()
        let memory = isolatedMemory()
        memory.save(71, for: 1)
        let item = try JSONDecoder().decode(PeachItem.self, from: Data(#"{"id":1,"duration":120,"leave_ratio":0.5}"#.utf8))
        let seconds = await client.resumeSeconds(for: item, memory: memory)
        XCTAssertEqual(seconds, 39.75)
        await client.syncPosition(PlaybackPosition(seconds: 0, updatedAt: 62), id: 1, memory: memory)
        client.supportsPlaybackMemory = false
        let reset = await client.resumeSeconds(for: item, memory: memory)
        XCTAssertEqual(reset, 0)
    }

    func testFailedLookupFallsBackToLocalThenRatioOnOtherServer() async throws {
        let memory = isolatedMemory()
        let item = try JSONDecoder().decode(PeachItem.self, from: Data(#"{"id":1,"duration":120,"leave_ratio":0.5}"#.utf8))
        let offline = api(host: "offline.invalid")
        memory.record(73.125, for: 1, on: offline.baseURL)
        let local = await offline.resumeSeconds(for: item, memory: memory)
        XCTAssertEqual(local, 73.125)
        let legacy = api(host: "other.invalid")
        legacy.supportsPlaybackMemory = false
        let fallback = await legacy.resumeSeconds(for: item, memory: memory)
        XCTAssertEqual(fallback, 60)
    }

    func testLateResponsesCannotRollBackNewerSeekOrCompletion() async throws {
        let client = api()
        let memory = isolatedMemory()
        let origin = client.baseURL
        let earlier = try XCTUnwrap(memory.record(111, for: 1, on: origin))
        let later = try XCTUnwrap(memory.record(21, for: 1, on: origin))
        XCTAssertGreaterThan(later.updatedAt, earlier.updatedAt)
        XCTAssertEqual(memory.resolve(1, on: origin, remote: earlier), later)
        XCTAssertNil(memory.record(21, for: 1, on: origin))
        let finished = try XCTUnwrap(memory.record(0, for: 1, on: origin))
        XCTAssertEqual(memory.resolve(1, on: origin, remote: later), finished)
        XCTAssertNil(memory.record(.infinity, for: 1, on: origin))
        XCTAssertNil(memory.record(-3, for: 1, on: origin))
        XCTAssertEqual(memory.resolve(1, on: origin), finished)
    }
}
