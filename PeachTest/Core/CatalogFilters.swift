import Foundation

/// Only the running version describes the API. The release and userscript
/// versions in /api/client-updates may both be newer than the server.
struct PeachVersion: Equatable, Sendable {
    let text: String
    private let major: Int
    private let minor: Int

    init?(_ value: String?) {
        guard let value else { return nil }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.drop(while: { $0 == "v" }).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, let major = Int(parts[0]), let minor = Int(parts[1]),
              major >= 0, minor >= 0 else { return nil }
        self.text = text
        self.major = major
        self.minor = minor
    }

    var supportsColumns: Bool { major > 0 || minor >= 59 }
    var supportsRanges: Bool { major > 0 || minor >= 60 }
    var supportsFilterQueues: Bool { major > 0 || minor >= 63 }
    var supportsPlayerHistory: Bool { major > 0 || minor >= 64 }
    var supportsPersonalLists: Bool { major > 0 || minor >= 65 }
}

extension PeachConfiguration {
    var serverVersion: PeachVersion? {
        for fact in facts where ["版本", "version"].contains(fact.term.lowercased()) {
            if let version = PeachVersion(fact.value) { return version }
        }
        return nil
    }
}

enum CatalogMetric: String, CaseIterable, Identifiable, Codable, Sendable {
    case duration = "dur", size, plays, climax = "o"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .duration: return "时长（分钟）"
        case .size: return "体积（GB）"
        case .plays: return "观看次数"
        case .climax: return "高潮次数"
        }
    }
    var allowsDecimals: Bool { self == .duration || self == .size }
    var multiplier: Double {
        switch self {
        case .duration: return 60
        case .size: return 1_073_741_824
        case .plays, .climax: return 1
        }
    }
}

struct CatalogBounds: Equatable, Codable, Sendable {
    var minimum = ""
    var maximum = ""
    var isEmpty: Bool { minimum.isEmpty && maximum.isEmpty }

    func values(for metric: CatalogMetric) throws -> [String: Double] {
        var bounds: [String: Double] = [:]
        for (key, text) in [("min", minimum), ("max", maximum)] where !text.isEmpty {
            let normalized = text.replacingOccurrences(of: ",", with: ".")
            guard normalized.allSatisfy({ $0.isNumber || (metric.allowsDecimals && $0 == ".") }),
                  let value = Double(normalized), value >= 0, value * metric.multiplier <= 9_007_199_254_740_991 else {
                throw PeachAPIError(message: "\(metric.label)请输入有效的非负\(metric.allowsDecimals ? "数" : "整数")")
            }
            bounds[key] = value * metric.multiplier
        }
        if let min = bounds["min"], let max = bounds["max"], min > max {
            throw PeachAPIError(message: "\(metric.label)的下限不能大于上限")
        }
        return bounds
    }
}

struct CatalogFilters: Equatable, Codable, Sendable {
    var tags: Set<String> = []
    var matchAny = false
    var excludedTags: Set<String> = []
    var years: Set<String> = []
    var regions: Set<String> = []
    var orientation = ""
    var thumbnailsOnly = false
    var ratings: Set<String> = []
    var resolutions: Set<String> = []
    var ranges: [CatalogMetric: CatalogBounds] = [:]
    var webScope: WebFilterScope?

    var webScopeLabel: String? { webScope?.label }
    mutating func clearWebScope() { webScope = nil }

    subscript(metric: CatalogMetric) -> CatalogBounds {
        get { ranges[metric] ?? CatalogBounds() }
        set { ranges[metric] = newValue.isEmpty ? nil : newValue }
    }

    var activeCount: Int {
        [!tags.isEmpty, !excludedTags.isEmpty, !years.isEmpty, !regions.isEmpty, !orientation.isEmpty,
         thumbnailsOnly, !ratings.isEmpty, !resolutions.isEmpty, webScope != nil].filter { $0 }.count
            + ranges.values.filter { !$0.isEmpty }.count
    }

    var validationError: String? {
        for (metric, range) in ranges {
            do { _ = try range.values(for: metric) }
            catch { return error.localizedDescription }
        }
        return nil
    }

    // Keep the column filters in a single JSON object. Sending duplicate
    // parameters drops earlier predicates on the Peach server.
    func queryItems() throws -> [URLQueryItem] {
        var query: [URLQueryItem] = []
        func add(_ key: String, _ value: String) {
            if !value.isEmpty { query.append(URLQueryItem(name: key, value: value)) }
        }
        add("tag", tags.sorted().joined(separator: ","))
        if tags.count > 1 && matchAny { add("tag_match", "any") }
        add("year", years.sorted().joined(separator: ","))
        add("region", regions.sorted().joined(separator: ","))
        add("orient", orientation)
        if thumbnailsOnly { add("thumb", "1") }
        if let webScope { query += webScope.queryItems }

        var columns: [String: Any] = [:]
        if !excludedTags.isEmpty { columns["tags"] = ["exclude": excludedTags.sorted()] }
        if !ratings.isEmpty { columns["rating"] = ratings.sorted() }
        if !resolutions.isEmpty { columns["resolution"] = resolutions.sorted() }
        for (metric, range) in ranges where !range.isEmpty {
            let bounds = try range.values(for: metric)
            if metric == .duration {
                for (key, value) in bounds { add("dur_" + key, String(value)) }
            } else {
                columns[metric.rawValue] = ["range": bounds]
            }
        }
        if !columns.isEmpty {
            let data = try JSONSerialization.data(withJSONObject: columns, options: .sortedKeys)
            add("column_filters", String(decoding: data, as: UTF8.self))
        }
        return query
    }
}
