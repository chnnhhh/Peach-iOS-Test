import SwiftUI

struct PlayerQueueActions {
    let index: Int
    let count: Int
    let hasMore: Bool
    let advance: (Int) -> Void
    let show: () -> Void

    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index + 1 < count || hasMore }
    var position: String { "\(index + 1) / \(count)\(hasMore ? "+" : "")" }
}

struct PlayerQueueButton: View {
    let queue: PlayerQueueActions

    var body: some View {
        Button(action: queue.show) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet").font(.system(size: 15, weight: .semibold))
                Text(queue.position).font(.caption.monospacedDigit().weight(.medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .playerGlass(Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .fixedSize()
        .buttonStyle(.plain)
        .accessibilityLabel("播放队列")
        .accessibilityValue(queue.position)
        .accessibilityIdentifier("player.queue")
    }
}

/// Kept outside the video surface and the immersive pager so dragging the
/// list cannot seek the current video or change the active page.
struct PlayerQueuePanel: View {
    let api: PeachAPI
    let mixReasons: [Int: String]?
    let startMix: (PlaybackQueue) -> Void
    let items: [PeachItem]
    let currentID: Int
    let hasMore: Bool
    let loading: Bool
    let failed: Bool
    let loadMore: () -> Void
    let select: (PeachItem) -> Void
    let close: () -> Void
    @State private var mixRequest: Int?
    @State private var mixError: String?

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.36).ignoresSafeArea().onTapGesture(perform: close)
            VStack(spacing: 0) {
                HStack {
                    Text(mixReasons == nil ? "播放队列" : "Mix · 自动连播").font(.headline)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.body.weight(.semibold))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("关闭队列")
                }
                .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
                if let current = items.first(where: { $0.id == currentID }), current.canPreviewVideo {
                    Button { mixRequest = currentID } label: {
                        HStack {
                            Label("以当前影片开始 Mix", systemImage: "shuffle")
                            Spacer()
                            if mixRequest != nil { ProgressView() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 46)
                        .foregroundStyle(PeachTheme.coral)
                        .background(PeachTheme.coral.opacity(0.1))
                    }
                    .disabled(mixRequest != nil)
                    .accessibilityIdentifier("player.startMix")
                    .task(id: mixRequest) {
                        guard let request = mixRequest, request == current.id else { return }
                        mixError = nil
                        defer { if mixRequest == request { mixRequest = nil } }
                        do {
                            let entries = try await api.mix(id: request)
                            guard !Task.isCancelled, mixRequest == request else { return }
                            guard !entries.isEmpty else { mixError = "暂无可播放的相似作品"; return }
                            startMix(.mix(start: current, entries: entries))
                        } catch {
                            if !Task.isCancelled { mixError = error.localizedDescription }
                        }
                    }
                    if let mixError {
                        Text(mixError).font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
                    }
                }
                Divider()
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(items) { item in
                                row(item).id(item.id)
                            }
                            if hasMore {
                                if loading { ProgressView().tint(.white).frame(height: 48) }
                                else {
                                    Button(failed ? "加载失败，点此重试" : "加载更多", action: loadMore)
                                        .foregroundStyle(PeachTheme.coral).frame(height: 48)
                                }
                            }
                        }.padding(8)
                    }
                    .onAppear { reader.scrollTo(currentID, anchor: .center) }
                    .onChange(of: currentID) { _, id in reader.scrollTo(id, anchor: .center) }
                }
            }
            .frame(maxWidth: 382)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.14)))
            .padding(12)
        }
        .preferredColorScheme(.dark)
        .onChange(of: currentID) { _, _ in mixRequest = nil; mixError = nil }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    private func row(_ item: PeachItem) -> some View {
        let active = item.id == currentID
        return Button { select(item) } label: {
            HStack(spacing: 10) {
                Image(systemName: active ? "waveform" : "play.fill")
                    .font(.caption.weight(.semibold)).frame(width: 18)
                    .foregroundStyle(active ? PeachTheme.coral : .white.opacity(0.48))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title.isEmpty ? item.displayNumber : item.title)
                        .font(.subheadline.weight(.medium)).lineLimit(2)
                        .foregroundStyle(active ? PeachTheme.coral : .white)
                    Text([item.displayNumber, item.playbackSpecs].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                    if let reason = mixReasons?[item.id], !reason.isEmpty {
                        Text(reason).font(.caption).foregroundStyle(PeachTheme.coral).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Text(item.durationText).font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.72)).fixedSize()
            }
            .padding(10).frame(maxWidth: .infinity, minHeight: 54)
            .background(active ? PeachTheme.coral.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("player.queue.\(item.id)")
    }
}
