import Foundation

public enum TagCreationState: Equatable, Sendable {
    case none
    case create(String)
    case alreadySelected(String)
    case matchesExisting(String)
    case tooLong(maxLength: Int)
}

public enum TagEditorDraft {
    public static let maxLength = 80
    public static let recentLimit = 12

    public static func normalize(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func matches(_ lhs: String, _ rhs: String) -> Bool {
        normalize(lhs).localizedCaseInsensitiveCompare(normalize(rhs)) == .orderedSame
    }

    public static func creationState(
        query: String,
        selected: [String],
        results: [String],
        loading: Bool,
        hasSearchError: Bool
    ) -> TagCreationState {
        let candidate = normalize(query)
        guard !candidate.isEmpty else { return .none }
        if candidate.unicodeScalars.count > maxLength {
            return .tooLong(maxLength: maxLength)
        }
        if let existing = selected.first(where: { matches($0, candidate) }) {
            return .alreadySelected(existing)
        }
        if !loading, !hasSearchError,
           let existing = results.first(where: { matches($0, candidate) }) {
            return .matchesExisting(existing)
        }
        guard !loading else { return .none }
        return .create(candidate)
    }

    /// Resolves what pressing the keyboard submit key should add, even if
    /// debounced search has not completed yet.
    public static func submitCandidate(
        query: String,
        selected: [String],
        results: [String],
        recent: [String]
    ) -> String? {
        let candidate = normalize(query)
        guard !candidate.isEmpty, candidate.unicodeScalars.count <= maxLength else { return nil }
        guard !selected.contains(where: { matches($0, candidate) }) else { return nil }
        if let existing = results.first(where: { matches($0, candidate) }) {
            return existing
        }
        if let existing = recent.first(where: { matches($0, candidate) }) {
            return existing
        }
        return candidate
    }

    public static func availableRecent(recent: [String], selected: [String]) -> [String] {
        recent.filter { tag in !selected.contains(where: { matches($0, tag) }) }
    }

    public static func availableResults(
        results: [String],
        selected: [String],
        recent: [String],
        query: String
    ) -> [String] {
        let normalizedQuery = normalize(query)
        return results.filter { tag in
            !selected.contains(where: { matches($0, tag) })
                && (!normalizedQuery.isEmpty || !recent.contains(where: { matches($0, tag) }))
        }
    }

    public static func appending(_ tag: String, to selected: [String]) -> [String] {
        let normalized = normalize(tag)
        guard !normalized.isEmpty, normalized.unicodeScalars.count <= maxLength else { return selected }
        guard !selected.contains(where: { matches($0, normalized) }) else { return selected }
        return selected + [normalized]
    }

    public static func newlyAdded(original: [String], saved: [String]) -> [String] {
        saved.filter { tag in !original.contains(where: { matches($0, tag) }) }
    }

    public static func updatedRecent(recent: [String], added: [String]) -> [String] {
        let filtered = recent.filter { existing in !added.contains(where: { matches($0, existing) }) }
        return Array((added.reversed() + filtered).prefix(recentLimit))
    }
}
