import SwiftUI

/// Independent requests keep a slow recommendation or unavailable history
/// from blocking the grid, or the other two sections.
struct LibraryHighlightsView: View {
    let api: PeachAPI
    let version: PeachVersion?
    let filter: LibraryFilter
    let seed: PeachItem?
    let canCycleMix: Bool
    var trailingRailWidth: CGFloat = 0
    let refresh: Int
    let play: (HomePlayback) -> Void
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
        VStack(alignment: .leading, spacing: 11) {
            if !recent.isEmpty {
                strip("继续观看", note: "全部媒体库") {
                    ForEach(recent) { entry in
                        Button {
                            play(HomePlayback(queue: PlaybackQueue(start: entry.item)))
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
                    .padding(.trailing, trailingRailWidth)
                    .frame(maxWidth: .infinity, minHeight: 280)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 0)
        .padding(.bottom, 12)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.headline)
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.leading, 20)
            .padding(.trailing, 20 + trailingRailWidth)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) { cards() }
                    .scrollTargetLayout()
            }
            .contentMargins(.leading, 20, for: .scrollContent)
            .contentMargins(.trailing, 20 + trailingRailWidth, for: .scrollContent)
            .ignoresSafeArea(.container, edges: trailingRailWidth > 0 ? .trailing : [])
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func artwork(_ item: PeachItem, sfwRadius: CGFloat = 10) -> some View {
        let key = item.coverKey.isEmpty ? item.displayNumber : item.coverKey
        let cover = item.hasCover ? api.coverURL(code: key, version: item.coverVersion) : nil
        return RemoteImage(url: cover ?? (item.hasThumb ? api.thumbURL(id: item.id) : nil), sfwRadius: sfwRadius)
    }

    private func title(_ item: PeachItem) -> String { item.displayNumber.isEmpty ? item.title : item.displayNumber }

    private func cleanedTitle(_ item: PeachItem) -> String? {
        var raw = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw == item.name {
            raw = (raw as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let code = item.displayNumber
        if !code.isEmpty, raw.lowercased().hasPrefix(code.lowercased()) {
            raw = String(raw.dropFirst(code.count))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-_·:")))
        }
        guard !raw.isEmpty, raw.lowercased() != code.lowercased() else { return nil }
        return raw
    }

    private func itemSubtitle(_ item: PeachItem) -> String? {
        let actors = item.performers.prefix(2).joined(separator: " · ")
        let desc = cleanedTitle(item)
        if !actors.isEmpty, let desc { return actors + " · " + desc }
        if !actors.isEmpty { return actors }
        if let desc { return desc }
        let fallback = [item.studio, item.releaseDate]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        return fallback.isEmpty ? nil : fallback
    }

    private func mixSeedSubtitle(_ mix: HomeMix) -> String {
        var parts: [String] = []
        let actors = mix.start.performers.prefix(2).joined(separator: " · ")
        if !actors.isEmpty { parts.append(actors) }
        let tags = mix.start.tags.prefix(3).joined(separator: " · ")
        if !tags.isEmpty { parts.append(tags) }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        if let desc = cleanedTitle(mix.start) { return desc }
        let reason = mix.entries.first?.reason ?? ""
        return reason.isEmpty ? "连播相似作品" : "接下来 · " + reason
    }

    private func card(_ item: PeachItem, progress: RecentPlayback? = nil) -> some View {
        let width: CGFloat = progress == nil ? 172 : 206
        let height: CGFloat = progress == nil ? 97 : 116
        let subtitle = itemSubtitle(item)
        return VStack(alignment: .leading, spacing: 5) {
            artwork(item)
                .frame(width: width, height: height)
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
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.72), in: Capsule()).padding(8)
                }
                .overlay(alignment: .bottom) {
                    if let progress {
                        ProgressView(value: progress.progress).tint(PeachTheme.coral)
                            .background(.white.opacity(0.18))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: progress == nil ? 13 : 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title(item))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(subtitle ?? " ")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(subtitle == nil ? 0 : 0.55))
                    .lineLimit(1)
            }
        }
        .frame(width: width)
        .foregroundStyle(.white)
        .contentShape(Rectangle())
    }

    private func mixCard(_ mix: HomeMix) -> some View {
        let fullQueue = PlaybackQueue.mix(start: mix.start, entries: mix.entries)
        let overlapsRail = trailingRailWidth > 0 && (recent.isEmpty || arrivals?.items.isEmpty != false)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                Button {
                    play(HomePlayback(queue: fullQueue))
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            if let first = mix.entries.first {
                                artwork(first.item, sfwRadius: 8)
                                    .frame(width: 70, height: 50)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .rotationEffect(.degrees(6))
                                    .offset(x: 6, y: 3)
                                    .opacity(0.85)
                            }
                            artwork(mix.start, sfwRadius: 8)
                                .frame(width: 74, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(.white.opacity(0.24)))
                                .offset(x: -3, y: -2)
                        }
                        .frame(width: 82, height: 58)

                        VStack(alignment: .leading, spacing: 3) {
                            Label("Mix · \(mix.entries.count + 1) 部连播", systemImage: "shuffle")
                                .font(.subheadline.bold())
                                .foregroundStyle(PeachTheme.coral)
                            Text("从「\(title(mix.start))」开始")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.92)
                            Text(mixSeedSubtitle(mix))
                                .font(.caption)
                                .lineLimit(1)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("home.mix")

                VStack(spacing: 5) {
                    Button {
                        play(HomePlayback(queue: fullQueue))
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(width: 36, height: 36)
                            .background(PeachTheme.coral, in: Circle())
                    }
                    .accessibilityLabel("播放 Mix")
                    if canCycleMix {
                        Button(action: cycleMix) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 26, height: 26)
                                .background(.white.opacity(0.1), in: Circle())
                        }
                        .accessibilityLabel("换一组 Mix")
                        .accessibilityIdentifier("home.mix.cycle")
                    }
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 14 + (overlapsRail ? trailingRailWidth : 0))

            if !mix.entries.isEmpty {
                Rectangle()
                    .fill(.white.opacity(0.08))
                    .frame(height: 1)
                    .padding(.leading, 14)
            .padding(.trailing, 14 + (overlapsRail ? trailingRailWidth : 0))

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(Array(mix.entries.prefix(10).enumerated()), id: \.element.id) { idx, entry in
                            Button {
                                play(HomePlayback(queue: fullQueue, startItem: entry.item))
                            } label: {
                                mixPreviewCard(entry, order: idx + 2)
                            }
                            .accessibilityIdentifier("home.mix.item.\(entry.id)")
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.leading, 14, for: .scrollContent)
                .contentMargins(.trailing, 14 + (overlapsRail ? trailingRailWidth : 0), for: .scrollContent)
                .ignoresSafeArea(.container, edges: trailingRailWidth > 0 ? .trailing : [])
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .padding(.vertical, 11)
        .background(LinearGradient(colors: [PeachTheme.coral.opacity(0.16), PeachTheme.surface],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(PeachTheme.coral.opacity(0.2)))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    private func mixPreviewCard(_ entry: PeachMixEntry, order: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            artwork(entry.item, sfwRadius: 7)
                .frame(width: 108, height: 60)
                .overlay(alignment: .topLeading) {
                    Text("#\(order)")
                        .font(.system(size: 9, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.62), in: Capsule())
                        .padding(5)
                }
                .overlay(alignment: .bottomTrailing) {
                    Text(entry.item.durationText)
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.68), in: Capsule())
                        .padding(5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(title(entry.item))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
            Text(entry.reason.isEmpty ? (itemSubtitle(entry.item) ?? "相似推荐") : entry.reason)
                .font(.caption2)
                .foregroundStyle(PeachTheme.coral.opacity(0.88))
                .lineLimit(1)
        }
        .frame(width: 108, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct HomePlayback: Identifiable {
    let id = UUID()
    let queue: PlaybackQueue
    var startItem: PeachItem? = nil
}

struct HomePlayerView: View {
    let api: PeachAPI
    let queue: PlaybackQueue
    var startItem: PeachItem? = nil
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
                guard let target = startItem ?? queue.items.first else { dismiss(); return }
                do {
                    // Recent cards omit dimensions. Resolve only the tapped
                    // work so 4K MKVs keep the original demux and seek policy.
                    let item = queue.isMix ? target : try await api.item(id: target.id)
                    try Task.checkCancellation()
                    guard item.id == target.id, item.canPreviewVideo else {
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
