import Foundation

/// Matches Peach's player memory. A timestamped zero clears a previous resume
/// point even if an older activity response still has a nonzero leave ratio.
struct PlaybackPosition: Codable, Equatable, Sendable {
    let seconds: Double
    let updatedAt: Int64

    enum CodingKeys: String, CodingKey {
        case seconds
        case updatedAt = "updated_at"
    }

    var isValid: Bool {
        seconds.isFinite && (0...604_800).contains(seconds) && updatedAt > 0
            && updatedAt <= Int64(Date().timeIntervalSince1970 * 1_000) + 600_000
    }
}

final class PlayerMemory: @unchecked Sendable {
    static let shared = PlayerMemory()
    private let defaults: UserDefaults
    private let lock = NSLock()
    private func key(_ id: Int) -> String { "peach.playback.position." + String(id) }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // Earlier builds stored an unscoped number. Claim it for the first server
    // that opens the item, at timestamp 1 so any real server update wins.
    private func positions(for id: Int) -> [String: PlaybackPosition] {
        guard let data = defaults.data(forKey: key(id)) else { return [:] }
        return (try? JSONDecoder().decode([String: PlaybackPosition].self, from: data)) ?? [:]
    }

    private func store(_ positions: [String: PlaybackPosition], for id: Int) {
        guard let data = try? JSONEncoder().encode(positions) else { return }
        defaults.set(data, forKey: key(id))
    }

    /// Merge inside the same lock as local saves. A slow GET or out-of-order
    /// PUT reply must never overwrite a newer seek, pause or completion.
    func resolve(_ id: Int, on server: URL, remote: PlaybackPosition? = nil) -> PlaybackPosition? {
        lock.withLock {
            let scope = PeachAPI.originKey(for: server)
            var values = positions(for: id)
            let previous = values[scope]
            var result = previous?.isValid == true ? previous : nil
            if values.isEmpty {
                let legacy = PlaybackPosition(seconds: defaults.double(forKey: key(id)), updatedAt: 1)
                if legacy.seconds > 0, legacy.isValid { result = legacy }
            }
            if let remote, remote.isValid, remote.updatedAt >= (result?.updatedAt ?? 0) { result = remote }
            if let result, previous != result {
                values[scope] = result
                store(values, for: id)
            }
            return result
        }
    }

    @discardableResult
    func record(_ seconds: Double, for id: Int, on server: URL) -> PlaybackPosition? {
        lock.withLock {
            let scope = PeachAPI.originKey(for: server)
            var values = positions(for: id)
            let previous = values[scope]
            if previous?.seconds == seconds { return nil }
            let now = Int64(Date().timeIntervalSince1970 * 1_000)
            let last = previous?.isValid == true ? (previous?.updatedAt ?? 0) : 0
            let value = PlaybackPosition(seconds: seconds, updatedAt: max(now, last + 1))
            guard value.isValid else { return nil }
            values[scope] = value
            store(values, for: id)
            return value
        }
    }

    // Legacy single-server accessors. Playback uses the scoped methods above.
    func position(for id: Int) -> Double? {
        lock.withLock {
            let latest = positions(for: id).values.max { $0.updatedAt < $1.updatedAt }
            let seconds = latest?.seconds ?? defaults.double(forKey: key(id))
            return seconds > 0 ? seconds : nil
        }
    }

    func save(_ position: Double, for id: Int) {
        guard position.isFinite, position >= 0 else { return }
        lock.withLock { defaults.set(position, forKey: key(id)) }
    }

    func clear(_ id: Int) {
        lock.withLock { defaults.removeObject(forKey: key(id)) }
    }
}
