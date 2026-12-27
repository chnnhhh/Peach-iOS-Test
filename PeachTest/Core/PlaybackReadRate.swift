import Foundation

/// Rolling throughput of the current media input. Never substitute the
/// video's encoded bitrate or unrelated traffic from the device.
struct PlaybackReadRate {
    private var samples: [(time: TimeInterval, bytes: UInt64)] = []
    private(set) var bytesPerSecond: Double?

    mutating func record(bytes: UInt64?, at time: TimeInterval) {
        guard let bytes, time.isFinite else {
            self = Self()
            return
        }
        if let last = samples.last, bytes < last.bytes || time <= last.time {
            self = Self()
        }
        samples.removeAll { time - $0.time > 3.5 }
        bytesPerSecond = samples.first.map { first in
            Double(bytes - first.bytes) / (time - first.time)
        }
        samples.append((time, bytes))
    }

    var text: String {
        guard let rate = bytesPerSecond else { return "— KB/s" }
        if rate >= 1_000_000 { return String(format: "%.2f MB/s", rate / 1_000_000) }
        return String(format: "%.0f KB/s", rate / 1_000)
    }
}

extension PeachItem {
    var playbackSpecs: String {
        var parts: [String] = []
        if let width, let height, min(width, height) > 0 {
            let long = max(width, height)
            let short = min(width, height)
            if long >= 7680 { parts.append("8K") }
            else if long >= 3840 { parts.append("4K") }
            else { parts.append("\(short)p") }
        }
        let container = (name as NSString).pathExtension
        if !container.isEmpty { parts.append(container.uppercased()) }
        return parts.joined(separator: " · ")
    }
}
