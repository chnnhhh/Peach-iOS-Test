import SwiftUI

struct ItemDetailView: View {
    let item: PeachItem
    let api: PeachAPI
    let tagScope: EntityRoute?
    let activeTags: Set<String>
    @State private var editing: PeachItem?
    @EnvironmentObject private var preferences: Preferences
    @StateObject private var model: ItemDetailModel
    let source: [PeachItem]
    let continuation: LibraryFilter?
    @State private var playback: PlayerPresentation?
    @State private var toast: String?
    @State private var undoAction: SingleUseAction?
    @State private var toastID = UUID()
    @State private var busy = false

    init(item: PeachItem, api: PeachAPI, tagScope: EntityRoute? = nil, activeTags: Set<String> = [],
         source: [PeachItem] = [], continuation: LibraryFilter? = nil) {
        self.item = item
        self.api = api
        self.source = source
        self.continuation = continuation
        self.tagScope = tagScope
        self.activeTags = tagScope?.filter.advanced.tags ?? activeTags
        _model = StateObject(wrappedValue: ItemDetailModel(api: api, item: item))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { viewport in
                let trailingSafe = viewport.safeAreaInsets.trailing
                let topSafe = viewport.safeAreaInsets.top
                let fullWidth = viewport.size.width + trailingSafe
                let wide = fullWidth >= 640
                let occlusionRight = duoOcclusionRegions(in: viewport)
                    .filter { $0.paddedFrame.width > 0 && $0.paddedFrame.maxX >= fullWidth - 12 }
                    .map { fullWidth - $0.paddedFrame.minX }
                    .max() ?? 0
                let rightClearance = max(trailingSafe, occlusionRight)
                let leadingInset: CGFloat = wide ? 26 : 20
                let trailingInset: CGFloat = rightClearance > 0 ? rightClearance + 18 : leadingInset
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        // Keep overview + metadata in an eager VStack so PreviewFilmstrip prefetches on entry.
                        VStack(alignment: .leading, spacing: 20) {
                            overview(
                                width: fullWidth,
                                topInset: topSafe,
                                leadingInset: leadingInset,
                                trailingInset: trailingInset,
                                wide: wide
                            )
                            metadata(
                                includeTags: !wide,
                                leadingInset: leadingInset,
                                trailingInset: trailingInset
                            )
                        }
                        SimilarWorks(item: current, api: api) { entries in
                            playback = .regular(item: current, api: api, queue: .mix(start: current, entries: entries))
                        }
                        .padding(.leading, leadingInset)
                        .padding(.trailing, trailingInset)
                    }
                    .frame(width: fullWidth, alignment: .leading)
                    .padding(.bottom, 110)
                }
                .ignoresSafeArea(.container, edges: [.top, .trailing])
            }
            .background(PeachTheme.background.ignoresSafeArea())

            if let toast {
                ToastBar(message: toast, undo: undoAction)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("")
        .toolbarBackground(.automatic, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .task { await model.load() }
        .sheet(item: $editing) { original in
            TagEditor(api: api, original: original) { selected in
                let saved = try await api.saveTags(item: original, selected: selected)
                model.accept(saved)
                editing = nil
                showToast("标签已更新", undo: nil)
                return saved.tags
            } reload: {
                editing = nil
                await model.refresh()
                showToast("作品已变化，请重新编辑", undo: nil)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        }
        .fullScreenCover(item: $playback) { session in
            PlayerView(session: session)
                .tint(PeachTheme.coral)
        }
    }

    private var current: PeachItem { model.item ?? item }

    private var coverURL: URL? {
        guard current.hasCover else { return nil }
        return api.coverURL(code: current.coverKey.isEmpty ? current.displayNumber : current.coverKey)
    }

    // MARK: - Overview (Cinematic Hero)

    @ViewBuilder
    private func overview(
        width: CGFloat,
        topInset: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        wide: Bool
    ) -> some View {
        if wide {
            wideHero(width: width, topInset: topInset, leadingInset: leadingInset, trailingInset: trailingInset)
        } else {
            narrowHero(width: width, topInset: topInset, leadingInset: leadingInset, trailingInset: trailingInset)
        }
    }

    private func wideHero(
        width: CGFloat,
        topInset: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat
    ) -> some View {
        let heroTopBreath = max(topInset + 128, min(width * 0.24, 210))
        let contentWidth = max(320, width - leadingInset - trailingInset)
        let leftColumnWidth = min(max(contentWidth * 0.33, 268), 312)
        return ZStack(alignment: .bottom) {
            HStack(alignment: .bottom, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    codeAndStudioRow(includeDate: false)
                    playButton
                    glassActionRow
                }
                .frame(width: leftColumnWidth)

                VStack(alignment: .leading, spacing: 10) {
                    titleBlock(size: 25)
                    widePrimaryMetaLine
                    specsMetaLine(includeProgress: false)
                    inlineTagRow
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 2)
            }
            .padding(.leading, leadingInset)
            .padding(.trailing, trailingInset)
            .padding(.top, heroTopBreath)
            .padding(.bottom, 22)
        }
        .frame(width: width)
        .background {
            wideBackdrop
        }
        .clipped()
    }

    private var wideBackdrop: some View {
        ZStack {
            RemoteImage(url: coverURL, sfwRadius: 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Vertical cinema dissolve: keeps upper backdrop clear, fades bottom smoothly into background.
            LinearGradient(
                stops: [
                    .init(color: PeachTheme.background.opacity(0.32), location: 0.0),
                    .init(color: PeachTheme.background.opacity(0.06), location: 0.24),
                    .init(color: PeachTheme.background.opacity(0.58), location: 0.62),
                    .init(color: PeachTheme.background.opacity(0.94), location: 0.88),
                    .init(color: PeachTheme.background, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            // Subtle horizontal left scrim for crisp contrast behind the play controls.
            LinearGradient(
                stops: [
                    .init(color: PeachTheme.background.opacity(0.76), location: 0.0),
                    .init(color: PeachTheme.background.opacity(0.36), location: 0.44),
                    .init(color: .clear, location: 0.78)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .allowsHitTesting(false)
    }

    private func narrowHero(
        width: CGFloat,
        topInset: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat
    ) -> some View {
        let backdropHeight = max(255, width * 9 / 16 + topInset * 0.55)
        return VStack(alignment: .leading, spacing: 0) {
            ZStack {
                RemoteImage(url: coverURL, sfwRadius: 10)
                    .frame(width: width, height: backdropHeight)
                LinearGradient(
                    stops: [
                        .init(color: PeachTheme.background.opacity(0.42), location: 0.0),
                        .init(color: .clear, location: 0.30),
                        .init(color: PeachTheme.background.opacity(0.68), location: 0.72),
                        .init(color: PeachTheme.background, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .frame(width: width, height: backdropHeight)
            .clipped()

            VStack(alignment: .leading, spacing: 14) {
                codeAndStudioRow(includeDate: true)
                titleBlock(size: 22)
                specsMetaLine(includeProgress: true)
                ratingStars(starSize: 19)
                playButton
                glassActionRow
            }
            .padding(.leading, leadingInset)
            .padding(.trailing, trailingInset)
            .padding(.top, -42)
        }
    }

    // MARK: - Hero Subcomponents

    private func codeAndStudioRow(includeDate: Bool) -> some View {
        HStack(spacing: 8) {
            if !current.displayNumber.isEmpty {
                Text(current.displayNumber)
                    .font(.caption.weight(.bold).monospaced())
                    .foregroundStyle(PeachTheme.onCoral)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(PeachTheme.coral, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            if let studio = current.studio, !studio.isEmpty {
                Text(studio)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)
            }
            if includeDate, let date = current.releaseDate, !date.isEmpty {
                if current.studio?.isEmpty == false || !current.displayNumber.isEmpty {
                    metaDivider
                }
                Text(date)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.66))
                    .lineLimit(1)
            }
        }
    }

    private func titleBlock(size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(current.title)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 10, y: 2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("detail.title")
            if let original = current.originalTitle, !original.isEmpty, original != current.title {
                Text(original)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.56))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var widePrimaryMetaLine: some View {
        HStack(spacing: 9) {
            ratingStars(starSize: 15)
            if let date = current.releaseDate, !date.isEmpty {
                metaDivider
                Text(date)
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.84))
            }
            if current.progress > 0 {
                metaDivider
                Text("已观看 \(Int(current.progress * 100))%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
        .lineLimit(1)
    }

    private func specsMetaLine(includeProgress: Bool) -> some View {
        HStack(spacing: 8) {
            Text(current.durationText)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.white.opacity(0.68))
            if let size = current.sizeText, !size.isEmpty {
                metaDivider
                Text(size)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))
            }
            if let resolution = current.resolution, !resolution.isEmpty {
                metaDivider
                Text(resolution)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(.white.opacity(0.34), lineWidth: 1)
                    )
            }
            if includeProgress, current.progress > 0 {
                metaDivider
                Text("已观看 \(Int(current.progress * 100))%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))
            }
        }
        .lineLimit(1)
    }

    private var metaDivider: some View {
        Text("|")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.24))
    }

    private func ratingStars(starSize: CGFloat) -> some View {
        HStack(spacing: 5) {
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        Task {
                            do {
                                let value = try await model.rate(star: star)
                                if value == 0 { showToast("已取消评分", undo: nil) }
                            } catch let failure {
                                showToast(failure.localizedDescription, undo: nil)
                            }
                        }
                    } label: {
                        Image(systemName: star <= current.ratingStars ? "star.fill" : "star")
                            .font(.system(size: starSize))
                            .foregroundStyle(star <= current.ratingStars ? PeachTheme.amber : .white.opacity(0.28))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .accessibilityLabel(star == current.ratingStars ? "取消评分" : "评为 \(star) 星")
                }
            }
            Text(current.ratingStars > 0 ? "\(current.ratingStars) 星" : "未评分")
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(current.ratingStars > 0 ? 0.86 : 0.45))
                .lineLimit(1)
        }
    }

    private var playButton: some View {
        let resume = current.resumeTime > 5
        let fraction = min(max(current.progress, 0), 1)
        let hasProgress = fraction > 0.005
        return Button {
            let queue = PlaybackQueue(start: current, source: source, continuation: continuation)
            playback = .regular(item: current, api: api, queue: queue)
        } label: {
            ZStack(alignment: .leading) {
                if hasProgress {
                    Capsule().fill(PeachTheme.coralSoft)
                    GeometryReader { geo in
                        PeachTheme.coralDeep
                            .frame(width: max(0, geo.size.width * fraction))
                    }
                    .allowsHitTesting(false)
                } else {
                    Capsule().fill(PeachTheme.coral)
                }

                LinearGradient(
                    colors: [.white.opacity(0.18), .clear],
                    startPoint: .top,
                    endPoint: .center
                )
                .allowsHitTesting(false)

                HStack(spacing: 8) {
                    if !resume && current.playCount == 0 {
                        Spacer(minLength: 0)
                    }
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                    if resume {
                        Text("继续播放 \(MediaClock.text(current.resumeTime))")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    } else {
                        Text("播放")
                            .font(.headline)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if current.playCount > 0 {
                        Text("已播 \(current.playCount) 次")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(PeachTheme.onCoral.opacity(0.82))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(PeachTheme.onCoral.opacity(0.12), in: Capsule())
                            .fixedSize()
                    }
                }
                .foregroundStyle(PeachTheme.onCoral)
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(.white.opacity(0.24), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(resume ? "继续播放 \(MediaClock.text(current.resumeTime))" : "播放")
        .accessibilityIdentifier("detail.play")
    }

    private var glassActionRow: some View {
        HStack(spacing: 8) {
            glassActionButton(
                label: current.watchLater ? "取消稍后看" : "稍后看",
                icon: current.watchLater ? "bookmark.fill" : "bookmark",
                active: current.watchLater,
                tint: PeachTheme.coral
            ) { await toggleLater() }

            glassActionButton(
                label: current.liked ? "取消喜欢" : "喜欢",
                icon: current.liked ? "heart.fill" : "heart",
                active: current.liked,
                tint: PeachTheme.coral
            ) { await toggleLiked() }

            glassActionButton(
                label: current.feedback == "seen" ? "取消看过" : "看过",
                icon: current.feedback == "seen" ? "eye.fill" : "eye",
                active: current.feedback == "seen",
                tint: PeachTheme.coral
            ) { await toggleFeedback("seen") }

            glassActionButton(
                label: current.feedback == "dislike" ? "取消不合口味" : "不合口味",
                icon: current.feedback == "dislike" ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                active: current.feedback == "dislike",
                tint: PeachTheme.coral
            ) { await toggleFeedback("dislike") }

            climaxGlassButton
        }
    }

    private func glassActionButton(
        label: String,
        icon: String,
        active: Bool,
        tint: Color,
        action: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(active ? tint : .white.opacity(0.84))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    active ? tint.opacity(0.20) : Color.white.opacity(0.11),
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(active ? tint.opacity(0.48) : Color.white.opacity(0.16), lineWidth: 1)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel(label)
    }

    private var climaxGlassButton: some View {
        let recorded = current.oCount > 0
        return Button {
            Task { await recordClimax() }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: recorded ? "flame.fill" : "flame")
                    .font(.system(size: 15, weight: .semibold))
                if recorded {
                    Text("\(current.oCount)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                }
            }
            .foregroundStyle(recorded ? PeachTheme.amber : .white.opacity(0.84))
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                recorded ? PeachTheme.amber.opacity(0.18) : Color.white.opacity(0.11),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(recorded ? PeachTheme.amber.opacity(0.44) : Color.white.opacity(0.16), lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel(recorded ? "记一次高潮，当前 \(current.oCount) 次" : "记一次高潮")
        .accessibilityIdentifier("detail.climax")
    }

    // MARK: - Performers, Tags, Filmstrip, File

    private struct PerformerItem: Identifiable {
        let name: String
        let ref: PeachEntityRef?
        var id: String { ref.map { "\($0.id)-\(name)" } ?? name }
    }

    private var performerItems: [PerformerItem] {
        var refsByName: [String: PeachEntityRef] = [:]
        var refsByLower: [String: PeachEntityRef] = [:]
        for ref in current.performerRefs {
            if refsByName[ref.name] == nil { refsByName[ref.name] = ref }
            let lower = ref.name.lowercased()
            if refsByLower[lower] == nil { refsByLower[lower] = ref }
        }
        if !current.performers.isEmpty {
            return current.performers.map { name in
                PerformerItem(name: name, ref: refsByName[name] ?? refsByLower[name.lowercased()])
            }
        }
        return current.performerRefs.map { ref in
            PerformerItem(name: ref.name, ref: ref)
        }
    }

    private func metadata(includeTags: Bool, leadingInset: CGFloat, trailingInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if !performerItems.isEmpty {
                section("演员") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(performerItems) { performer in
                                NavigationLink(value: EntityRoute(kind: "performer", name: performer.name)) {
                                    performerBadge(performer)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if includeTags {
                inlineTagRow
            }

            PreviewFilmstrip(api: api, item: current, playbackPresented: playback != nil)

            section("文件") {
                Text(current.name)
                    .font(.caption.monospaced())
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(2)
            }

            if case .failed(let message) = model.state {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(PeachTheme.coral)
            }
        }
        .padding(.leading, leadingInset)
        .padding(.trailing, trailingInset)
    }

    private func performerBadge(_ performer: PerformerItem) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(PeachTheme.surface)
                if let ref = performer.ref, ref.hasImage == true {
                    RemoteImage(
                        url: api.entityImageURL(kind: "performer", id: ref.id, version: ref.imageVersion),
                        sfwRadius: 5
                    )
                    .clipShape(Circle())
                } else {
                    Text(String(performer.name.prefix(1)))
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(width: 54, height: 54)
            .overlay(Circle().stroke(.white.opacity(0.14), lineWidth: 1))

            Text(performer.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.84))
                .lineLimit(1)
                .frame(maxWidth: 76)
        }
    }

    private var inlineTagRow: some View {
        let pinned = current.tags.filter { activeTags.contains($0) } + current.tags.filter { !activeTags.contains($0) }
        return FlowLayout(spacing: 7) {
            ForEach(pinned, id: \.self) { value in
                let isFiltered = activeTags.contains(value)
                NavigationLink(value: tagScope?.selectingTag(value) ?? EntityRoute(kind: "tag", name: value)) {
                    HStack(spacing: 4) {
                        if isFiltered {
                            Image(systemName: "line.3.horizontal.decrease").font(.system(size: 9))
                        }
                        Text(value).lineLimit(1)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .overlay(Capsule().stroke(isFiltered ? PeachTheme.coral : Color.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        Task { await changeTag(value, original: current, remove: true) }
                    } label: { Label("从本片移除「\(value)」", systemImage: "minus.circle") }
                    .disabled(busy || current.mutationRevision == nil)
                }
            }

            Button { editing = current } label: {
                Label(pinned.isEmpty ? "添加标签" : "编辑", systemImage: "pencil")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PeachTheme.coral)
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .background(PeachTheme.coral.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(PeachTheme.coral.opacity(0.32), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(busy || current.mutationRevision == nil)
            .accessibilityIdentifier("detail.editTags")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.5))
                .tracking(0.6)
            content()
        }
    }

    // MARK: - Actions

    private func changeTag(_ value: String, original: PeachItem, remove: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let selected = remove ? original.tags.filter { $0 != value } : original.tags + [value]
            let saved = try await api.saveTags(item: original, selected: selected)
            model.accept(saved)
            if remove {
                showToast("已移除「\(value)」", undo: {
                    Task { await changeTag(value, original: saved, remove: false) }
                })
            } else { showToast("已撤销", undo: nil) }
        } catch {
            await model.refresh()
            showToast((error as? PeachAPIError)?.status == 409 ? "作品已变化，请重试" : error.localizedDescription, undo: nil)
        }
    }

    private func toggleLater() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let on = try await api.toggleWatchLater(id: current.id)
            await model.refresh()
            let assetID = current.id
            showToast(on ? "已加入稍后看" : "已移出稍后看", undo: {
                Task { await undoWrite(assetID: assetID, climax: false) }
            })
        } catch let failure {
            showToast(failure.localizedDescription, undo: nil)
        }
    }

    private func toggleLiked() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let target = !current.liked
        do {
            try await api.setLiked(id: current.id, liked: target)
            await model.refresh()
            showToast(target ? "已标记喜欢" : "已取消喜欢", undo: nil)
        } catch let failure {
            showToast(failure.localizedDescription, undo: nil)
        }
    }

    private func toggleFeedback(_ kind: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await api.feedback(id: current.id, kind: kind)
            await model.refresh()
            let label = kind == "seen" ? "看过" : "不合口味"
            showToast(result.feedback == kind ? "已标记\(label)" : "已取消\(label)", undo: nil)
        } catch let failure {
            showToast(failure.localizedDescription, undo: nil)
        }
    }

    private func recordClimax() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await api.feedback(id: current.id, kind: "o")
            await model.refresh()
            let assetID = current.id
            showToast("已记一次高潮 · \(result.oCount ?? current.oCount)", undo: {
                Task { await undoWrite(assetID: assetID, climax: true) }
            })
        } catch let failure {
            showToast(failure.localizedDescription, undo: nil)
        }
    }

    private func undoWrite(assetID: Int, climax: Bool) async {
        busy = true
        defer { busy = false }
        do {
            if climax { _ = try await api.feedback(id: assetID, kind: "o-undo") }
            else { _ = try await api.toggleWatchLater(id: assetID) }
            await model.refresh()
            showToast("已撤销", undo: nil)
        } catch let failure {
            await model.refresh()
            showToast("撤销结果未确认：\(failure.localizedDescription)", undo: nil)
        }
    }

    private func showToast(_ message: String, undo: (() -> Void)?) {
        let identifier = UUID()
        toastID = identifier
        withAnimation(.easeOut(duration: 0.2)) {
            toast = message
            undoAction = undo.map { SingleUseAction($0) }
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toastID == identifier {
                withAnimation(.easeIn(duration: 0.2)) {
                    toast = nil
                    undoAction = nil
                }
            }
        }
    }
}

struct ToastBar: View {
    let message: String
    var undo: SingleUseAction?
    @State private var consumed = false

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer(minLength: 0)
            if let undo {
                Button("撤销") {
                    guard let action = undo.take() else { return }
                    consumed = true
                    action()
                }
                    .disabled(consumed)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(PeachTheme.coral)
            }
        }
        .onChange(of: undo?.id) { _, _ in consumed = false }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(PeachTheme.line))
    }
}
