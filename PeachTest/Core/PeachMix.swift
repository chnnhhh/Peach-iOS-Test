import Foundation

/// The reason belongs to a seed/candidate pair, not to the work itself.
struct PeachMixEntry: Decodable, Identifiable, Hashable, Sendable {
    let item: PeachItem
    let reason: String
    var id: Int { item.id }

    init(item: PeachItem, reason: String = "") {
        self.item = item
        self.reason = reason
    }

    private enum CodingKeys: String, CodingKey {
        case why
        case codes = "why_codes"
        case tags = "why_tags"
    }

    init(from decoder: Decoder) throws {
        item = try PeachItem(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let why = (try? container.decode(String.self, forKey: .why))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let codes = (try? container.decode([String].self, forKey: .codes)) ?? []
        // A match may be explained only by why_tags. These are the shared
        // tags that Peach allows both works to display, in relevance order.
        let tags = (try? container.decode([String].self, forKey: .tags)) ?? []
        var parts = why.isEmpty ? codes.compactMap(Self.label) : [why]
        parts += tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        reason = parts.joined(separator: " · ")
    }

    private static func label(_ code: String) -> String? {
        switch code {
        case "labels.related.sameCreator": "同创作者"
        case "labels.related.sameSeries": "同系列"
        case "labels.related.samePerformer": "同出演者"
        case "labels.related.similarTags": "标签接近"
        case "labels.related.sameStudio": "同厂牌"
        default: nil
        }
    }
}

extension PeachAPI {
    func mix(id: Int, limit: Int = 28) async throws -> [PeachMixEntry] {
        struct Response: Decodable { let items: [PeachMixEntry] }

        guard limit > 0 else { return [] }
        let response: Response = try await get("/api/related", query: [
            URLQueryItem(name: "id", value: String(id)),
            URLQueryItem(name: "limit", value: String(min(limit, 60)))
        ])
        // Keep Peach's ranking and diversity order. Never queue the seed twice.
        var seen: Set<Int> = [id]
        return response.items.filter { entry in
            let item = entry.item
            return item.canPreviewVideo && item.feedback != "dislike"
                && (item.disposal ?? "").isEmpty && seen.insert(item.id).inserted
        }
    }
}
