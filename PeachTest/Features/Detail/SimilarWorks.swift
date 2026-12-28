import SwiftUI

struct SimilarWorks: View {
    let item: PeachItem
    let api: PeachAPI
    let startMix: ([PeachMixEntry]) -> Void

    private enum LoadState {
        case loading
        case failed
        case ready([PeachMixEntry])
    }

    @State private var state = LoadState.loading
    @State private var loadedRevision: [Int]?
    @State private var retry = 0

    var body: some View {
        let revision = [item.id, api.tagVersion, api.recordVersion, retry]
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("相似作品").font(.headline)
                Spacer()
                if case .ready(let entries) = state, !entries.isEmpty, item.canPreviewVideo {
                    Button { startMix(entries) } label: {
                        Label("以本片开始 Mix", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).frame(minHeight: 38)
                            .background(PeachTheme.coral.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PeachTheme.coral)
                    .accessibilityIdentifier("detail.mix")
                }
            }
            switch state {
            case .loading:
                ProgressView().tint(PeachTheme.coral)
            case .failed:
                Button { retry += 1 } label: {
                    Label("读取失败，点此重试", systemImage: "arrow.clockwise")
                }
                .font(.subheadline).foregroundStyle(PeachTheme.coral)
            case .ready(let entries) where entries.isEmpty:
                Text("暂无可播放的相似作品").font(.subheadline).foregroundStyle(.secondary)
            case .ready(let entries):
                cards(entries)
            }
        }
        .task(id: revision) {
            // Preserve the carousel and scroll position on a round trip to
            // another detail. Requery if a tag or preference was changed.
            guard loadedRevision != revision else { return }
            state = .loading
            do {
                let result = try await api.mix(id: item.id)
                guard !Task.isCancelled else { return }
                state = .ready(result)
                loadedRevision = revision
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed
            }
        }
    }

    private func cards(_ entries: [PeachMixEntry]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(entries) { entry in
                    NavigationLink {
                        ItemDetailView(item: entry.item, api: api, source: entries.map(\.item))
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            CoverPoster(item: entry.item, api: api)
                                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(alignment: .bottomTrailing) {
                                    Text(entry.item.durationText)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6).padding(.vertical, 3)
                                        .background(.black.opacity(0.65), in: Capsule())
                                        .padding(7)
                                }
                            Text(entry.item.title).font(.footnote.weight(.medium))
                                .lineLimit(2, reservesSpace: true)
                            if !entry.reason.isEmpty {
                                Text(entry.reason).font(.caption).foregroundStyle(PeachTheme.coral)
                                    .lineLimit(2, reservesSpace: true)
                            }
                        }
                        .frame(width: 140, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("detail.related.\(entry.id)")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
    }
}
