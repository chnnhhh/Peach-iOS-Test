import Foundation

struct RecentPlayback: Identifiable, Sendable {
    let item: PeachItem
    let seconds: Double
    var id: Int { item.id }
    var progress: Double {
        guard let duration = item.duration, duration > 0 else { return 0 }
        return min(1, max(0, seconds / duration))
    }

    // Match the original player's intro and credits cutoffs in the shelf too.
    static func isResumable(_ seconds: Double, duration: Double?) -> Bool {
        guard seconds.isFinite, seconds > 5 else { return false }
        guard let duration, duration > 0 else { return true }
        return seconds < duration - 10
    }
}

private struct PlayerMemoryResponse: Decodable {
    let position: PlaybackPosition?
}

private struct RecentPlaybackResponse: Decodable {
    struct Candidate: Decodable {
        let item: PeachItem?
        let position: PlaybackPosition?

        enum CodingKeys: String, CodingKey { case kind, key, position }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            // An online follow post may have the same numeric ID as an asset.
            let kind = try? container.decode(String.self, forKey: .kind)
            let key = try? container.decode(String.self, forKey: .key)
            if kind == "item", let candidate = try? PeachItem(from: decoder), candidate.id > 0,
               key == nil || key == "item:\(candidate.id)", candidate.location != "online" {
                item = candidate
            } else { item = nil }
            position = try? container.decode(PlaybackPosition.self, forKey: .position)
        }
    }

    let items: [Candidate]
}

extension PeachAPI {
    func recentPlayback(memory: PlayerMemory = .shared) async throws -> [RecentPlayback] {
        let response: RecentPlaybackResponse = try await get("/api/player/recent")
        var rows: [(stamp: Int64, row: RecentPlayback)] = []
        for candidate in response.items {
            guard let item = candidate.item else { continue }
            let point = memory.resolve(item.id, on: baseURL, remote: candidate.position)
            let seconds = point?.seconds ?? item.resumeTime
            guard RecentPlayback.isResumable(seconds, duration: item.duration) else { continue }
            rows.append((point?.updatedAt ?? 0, RecentPlayback(item: item, seconds: seconds)))
        }
        return rows.sorted { $0.stamp > $1.stamp }.map(\.row)
    }

    @MainActor
    func resumeSeconds(for item: PeachItem, memory: PlayerMemory = .shared) async -> Double {
        guard item.location != "online" else { return item.resumeTime }
        let fallback = { memory.resolve(item.id, on: self.baseURL)?.seconds ?? item.resumeTime }
        guard supportsPlaybackMemory else { return fallback() }
        do {
            let response: PlayerMemoryResponse = try await get("/api/player/memory",
                query: [URLQueryItem(name: "video", value: "item:\(item.id)")], timeout: 1.5)
            let point = memory.resolve(item.id, on: baseURL, remote: response.position)
            // Retry a pending checkpoint when the server is reachable again.
            // Untimestamped records from older app versions are local only.
            if let point, point.updatedAt > 1, point.updatedAt > (response.position?.updatedAt ?? 0),
               !Task.isCancelled {
                Task { await self.syncPosition(point, id: item.id, memory: memory) }
            }
            return point?.seconds ?? item.resumeTime
        } catch {
            return fallback()
        }
    }

    func syncPosition(_ point: PlaybackPosition, id: Int, memory: PlayerMemory = .shared) async {
        guard point.isValid else { return }
        do {
            let response: PlayerMemoryResponse = try await post("/api/player/memory",
                query: [URLQueryItem(name: "video", value: "item:\(id)")],
                body: ["position": ["seconds": point.seconds, "updated_at": point.updatedAt] as [String: Any]],
                includeOrigin: false, method: "PUT")
            if let confirmed = response.position {
                _ = memory.resolve(id, on: baseURL, remote: confirmed)
            }
        } catch {
            // The local checkpoint remains available for the next playback.
            PeachRuntimeLogger.shared.log("续播位置暂未同步 id=\(id)", level: .warning,
                                          category: "playback", source: "PeachAPI")
        }
    }
}
