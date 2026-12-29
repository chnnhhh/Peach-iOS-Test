import Foundation
import XCTest
@testable import PeachTestCore

final class TagEditorDraftTests: XCTestCase {
    func testNormalizeCollapsesWhitespaceIncludingFullWidth() {
        XCTAssertEqual(TagEditorDraft.normalize("  值得重看 \n"), "值得重看")
        XCTAssertEqual(TagEditorDraft.normalize("我的   精选\t标签"), "我的 精选 标签")
        XCTAssertEqual(TagEditorDraft.normalize("　海岸　日落　"), "海岸 日落")
        XCTAssertEqual(TagEditorDraft.normalize("   \n\t  "), "")
    }

    func testCreationStateOffersCreateOnlyWhenNoExactMatchAndWithinLimit() {
        XCTAssertEqual(
            TagEditorDraft.creationState(query: "   ", selected: ["海岸"], results: ["自然"], loading: false, hasSearchError: false),
            .none
        )
        XCTAssertEqual(
            TagEditorDraft.creationState(query: " 值得重看 ", selected: ["海岸"], results: ["自然"], loading: true, hasSearchError: false),
            .none
        )
        XCTAssertEqual(
            TagEditorDraft.creationState(query: " 值得重看 ", selected: ["海岸"], results: ["值得重看精选"], loading: false, hasSearchError: false),
            .create("值得重看")
        )
        // Exact match in search results suppresses duplicate creation (case-insensitive).
        XCTAssertEqual(
            TagEditorDraft.creationState(query: "hd", selected: [], results: ["HD", "HDR"], loading: false, hasSearchError: false),
            .matchesExisting("HD")
        )
        // Already selected suppresses creation even while search is loading.
        XCTAssertEqual(
            TagEditorDraft.creationState(query: "海岸", selected: ["海岸"], results: [], loading: true, hasSearchError: false),
            .alreadySelected("海岸")
        )
        XCTAssertEqual(
            TagEditorDraft.creationState(query: "hd", selected: ["HD"], results: [], loading: false, hasSearchError: false),
            .alreadySelected("HD")
        )
        // Search error still allows creating a new tag without being blocked by stale results.
        XCTAssertEqual(
            TagEditorDraft.creationState(query: "HD", selected: [], results: ["HD"], loading: false, hasSearchError: true),
            .create("HD")
        )
    }

    func testCreationStateEnforcesServerLengthLimit() {
        let eighty = String(repeating: "签", count: 80)
        let eightyOne = String(repeating: "签", count: 81)
        XCTAssertEqual(
            TagEditorDraft.creationState(query: eighty, selected: [], results: [], loading: false, hasSearchError: false),
            .create(eighty)
        )
        XCTAssertEqual(
            TagEditorDraft.creationState(query: eightyOne, selected: [], results: [], loading: true, hasSearchError: false),
            .tooLong(maxLength: 80)
        )
    }

    func testSubmitCandidateReusesExistingCasingAndCreatesCustomTag() {
        XCTAssertEqual(
            TagEditorDraft.submitCandidate(query: "hd", selected: [], results: ["HD"], recent: []),
            "HD"
        )
        XCTAssertEqual(
            TagEditorDraft.submitCandidate(query: "my tag", selected: [], results: [], recent: ["My Tag"]),
            "My Tag"
        )
        XCTAssertEqual(
            TagEditorDraft.submitCandidate(query: "  值得重看 ", selected: ["海岸"], results: ["自然"], recent: []),
            "值得重看"
        )
        XCTAssertNil(
            TagEditorDraft.submitCandidate(query: "海岸", selected: ["海岸"], results: ["海岸"], recent: [])
        )
        XCTAssertNil(
            TagEditorDraft.submitCandidate(query: String(repeating: "a", count: 81), selected: [], results: [], recent: [])
        )
    }

    func testAppendingAndRecentHistoryDeduplicateAndCapAtTwelve() {
        var selected = ["海岸"]
        selected = TagEditorDraft.appending("  值得重看 ", to: selected)
        selected = TagEditorDraft.appending("值得重看", to: selected)
        selected = TagEditorDraft.appending("我的精选", to: selected)
        XCTAssertEqual(selected, ["海岸", "值得重看", "我的精选"])

        let added = TagEditorDraft.newlyAdded(original: ["海岸"], saved: ["海岸", "值得重看", "我的精选"])
        XCTAssertEqual(added, ["值得重看", "我的精选"])

        let existingRecent = (1...12).map { "旧\($0)" }
        let updated = TagEditorDraft.updatedRecent(recent: existingRecent, added: added)
        XCTAssertEqual(updated.count, 12)
        XCTAssertEqual(Array(updated.prefix(3)), ["我的精选", "值得重看", "旧1"])
    }

    func testAvailableListsExcludeSelectedAndDeduplicateRecentOnEmptyQuery() {
        XCTAssertEqual(
            TagEditorDraft.availableRecent(recent: ["HD", "值得重看", "海岸"], selected: ["hd", "海岸"]),
            ["值得重看"]
        )
        XCTAssertEqual(
            TagEditorDraft.availableResults(results: ["海岸", "自然", "值得重看"], selected: ["海岸"], recent: ["值得重看"], query: ""),
            ["自然"]
        )
        XCTAssertEqual(
            TagEditorDraft.availableResults(results: ["海岸", "自然", "值得重看"], selected: ["海岸"], recent: ["值得重看"], query: "值得"),
            ["自然", "值得重看"]
        )
    }

    func testSaveTagsCreatesCustomTagAndHandlesSynonymNoop() async throws {
        let server = try TagEditStubServer()
        defer { server.stop() }
        let api = PeachAPI(baseURL: server.baseURL)
        let original = try JSONDecoder().decode(PeachItem.self, from: Data("""
        {"id":123,"name":"sample.mp4","tags":["海岸"],"mutation_revision":5}
        """.utf8))

        let saved = try await api.saveTags(item: original, selected: ["海岸", "值得重看", "我的精选"])
        XCTAssertEqual(saved.tags, ["海岸", "值得重看", "我的精选"])
        XCTAssertEqual(saved.mutationRevision, 6)
        XCTAssertEqual(server.lastAdd, ["值得重看", "我的精选"])
        XCTAssertEqual(server.lastRemove, [])

        // Simulate server synonym normalization resulting in no effective tag change.
        server.returnNoop = true
        let noopSaved = try await api.saveTags(item: saved, selected: ["海岸", "值得重看", "我的精选", "同义词"])
        XCTAssertEqual(noopSaved.tags, saved.tags)
        XCTAssertEqual(noopSaved.mutationRevision, 6)
    }
}

private final class TagEditStubServer: @unchecked Sendable {
    let baseURL: URL
    var lastAdd: [String] = []
    var lastRemove: [String] = []
    var returnNoop = false

    private let listenerSocket: Int32
    private let queue = DispatchQueue(label: "TagEditStubServer")
    private var stopped = false

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0, listen(fd, 8) == 0 else {
            close(fd)
            throw POSIXError(.EADDRINUSE)
        }
        var bound = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        let port = Int(UInt16(bigEndian: bound.sin_port))
        self.listenerSocket = fd
        self.baseURL = URL(string: "http://127.0.0.1:\(port)")!
        queue.async { [weak self] in self?.serve() }
    }

    func stop() {
        stopped = true
        close(listenerSocket)
    }

    private func serve() {
        while !stopped {
            let client = accept(listenerSocket, nil, nil)
            guard client >= 0 else { break }
            handle(client)
            close(client)
        }
    }

    private func handle(_ client: Int32) {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        var expectedBodyLength: Int?
        var headerEnd: Int?
        while true {
            let count = read(client, &chunk, chunk.count)
            if count <= 0 { break }
            buffer.append(chunk, count: count)
            if headerEnd == nil, let range = buffer.range(of: Data("\r\n\r\n".utf8)) {
                headerEnd = range.upperBound
                let headerText = String(decoding: buffer[..<range.lowerBound], as: UTF8.self)
                for line in headerText.split(separator: "\r\n") {
                    if line.lowercased().hasPrefix("content-length:"),
                       let length = Int(line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") {
                        expectedBodyLength = length
                    }
                }
            }
            if let end = headerEnd, let length = expectedBodyLength, buffer.count >= end + length {
                break
            }
        }
        guard let end = headerEnd else { return }
        let bodyData = buffer[end...]
        let json = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
        let revision = (json["expected_revision"] as? Int) ?? 1
        let tagsPayload = (json["tags"] as? [String: Any]) ?? [:]
        let add = (tagsPayload["add"] as? [String]) ?? []
        let remove = (tagsPayload["remove"] as? [String]) ?? []
        lastAdd = add
        lastRemove = remove

        let responseObj: [String: Any]
        if returnNoop {
            responseObj = [
                "ok": true,
                "changed": false,
                "item": [
                    "id": 123,
                    "name": "sample.mp4",
                    "tags": ["海岸", "值得重看", "我的精选"],
                    "mutation_revision": revision
                ]
            ]
        } else {
            let updatedTags = ["海岸"] + add
            responseObj = [
                "ok": true,
                "changed": true,
                "item": [
                    "id": 123,
                    "name": "sample.mp4",
                    "tags": updatedTags,
                    "mutation_revision": revision + 1
                ]
            ]
        }
        let payload = (try? JSONSerialization.data(withJSONObject: responseObj)) ?? Data()
        let header = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
        var response = Data(header.utf8)
        response.append(payload)
        response.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                _ = write(client, base, response.count)
            }
        }
    }
}
