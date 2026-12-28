import SwiftUI

/// Independent requests keep a slow recommendation or unavailable history
/// from blocking the grid, or the other two sections.
struct LibraryHighlightsView: View {
    let api: PeachAPI
    let version: PeachVersion?
    let filter: LibraryFilter
    let seed: PeachItem?
    let canCycleMix: Bool
    let refresh: Int
    let play: (PlaybackQueue) -> Void
    let cycleMix: () -> Void
    let openLibrary: () -> Void
    @State private var recent: [RecentPlayback] = []
    @State private var arrivals: PeachPage?
    @State private var mix: HomeMix?
    @State private var loadedRecent = false
    @State private var loadedArrivals = false

    private struct Request: Equatable {
        let refresh: Int
        var source: LibraryFilter?
        var seedID: Int?
        var history: Bool?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !recent.isEmpty {
                strip("继续观看", note: "全部媒体库") {
                    ForEach(recent) { entry in
                        Button {
                            play(PlaybackQueue(start: entry.item))
                        } label: {
                            card(entry.item, progress: entry)
                        }
                        .accessibilityIdentifier("home.resume.\(entry.id)")
                    }
                }
            }
            if let arrivals, !arrivals.items.isEmpty {
                strip("最近入库") {
                    ForEach(arrivals.items) { item in
                        NavigationLink {
                            ItemDetailView(item: item, api: api, source: arrivals.items,
                                           continuation: arrivals.hasMore == true ? filter.arrivalsFilter : nil)
                        } label: {
                            card(item)
                        }
                        .accessibilityIdentifier("home.new.\(item.id)")
                    }
                }
            }
            if let mix, seed?.id == mix.start.id { mixCard(mix) }
            if recent.isEmpty && arrivals?.items.isEmpty != false && mix == nil {
                if !loadedRecent && !loadedArrivals {
                    VStack(spacing: 14) {
                        ProgressView().tint(PeachTheme.coral)
                        Text("正在加载首页…").font(.subheadline).foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(maxWidth: .infinity, minHeight: 280)
                } else if loadedRecent && loadedArrivals {
                    ContentUnavailableView {
                        Label("暂无可继续观看的内容", systemImage: "house")
                    } description: {
                        Text("可以从馆藏开始浏览并播放作品。")
                    } actions: {
                        Button("浏览全部馆藏", action: openLibrary)
                            .buttonStyle(.borderedProminent)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 280)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .task(id: Request(refresh: refresh, history: version?.supportsPlayerHistory)) {
            let rows = try? await api.unfinishedItems(useHistory: version?.supportsPlayerHistory == true)
            guard !Task.isCancelled else { return }
            if let rows { recent = rows }
            loadedRecent = true
        }
        .task(id: Request(refresh: refresh, source: filter.arrivalsFilter)) {
            let page = try? await api.firstItems(filter.arrivalsFilter, limit: 12)
            guard !Task.isCancelled else { return }
            if let page { arrivals = page }
            loadedArrivals = true
        }
        .task(id: Request(refresh: refresh, seedID: seed?.id)) {
            guard let seed else { mix = nil; return }
            guard let entries = try? await api.mix(id: seed.id), !Task.isCancelled else { return }
            mix = entries.isEmpty ? nil : HomeMix(start: seed, entries: entries)
        }
    }

    private func strip<Content: View>(_ title: String, note: String? = nil, @ViewBuilder cards: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.headline)
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) { cards() }
                    .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func artwork(_ item: PeachItem) -> some View {
        let key = item.coverKey.isEmpty ? item.displayNumber : item.coverKey
        let cover = item.hasCover ? api.coverURL(code: key, version: item.coverVersion) : nil
        return RemoteImage(url: cover ?? (item.hasThumb ? api.thumbURL(id: item.id) : nil), sfwRadius: 10)
    }

    private func title(_ item: PeachItem) -> String { item.displayNumber.isEmpty ? item.title : item.displayNumber }

    private func card(_ item: PeachItem, progress: RecentPlayback? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            artwork(item)
                .frame(height: progress == nil ? 79 : 103)
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 4) {
                        if let progress {
                            Image(systemName: "play.fill")
                            Text(MediaClock.text(progress.seconds) + " / " + item.durationText)
                        } else {
                            Text(item.durationText)
                        }
                    }
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(.black.opacity(0.72), in: Capsule()).padding(8)
                }
                .overlay(alignment: .bottom) {
                    if let progress {
                        ProgressView(value: progress.progress).tint(PeachTheme.coral)
                            .background(.white.opacity(0.18))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(title(item)).font(.subheadline.weight(.medium)).lineLimit(1)
        }
        .frame(width: progress == nil ? 140 : 182)
        .foregroundStyle(.white)
        .contentShape(Rectangle())
    }

    private func mixCard(_ mix: HomeMix) -> some View {
        HStack(spacing: 15) {
            Button {
                play(.mix(start: mix.start, entries: mix.entries))
            } label: {
                HStack(spacing: 15) {
                    ZStack {
                        if let first = mix.entries.first {
                            artwork(first.item).frame(width: 56, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .rotationEffect(.degrees(9)).offset(x: 9)
                        }
                        artwork(mix.start).frame(width: 56, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.22)))
                            .rotationEffect(.degrees(-5)).offset(x: -5)
                    }.frame(width: 72)
                    VStack(alignment: .leading, spacing: 5) {
                        Label("Mix · \(mix.entries.count + 1) 部", systemImage: "shuffle")
                            .font(.subheadline.bold()).foregroundStyle(PeachTheme.coral)
                        Text("从「\(title(mix.start))」开始").font(.subheadline.weight(.medium)).lineLimit(1)
                        let reason = mix.entries.first?.reason ?? ""
                        Text(reason.isEmpty ? "连播相似作品" : "接下来 · " + reason)
                            .font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("home.mix")
            VStack(spacing: 8) {
                Button {
                    play(.mix(start: mix.start, entries: mix.entries))
                } label: {
                    Image(systemName: "play.fill").font(.subheadline).foregroundStyle(.black)
                        .frame(width: 36, height: 36).background(PeachTheme.coral, in: Circle())
                }
                .accessibilityLabel("播放 Mix")
                if canCycleMix {
                    Button(action: cycleMix) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(0.1), in: Circle())
                    }
                    .accessibilityLabel("换一组 Mix")
                    .accessibilityIdentifier("home.mix.cycle")
                }
            }
        }
        .padding(14)
        .background(LinearGradient(colors: [PeachTheme.coral.opacity(0.16), PeachTheme.surface],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(PeachTheme.coral.opacity(0.18)))
        .padding(.horizontal, 20)
    }
}

struct HomePlayback: Identifiable {
    let id = UUID()
    let queue: PlaybackQueue
}

struct HomePlayerView: View {
    let api: PeachAPI
    let queue: PlaybackQueue
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var preferences: Preferences
    @State private var confirmed = false
    @State private var session: PlayerPresentation?
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        if preferences.sfw && !confirmed {
            ContentUnavailableView {
                Label("SFW 模式已开启", systemImage: "eye.slash")
            } description: {
                Text(queue.isMix ? "将从当前作品开始连播。" : "将从上次观看的位置继续播放。")
            } actions: {
                Button("继续播放") { confirmed = true }.buttonStyle(.borderedProminent)
                Button("返回") { dismiss() }.accessibilityIdentifier("sfw.cancelPlayback")
            }
            .tint(PeachTheme.coral)
        } else if let session {
            PlayerView(session: session)
        } else {
            VStack(spacing: 18) {
                if let error {
                    Text(error).font(.callout)
                    Button("重试") { retry += 1 }
                } else { ProgressView("准备播放") }
                Button("关闭") { dismiss() }
            }.task(id: retry) {
                error = nil
                guard let first = queue.items.first else { dismiss(); return }
                do {
                    // Recent cards omit dimensions. Resolve only the tapped
                    // work so 4K MKVs keep the original demux and seek policy.
                    let item = queue.isMix ? first : try await api.item(id: first.id)
                    try Task.checkCancellation()
                    guard item.id == first.id, item.canPreviewVideo else {
                        error = "当前作品暂时无法播放"
                        return
                    }
                    session = .regular(item: item, api: api, queue: queue.isMix ? queue : PlaybackQueue(start: item))
                } catch {
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
        }
    }
}
