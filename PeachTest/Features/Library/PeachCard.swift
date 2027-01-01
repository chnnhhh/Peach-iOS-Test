import SwiftUI

struct PeachCard: View {
    let item: PeachItem
    let api: PeachAPI
    var density: PeachDensity = .big
    var portrait = false
    var previewing = false

    private var coverURL: URL? {
        guard item.hasCover else { return nil }
        return api.coverURL(code: item.coverKey.isEmpty ? item.displayNumber : item.coverKey)
    }

    private var hasStatusBadges: Bool {
        item.ratingStars > 0
            || item.oCount > 0
            || item.liked
            || item.watchLater
            || item.feedback == "seen"
            || item.feedback == "dislike"
    }

    var body: some View {
        if density == .big, portrait {
            portraitCard
        } else if density == .big {
            bigCard
        } else {
            denseCard
        }
    }

    private var portraitCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                CoverPoster(item: item, api: api)
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .overlay { if previewing { DwellVideoPreview(item: item, api: api) } }
                    .background(GeometryReader { geometry in
                        Color.clear.preference(
                            key: PreviewBoundsKey.self,
                            value: previewing ? [item.id: geometry.frame(in: .named("libraryViewport"))] : [:]
                        )
                    })
                    .overlay(alignment: .bottom) {
                        progressBar(height: 3)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                if previewing {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                        Text("预览中 · 再点进入").font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .duoGlass(Capsule())
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                Text(item.durationText)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 5)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                    .padding(10)
                Image(systemName: "externaldrive")
                    .font(.system(size: 16)).foregroundStyle(.white.opacity(0.85))
                    .padding(8).background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                    .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if hasStatusBadges {
                    statusBadgePill(compact: false)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                if let actor = item.performerRefs.first, actor.hasImage == true {
                    RemoteImage(url: api.entityImageURL(kind: "performer", id: actor.id, version: actor.imageVersion), sfwRadius: 5)
                        .frame(width: 36, height: 36).clipShape(Circle())
                }
                VStack(alignment: .leading, spacing: 9) {
                    (Text(item.displayNumber).bold() + Text("  " + item.title))
                        .font(.subheadline).foregroundStyle(.white.opacity(0.92))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 9) {
                        if let actor = item.performers.first {
                            Label(actor, systemImage: "person")
                        }
                        if let date = item.releaseDate, !date.isEmpty {
                            Label(date, systemImage: "calendar")
                        }
                        if let size = item.sizeText {
                            Label(size, systemImage: "externaldrive")
                        }
                    }
                    .font(.caption2).foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    if !item.tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(Array(item.tags.prefix(2)), id: \.self) { tag in
                                Text(tag).font(.caption).foregroundStyle(.white.opacity(0.65))
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(PeachTheme.field, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
        .background(PeachTheme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(previewing ? PeachTheme.coral : .clear, lineWidth: 2)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.card.\(item.id)")
    }

    private var bigCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            RemoteImage(url: coverURL)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    if hasStatusBadges {
                        statusBadgePill(compact: true)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill").font(.system(size: 8))
                        Text(item.durationText).font(.caption2.monospacedDigit().weight(.medium))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(.black.opacity(0.52), in: Capsule())
                    .padding(7)
                }
                .overlay(alignment: .bottom) {
                    progressBar(height: 2.5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.displayNumber.isEmpty ? "—" : item.displayNumber)
                        .font(.caption2.weight(.bold).monospaced())
                        .foregroundStyle(PeachTheme.coral)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let resolution = item.resolution {
                        Text(resolution)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.36))
                            .lineLimit(1)
                    }
                }
                Text(item.title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
                if !item.performers.isEmpty {
                    Text(item.performers.prefix(2).joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.42))
                        .lineLimit(1)
                } else if let studio = item.studio, !studio.isEmpty {
                    Text(studio)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.42))
                        .lineLimit(1)
                }
            }
            .padding(.top, 8)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.card.\(item.id)")
        .accessibilityLabel("\(item.displayNumber)，\(item.title)")
    }

    private var denseCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            RemoteImage(url: coverURL)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if hasStatusBadges {
                        statusBadgePill(compact: true)
                            .padding(5)
                    }
                }
                .overlay(alignment: .bottom) {
                    progressBar(height: 2.5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(item.displayNumber.isEmpty ? item.title : item.displayNumber)
                .font(.system(size: 10, weight: .semibold).monospaced())
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
            if !item.performers.isEmpty {
                Text(item.performers.prefix(1).joined())
                    .font(.system(size: 8))
                    .foregroundStyle(.white.opacity(0.38))
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.card.\(item.id)")
    }

    @ViewBuilder
    private func progressBar(height: CGFloat) -> some View {
        if item.progress > 0 {
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.22))
                Rectangle()
                    .fill(PeachTheme.coral)
                    .scaleEffect(x: CGFloat(min(max(item.progress, 0), 1)), anchor: .leading)
            }
            .frame(height: height)
            .allowsHitTesting(false)
        }
    }

    private func statusBadgePill(compact: Bool) -> some View {
        let iconSize: CGFloat = compact ? 8.5 : 10
        let textSize: CGFloat = compact ? 8.5 : 10
        let spacing: CGFloat = compact ? 4.5 : 6
        return HStack(spacing: spacing) {
            if item.ratingStars > 0 {
                HStack(spacing: 1.5) {
                    Image(systemName: "star.fill")
                    Text("\(item.ratingStars)").monospacedDigit()
                }
                .foregroundStyle(PeachTheme.amber)
            }
            if item.oCount > 0 {
                HStack(spacing: 1.5) {
                    Image(systemName: "flame.fill")
                    if item.oCount > 1 {
                        Text("\(item.oCount)").monospacedDigit()
                    }
                }
                .foregroundStyle(PeachTheme.amber)
            }
            if item.liked {
                Image(systemName: "heart.fill")
                    .foregroundStyle(PeachTheme.coral)
            }
            if item.watchLater {
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(.white.opacity(0.95))
            }
            if item.feedback == "seen" {
                Image(systemName: "eye.fill")
                    .foregroundStyle(.white.opacity(0.86))
            }
            if item.feedback == "dislike" {
                Image(systemName: "hand.thumbsdown.fill")
                    .foregroundStyle(Color(red: 0.94, green: 0.44, blue: 0.48))
            }
        }
        .font(.system(size: iconSize, weight: .bold))
        .lineLimit(1)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 3.5 : 4.5)
        .background(.black.opacity(0.64), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 0.6))
        .environment(\.font, .system(size: textSize, weight: .bold))
    }
}
