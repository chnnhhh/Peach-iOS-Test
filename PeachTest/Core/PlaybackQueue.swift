import Foundation

/// A snapshot of the source order. Pagination uses the server's row offset,
/// including rows skipped because they are duplicates or cannot play.
struct PlaybackQueue {
    private(set) var items: [PeachItem] = []
    private(set) var continuation: LibraryFilter?
    private(set) var offset = 0
    private var known = Set<Int>()
    private(set) var mixReasons: [Int: String]?

    var isMix: Bool { mixReasons != nil }

    static func mix(start: PeachItem, entries: [PeachMixEntry]) -> Self {
        var queue = Self(start: start)
        var reasons = [Int: String]()
        for entry in entries where entry.item.canPreviewVideo && queue.known.insert(entry.id).inserted {
            queue.items.append(entry.item)
            reasons[entry.id] = entry.reason
        }
        queue.mixReasons = reasons
        return queue
    }

    init(start: PeachItem, source: [PeachItem] = [], continuation: LibraryFilter? = nil) {
        guard source.contains(where: { $0.id == start.id }) else {
            items = [start]
            known = [start.id]
            return
        }
        self.continuation = continuation
        offset = source.count
        for item in source where known.insert(item.id).inserted {
            if item.id == start.id { items.append(start) }
            else if item.canPreviewVideo { items.append(item) }
        }
    }

    mutating func append(_ page: PeachPage, limit: Int) {
        guard continuation != nil else { return }
        for item in page.items where item.canPreviewVideo && known.insert(item.id).inserted {
            items.append(item)
        }
        offset += page.items.count
        let more = page.hasMore ?? page.total.map { offset < $0 } ?? (page.items.count == limit)
        if !more || page.items.isEmpty { continuation = nil }
    }
}
