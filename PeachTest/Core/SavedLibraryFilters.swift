import Foundation

/// The web catalog also remembers its storage and folder scope. Carry those
/// predicates through normal paging, edits and re-saving without guessing them.
struct WebFilterScope: Equatable, Codable, Sendable {
    static let keys = ["loc", "owner", "len", "browse", "folder", "folder_recursive"]
    private let values: [String: String]

    init?(_ params: [String: String]) {
        values = params.filter { Self.keys.contains($0.key) && !$0.value.isEmpty }
        if values.isEmpty { return nil }
    }

    var queryItems: [URLQueryItem] {
        Self.keys.compactMap { key in values[key].map { URLQueryItem(name: key, value: $0) } }
    }

    var label: String {
        var parts: [String] = []
        if let loc = values["loc"] {
            let sources = ["local": "本地", "online": "在线", "115": "115"]
            parts.append(loc.split(separator: ",").map { sources[String($0)] ?? String($0) }.joined(separator: "、"))
        }
        if values["owner"] == "none" { parts.append("未署名") }
        if let length = values["len"] {
            let labels = ["quick": "速食", "short": "短", "medium": "中", "long": "长"]
            parts.append("时长分组 " + (labels[length] ?? length))
        }
        if values["folder"] != nil {
            parts.append(values["folder_recursive"] == "0" ? "指定目录" : "指定目录及子目录")
        }
        return parts.isEmpty ? "网页目录" : parts.joined(separator: " · ")
    }
}

struct SavedLibraryFilter: Identifiable, Sendable {
    fileprivate let origin: String
    fileprivate let key: String
    let name: String
    let isLocal: Bool
    /// Unknown web conditions may still be played by the official queue, but
    /// must never be applied to the grid as a silently broader filter.
    let filter: LibraryFilter?
    var id: String { (isLocal ? "device:" : "server:") + key }

    func isSupported(on version: PeachVersion?) -> Bool {
        guard let filter else { return version?.supportsFilterQueues == true }
        guard CatalogState.available(on: version).contains(filter.state) else { return false }
        let advanced = filter.advanced
        if !advanced.excludedTags.isEmpty || !advanced.ratings.isEmpty || !advanced.resolutions.isEmpty {
            guard version?.supportsColumns == true else { return false }
        }
        if advanced.ranges.contains(where: { $0.key != .duration && !$0.value.isEmpty }) {
            guard version?.supportsRanges == true else { return false }
        }
        return true
    }
}

struct SavedFilterQueue: Sendable {
    let items: [PeachItem]
    let continuation: LibraryFilter?
    let truncated: Bool
}

private struct DeviceFilter: Codable {
    let id: String
    let name: String
    let filter: LibraryFilter
}

private enum FilterLink {
    static let paths: [String: CatalogState] = ["/": .all, "/unseen": .fresh, "/watch-later": .later, "/flagged": .flagged]
    static let keys = Set(WebFilterScope.keys + ["creator", "studio", "tag", "tag_match", "dur_min", "dur_max",
                                                  "orient", "region", "year", "sort", "dir", "q", "jav", "thumb", "state"])

    static func encode(_ query: [URLQueryItem], state: CatalogState) -> String? {
        let path = paths.first { $0.value == state }?.key ?? "/"
        // Mirror Python urlencode. The web app otherwise applies its own
        // default source/thumbnail preference when those keys are omitted.
        var fields = query.filter { !["offset", "limit", "count", "seed"].contains($0.name) }
        if path != "/" { fields.removeAll { $0.name == "state" } }
        if !fields.contains(where: { $0.name == "loc" }) { fields.append(URLQueryItem(name: "loc", value: "")) }
        if !fields.contains(where: { $0.name == "thumb" }) { fields.append(URLQueryItem(name: "thumb", value: "0")) }
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var pairs: [String] = []
        for item in fields {
            guard keys.contains(item.name), let value = item.value, value.unicodeScalars.count <= 1000,
                  let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
            pairs.append(item.name + "=" + encoded)
        }
        let href = path + "?" + pairs.joined(separator: "&")
        return href.utf8.count <= 4096 ? href : nil
    }

    static func decode(_ href: String) -> LibraryFilter? {
        // Form-encoded '+' is space. Decode before URLComponents interprets a
        // literal plus encoded as %2B. Never navigate to a supplied href.
        guard let url = URLComponents(string: href.replacingOccurrences(of: "+", with: "%20")),
              url.scheme == nil, url.host == nil, url.fragment == nil, let route = paths[url.path] else { return nil }
        var args: [String: String] = [:]
        for item in url.queryItems ?? [] {
            guard keys.contains(item.name) else { return nil }
            args[item.name] = item.value
        }
        args = args.filter { !$0.value.isEmpty }
        guard let state = CatalogState(rawValue: route == .all ? args["state"] ?? "" : route.rawValue) else { return nil }
        let order = args["sort"] ?? "daily"
        guard let sort = order == "daily" ? CatalogSort.seed : CatalogSort(rawValue: order) else { return nil }
        var filter = LibraryFilter(query: args["q"] ?? "", studio: args["studio"], javOnly: args["jav"] == "1",
                                   state: state, sort: sort, ascending: args["dir"] == "asc")
        filter.creator = args["creator"]
        filter.advanced.webScope = WebFilterScope(args)
        func values(_ key: String) -> Set<String> { Set((args[key] ?? "").split(separator: ",").map(String.init)) }
        filter.advanced.tags = values("tag")
        filter.advanced.matchAny = args["tag_match"] == "any"
        filter.advanced.years = values("year")
        filter.advanced.regions = values("region")
        filter.advanced.orientation = args["orient"] ?? ""
        filter.advanced.thumbnailsOnly = args["thumb"] == "1"
        func minutes(_ key: String) -> String? {
            guard let raw = args[key] else { return "" }
            guard let seconds = Double(raw), seconds.isFinite, seconds >= 0 else { return nil }
            let value = seconds / 60
            return Int(exactly: value).map(String.init) ?? String(value)
        }
        guard let min = minutes("dur_min"), let max = minutes("dur_max") else { return nil }
        filter.advanced[.duration] = CatalogBounds(minimum: min, maximum: max)
        return filter.advanced.validationError == nil ? filter : nil
    }
}

extension PeachAPI {
    private var filterOrigin: String { Self.originKey(for: baseURL) }
    private var filterStoreKey: String { "peach.saved-filters.v1." + filterOrigin }

    @MainActor
    private func deviceFilters(_ defaults: UserDefaults) throws -> [DeviceFilter] {
        guard let data = defaults.data(forKey: filterStoreKey) else { return [] }
        return try JSONDecoder().decode([DeviceFilter].self, from: data)
    }

    @MainActor
    func localFilters(defaults: UserDefaults = .standard) throws -> [SavedLibraryFilter] {
        try deviceFilters(defaults).map { row in
            SavedLibraryFilter(origin: filterOrigin, key: row.id, name: row.name, isLocal: true, filter: row.filter)
        }
    }

    private func savedFilter(_ row: PeachSavedFilter) -> SavedLibraryFilter {
        SavedLibraryFilter(origin: filterOrigin, key: row.id, name: row.name, isLocal: false, filter: FilterLink.decode(row.href))
    }

    func serverFilters() async throws -> [SavedLibraryFilter] {
        let rows = try await libraryShortcuts().filters
        var seen = Set<String>()
        return rows.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }.map(savedFilter)
    }

    private func syncLink(_ filter: LibraryFilter) throws -> String? {
        let query = try itemQuery(filter, offset: 0, limit: 60)
        return FilterLink.encode(query, state: filter.state)
    }

    func canSyncFilter(_ filter: LibraryFilter) -> Bool {
        (try? syncLink(filter)) != nil
    }

    private struct ShortcutReceipt: Decodable, Sendable {
        let ok: Bool
        let filters: [PeachSavedFilter]
    }

    @MainActor @discardableResult
    func saveFilter(_ filter: LibraryFilter, name: String, defaults: UserDefaults = .standard) async throws -> SavedLibraryFilter {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(title.unicodeScalars.count) else {
            throw PeachAPIError(message: "筛选名称需要 1 至 80 个字符")
        }
        if let href = try syncLink(filter) {
            let receipt: ShortcutReceipt = try await post("/api/library-shortcuts",
                body: ["action": "save_filter", "name": title, "href": href], includeOrigin: false)
            guard receipt.ok, let row = receipt.filters.last, row.name == title, !row.id.isEmpty else {
                throw PeachAPIError(message: "服务端未确认保存，请刷新筛选列表")
            }
            return savedFilter(row)
        }
        let row = DeviceFilter(id: UUID().uuidString, name: title, filter: filter)
        var rows = try deviceFilters(defaults)
        rows.insert(row, at: 0)
        defaults.set(try JSONEncoder().encode(rows), forKey: filterStoreKey)
        return SavedLibraryFilter(origin: filterOrigin, key: row.id, name: title, isLocal: true, filter: filter)
    }

    @MainActor
    func deleteFilter(_ entry: SavedLibraryFilter, defaults: UserDefaults = .standard) async throws {
        guard entry.origin == filterOrigin else { throw PeachAPIError(message: "请切换回保存筛选时的服务器") }
        if entry.isLocal {
            let rows = try deviceFilters(defaults).filter { $0.id != entry.key }
            defaults.set(try JSONEncoder().encode(rows), forKey: filterStoreKey)
        } else {
            let receipt: ShortcutReceipt = try await post("/api/library-shortcuts",
                body: ["action": "delete_filter", "id": entry.key], includeOrigin: false)
            guard receipt.ok, !receipt.filters.contains(where: { $0.id == entry.key }) else {
                throw PeachAPIError(message: "服务端未确认删除，请刷新筛选列表")
            }
        }
    }

    func filterQueue(_ entry: SavedLibraryFilter, version: PeachVersion?) async throws -> SavedFilterQueue {
        guard entry.origin == filterOrigin else { throw PeachAPIError(message: "请切换回保存筛选时的服务器") }
        guard entry.isSupported(on: version) else {
            throw PeachAPIError(message: "当前 Peach 版本不支持这组筛选条件")
        }
        if !entry.isLocal, version?.supportsFilterQueues == true {
            let page: PeachPage = try await get("/api/library-shortcuts/queue", query: [
                URLQueryItem(name: "id", value: entry.key)
            ])
            // This endpoint caps results at 200 and skips online rows *before*
            // pagination. An /api/items offset would point into a different list.
            return SavedFilterQueue(items: page.items.filter(\.canPreviewVideo), continuation: nil, truncated: page.hasMore == true)
        }
        guard let filter = entry.filter else { throw PeachAPIError(message: "此网页筛选需要 Peach 0.63 或更新版本") }
        var source: [PeachItem] = []
        var more = true
        while more {
            try Task.checkCancellation()
            let page = try await items(filter, offset: source.count, limit: 60)
            source += page.items
            more = !page.items.isEmpty && (page.hasMore ?? (source.count < (page.total ?? source.count)))
            if page.items.contains(where: \.canPreviewVideo) { break }
        }
        // Preserve every row when passing a continuation to PlaybackQueue:
        // its next offset is the source count, including unplayable rows.
        return SavedFilterQueue(items: source, continuation: more ? filter : nil, truncated: false)
    }
}
