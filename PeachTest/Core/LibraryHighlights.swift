import Foundation

extension LibraryFilter {
    // Changing libraries or the JAV switch changes scope, not the user's
    // intent to browse. A search or any other predicate should show only hits.
    var showsHighlights: Bool {
        activeFilterCount == (javOnly ? 0 : 1)
    }

    var arrivalsFilter: LibraryFilter {
        LibraryFilter(libraryID: libraryID, javOnly: javOnly, sort: .new)
    }
}

extension PeachAPI {
    // Homepage strips don't need the additional aggregate query for totals.
    func firstItems(_ filter: LibraryFilter, limit: Int) async throws -> PeachPage {
        var query = try itemQuery(filter, offset: 0, limit: limit)
        query.removeAll { $0.name == "count" }
        query.append(URLQueryItem(name: "count", value: "0"))
        return try await get("/api/items", query: query)
    }

    func unfinishedItems(useHistory: Bool, memory: PlayerMemory = .shared) async throws -> [RecentPlayback] {
        if useHistory, let history = try? await recentPlayback(memory: memory) {
            return history
        }
        try Task.checkCancellation()
        let page = try await firstItems(LibraryFilter(javOnly: false, state: .played, sort: .played), limit: 16)
        return page.items.compactMap { item in
            guard item.canPreviewVideo else { return nil }
            let seconds = memory.resolve(item.id, on: baseURL)?.seconds ?? item.resumeTime
            guard RecentPlayback.isResumable(seconds, duration: item.duration) else { return nil }
            return RecentPlayback(item: item, seconds: seconds)
        }
    }
}

struct HomeMix: Sendable {
    let start: PeachItem
    let entries: [PeachMixEntry]

    static func candidates(in items: [PeachItem]) -> [PeachItem] {
        let eligible = items.filter { $0.canPreviewVideo && $0.feedback != "dislike" && ($0.disposal ?? "").isEmpty }
        var seen = Set<Int>()
        var ordered: [PeachItem] = []
        func appendMatching(_ predicate: (PeachItem) -> Bool) {
            for item in eligible where predicate(item) && seen.insert(item.id).inserted {
                ordered.append(item)
            }
        }
        appendMatching(\.liked)
        appendMatching(\.isFlagged)
        appendMatching { !$0.tags.isEmpty || !$0.performers.isEmpty || $0.studio != nil }
        appendMatching { _ in true }
        return ordered
    }

    static func seed(in items: [PeachItem]) -> PeachItem? {
        candidates(in: items).first
    }
}
