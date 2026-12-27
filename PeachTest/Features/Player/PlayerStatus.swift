import AVFoundation
import Network
import SwiftUI

struct PlayerStatus: View {
    let model: PlaybackController

    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.start(queue: DispatchQueue(label: "peach.player.network", qos: .utility))
        return monitor
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 12) {
                network
                Text(context.date, style: .time)
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(.white.opacity(0.92))
            .shadow(color: .black, radius: 3)
            .lineLimit(1)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var network: some View {
        let path = Self.monitor.currentPath
        if path.status == .unsatisfied {
            Label("网络已断开", systemImage: "wifi.slash").foregroundStyle(PeachTheme.amber)
        } else {
            HStack(spacing: 4) {
                if path.usesInterfaceType(.wifi) {
                    Image(systemName: "wifi").accessibilityLabel("无线网络")
                } else if path.usesInterfaceType(.cellular) {
                    Image(systemName: "antenna.radiowaves.left.and.right").accessibilityLabel("蜂窝网络")
                } else {
                    Image(systemName: "network").accessibilityLabel("网络")
                }
                if model.player?.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                   model.player?.reasonForWaitingToPlay == .toMinimizeStalls, !model.isScrubbing {
                    Text("缓冲中").foregroundStyle(PeachTheme.amber)
                }
                Image(systemName: "arrow.down").font(.caption2.weight(.bold))
                Text(model.readRate.text).accessibilityIdentifier("player.speed")
            }
        }
    }
}

struct PlayerSpecs: View {
    @ObservedObject var model: PlaybackController

    var body: some View {
        let backend = model.localPlayer != nil
            ? (model.localDecoder == .software ? "VLC 软解" : "VLC")
            : (model.player != nil ? "AVPlayer" : "")
        Text([model.item.playbackSpecs, backend].filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.78))
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityIdentifier("player.specs")
            .accessibilityHint(model.formatNote ?? "")
    }
}
