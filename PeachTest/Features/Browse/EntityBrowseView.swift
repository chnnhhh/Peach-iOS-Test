import SwiftUI

private enum BrowseDimension: String, CaseIterable, Identifiable {
    case performer, studio, tag, series, creator, rating
    var id: String { rawValue }
    var label: String {
        switch self {
        case .performer: return "演员"
        case .studio: return "厂牌"
        case .tag: return "标签"
        case .series: return "系列"
        case .creator: return "创作者"
        case .rating: return "评分"
        }
    }
    var entityKind: EntityKind? { EntityKind(rawValue: rawValue) }
}

struct EntityBrowseView: View {
    private struct RatingTierSummary {
        let total: Int
        let samples: [PeachItem]
    }

    let api: PeachAPI
    @State private var dimension: BrowseDimension = .performer
    @State private var items: [PeachFacet] = []
    @State private var ratingSummaries: [Int: RatingTierSummary] = [:]
    @State private var ratingRecordVersion = -1
    @State private var query = ""
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        VStack(spacing: 10) {
            Picker("分类", selection: $dimension) {
                ForEach(BrowseDimension.allCases) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .onChange(of: dimension) { _, next in
                Task {
                    if next == .rating {
                        await loadRatingCounts()
                    } else {
                        await load()
                    }
                }
            }

            if dimension == .rating {
                ratingList
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.35))
                    TextField("搜索\(dimension.label)", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(.white)
                        .onSubmit { Task { await load() } }
                    if !query.isEmpty {
                        Button { query = ""; Task { await load() } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.3))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(PeachTheme.field, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .padding(.horizontal, 20)

                if loading {
                    Spacer()
                    ProgressView().tint(PeachTheme.coral)
                    Spacer()
                } else if let error {
                    Spacer()
                    ContentUnavailableView("无法读取索引", systemImage: "wifi.exclamationmark", description: Text(error))
                        .foregroundStyle(.white)
                    Spacer()
                } else if items.isEmpty {
                    ContentUnavailableView("暂无\(dimension.label)", systemImage: "square.grid.2x2", description: Text(query.isEmpty ? "当前媒体库没有这一类索引。" : "没有匹配的结果。"))
                        .foregroundStyle(.white)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 18) {
                            ForEach(items) { facet in
                                NavigationLink(value: EntityRoute(kind: EntityKind.canonical(facet.entityKind ?? dimension.rawValue), name: facet.key)) {
                                    VStack(spacing: 8) {
                                        EntityAvatar(api: api, kind: facet.entityKind ?? dimension.rawValue, facet: facet)
                                        Text(facet.key)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.white.opacity(0.82))
                                            .lineLimit(1)
                                        Text("\(facet.count)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.38))
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                    }
                    .refreshable { await load() }
                }
            }
        }
        .task {
            if dimension == .rating {
                if ratingRecordVersion != api.recordVersion {
                    await loadRatingCounts()
                }
            } else if loading || error != nil {
                await load()
            }
        }
    }

    private var totalRatedCount: Int {
        (1...5).reduce(0) { $0 + (ratingSummaries[$1]?.total ?? 0) }
    }

    private var averageRating: Double? {
        let total = totalRatedCount
        guard total > 0 else { return nil }
        let weighted = (1...5).reduce(0) { $0 + $1 * (ratingSummaries[$1]?.total ?? 0) }
        return Double(weighted) / Double(total)
    }

    private var ratingList: some View {
        GeometryReader { viewport in
            let wide = viewport.size.width >= 540
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ratingSummaryStrip

                    if wide {
                        HStack(spacing: 14) {
                            ratingHeroCard(star: 5, subtitle: "最高评价 · 挚爱典藏", height: 226)
                            ratingHeroCard(star: 4, subtitle: "值得回看 · 精选佳作", height: 226)
                        }
                        HStack(spacing: 14) {
                            ratingCompactCard(star: 3)
                            ratingCompactCard(star: 2)
                            ratingCompactCard(star: 1)
                        }
                    } else {
                        ratingHeroCard(star: 5, subtitle: "最高评价 · 挚爱典藏", height: 176)
                        ratingHeroCard(star: 4, subtitle: "值得回看 · 精选佳作", height: 176)
                        VStack(spacing: 10) {
                            ForEach([3, 2, 1], id: \.self) { star in
                                ratingNarrowRow(star: star)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .refreshable { await loadRatingCounts() }
        }
    }

    private var ratingSummaryStrip: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !ratingSummaries.isEmpty {
                Text("已评分 \(totalRatedCount) 部作品")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.82))
                if let averageRating {
                    Text(String(format: "· 平均 %.1f ★", averageRating))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.42))
                }
            } else {
                Text("按星级浏览")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: 8)
            Text("仅展示 5 星至 1 星")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.36))
        }
        .lineLimit(1)
        .padding(.horizontal, 2)
    }

    private func ratingHeroCard(star: Int, subtitle: String, height: CGFloat) -> some View {
        let summary = ratingSummaries[star]
        let count = summary?.total
        let samples = summary?.samples ?? []
        let isTop = star == 5
        let isEmpty = count == 0
        return NavigationLink(value: EntityRoute(kind: "rating", name: String(star))) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("\(star)")
                                .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: isTop
                                            ? [Color(red: 1.0, green: 0.90, blue: 0.72), PeachTheme.amber]
                                            : [.white, .white.opacity(0.68)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            Text("星")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white.opacity(0.62))
                        }
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.56))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if !samples.isEmpty {
                        posterStack(samples: Array(samples.prefix(2)))
                    }
                }

                Spacer(minLength: 10)

                HStack(alignment: .center) {
                    starRow(filled: star, size: 14)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Text(count.map { "\($0) 部" } ?? "—")
                            .font(.caption.weight(.bold).monospacedDigit())
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 0.8))
                    .fixedSize()
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                ratingBackdrop(sample: samples.first, opacity: 0.36)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(isTop ? PeachTheme.amber.opacity(0.36) : .white.opacity(0.11), lineWidth: 1)
            )
            .opacity(isEmpty ? 0.56 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("browse.rating.\(star)")
    }

    private func ratingCompactCard(star: Int) -> some View {
        let summary = ratingSummaries[star]
        let count = summary?.total
        let sample = summary?.samples.first
        let isEmpty = count == 0
        return NavigationLink(value: EntityRoute(kind: "rating", name: String(star))) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(star)")
                                .font(.system(size: 32, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92))
                            Text("星")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        starRow(filled: star, size: 11)
                    }
                    Spacer(minLength: 4)
                    if let sample {
                        CoverPoster(item: sample, api: api)
                            .frame(width: 46, height: 62)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(.white.opacity(0.16), lineWidth: 0.8)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                    }
                }

                Spacer(minLength: 10)

                HStack {
                    Text(count.map { "\($0) 部作品" } ?? "—")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.32))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .frame(height: 168)
            .background {
                ratingBackdrop(sample: sample, opacity: 0.24)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(PeachTheme.line, lineWidth: 1)
            )
            .opacity(isEmpty ? 0.54 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("browse.rating.\(star)")
    }

    private func ratingNarrowRow(star: Int) -> some View {
        let summary = ratingSummaries[star]
        let count = summary?.total
        let sample = summary?.samples.first
        let isEmpty = count == 0
        return NavigationLink(value: EntityRoute(kind: "rating", name: String(star))) {
            HStack(spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(star)")
                        .font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                    Text("星")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.58))
                }
                .frame(width: 44, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    starRow(filled: star, size: 12)
                    Text(count.map { "\($0) 部作品" } ?? "—")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.56))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if let sample {
                    CoverPoster(item: sample, api: api)
                        .frame(width: 40, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(.white.opacity(0.16), lineWidth: 0.8)
                        )
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.32))
            }
            .padding(.horizontal, 16)
            .frame(height: 76)
            .background {
                ratingBackdrop(sample: sample, opacity: 0.22)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(PeachTheme.line, lineWidth: 1)
            )
            .opacity(isEmpty ? 0.54 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("browse.rating.\(star)")
    }

    private func starRow(filled: Int, size: CGFloat) -> some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { idx in
                Image(systemName: idx <= filled ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(idx <= filled ? PeachTheme.amber : .white.opacity(0.18))
            }
        }
    }

    private func posterStack(samples: [PeachItem]) -> some View {
        ZStack(alignment: .topTrailing) {
            if samples.count >= 2 {
                CoverPoster(item: samples[1], api: api)
                    .frame(width: 68, height: 94)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(.white.opacity(0.18), lineWidth: 0.8)
                    )
                    .rotationEffect(.degrees(-7))
                    .offset(x: -24, y: 6)
                    .opacity(0.75)
            }
            if let front = samples.first {
                CoverPoster(item: front, api: api)
                    .frame(width: 72, height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(.white.opacity(0.24), lineWidth: 1)
                    )
                    .rotationEffect(.degrees(3))
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
            }
        }
        .frame(width: samples.count >= 2 ? 104 : 78, height: 108, alignment: .topTrailing)
    }

    private func ratingBackdrop(sample: PeachItem?, opacity: Double) -> some View {
        ZStack {
            PeachTheme.surface
            if let sample, sample.hasCover {
                let url = api.coverURL(code: sample.coverKey.isEmpty ? sample.displayNumber : sample.coverKey)
                RemoteImage(url: url, sfwRadius: 10)
                    .scaleEffect(1.18)
                    .blur(radius: 18)
                    .opacity(opacity)
            }
            LinearGradient(
                colors: [
                    PeachTheme.background.opacity(0.86),
                    PeachTheme.background.opacity(0.58),
                    PeachTheme.background.opacity(0.36)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .allowsHitTesting(false)
    }

    private func loadRatingCounts() async {
        let version = api.recordVersion
        var results: [Int: RatingTierSummary] = [:]
        await withTaskGroup(of: (Int, RatingTierSummary?).self) { group in
            for star in 1...5 {
                let filter = EntityRoute(kind: "rating", name: String(star)).filter
                group.addTask {
                    guard let page = try? await api.items(filter, offset: 0, limit: 3) else {
                        return (star, nil)
                    }
                    let total = page.total ?? page.items.count
                    return (star, RatingTierSummary(total: total, samples: page.items))
                }
            }
            for await (star, summary) in group {
                if let summary { results[star] = summary }
            }
        }
        guard !Task.isCancelled else { return }
        if !results.isEmpty {
            ratingSummaries = results
            ratingRecordVersion = version
        }
    }

    private func load() async {
        guard let requestedKind = dimension.entityKind else { return }
        let requestedDimension = dimension
        let requestedQuery = query
        loading = true
        error = nil
        do {
            let result = try await api.index(kind: requestedKind.apiKind, query: requestedQuery)
            guard !Task.isCancelled, dimension == requestedDimension, query == requestedQuery else { return }
            items = result
        } catch let failure {
            guard !Task.isCancelled, dimension == requestedDimension, query == requestedQuery else { return }
            error = failure.localizedDescription
            PeachRuntimeLogger.shared.log(
                "索引加载失败 kind=\(requestedKind.apiKind): \(failure.localizedDescription)",
                level: .error,
                category: "browse",
                source: "EntityBrowseView"
            )
        }
        loading = false
    }

}

struct EntityAvatar: View {
    let api: PeachAPI
    let kind: String
    let facet: PeachFacet

    var body: some View {
        ZStack {
            Circle().fill(PeachTheme.surface)
            if EntityKind.canonical(kind) == "studio", facet.hasLogo == true {
                RemoteImage(url: api.logoURL(studio: facet.key, version: facet.logoVersion), contentMode: .fit, sfwRadius: 5)
                    .clipShape(Circle())
            } else if let id = facet.entityID, facet.hasImage == true {
                RemoteImage(url: api.entityImageURL(kind: kind, id: id, version: facet.imageVersion), sfwRadius: 5)
                    .clipShape(Circle())
            } else {
                Text(String(facet.key.prefix(1)))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: 68, height: 68)
        .overlay(Circle().stroke(PeachTheme.line))
    }
}

struct EntityDetailView: View {
    let api: PeachAPI
    let kind: String
    let name: String
    @State private var selectedTag: String?
    @State private var entity: PeachEntity?
    @State private var items: [PeachItem] = []
    @State private var error: String?
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var favorite = false
    @State private var favoriteBusy = false
    @State private var tagVersion = 0
    @State private var recordVersion = 0
    @State private var playVersion = 0
    @State private var filteredCount = 0
    @State private var continuation: LibraryFilter?

    init(api: PeachAPI, kind: String, name: String, selectedTag: String? = nil) {
        self.api = api
        self.kind = kind
        self.name = name
        _selectedTag = State(initialValue: selectedTag)
    }

    private var isRating: Bool { EntityKind.canonical(kind) == "rating" }
    private var filtersInPlace: Bool { EntityKind.canonical(kind) == "performer" }
    private var route: EntityRoute { EntityRoute(kind: kind, name: name, tag: selectedTag) }
    private var displayName: String { isRating ? "\(name) 星" : name }
    private var title: String {
        guard !filtersInPlace, let selectedTag else { return displayName }
        return "\(displayName) · \(selectedTag)"
    }

    var body: some View {
        GeometryReader { viewport in
            let columnCount = CatalogGridLayout.columnCount(width: viewport.size.width, density: .dense)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if let entity, !entity.tags.isEmpty, filtersInPlace || (!loading && error == nil) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(entity.tags) { tag in
                                    tagChip(tag)
                                }
                            }
                        }
                    }
                    if loading {
                        ProgressView().tint(PeachTheme.coral).frame(maxWidth: .infinity).padding(.top, 40)
                    } else if let error {
                        Text(error).font(.footnote).foregroundStyle(PeachTheme.coral)
                    } else if items.isEmpty {
                        Text(selectedTag != nil ? "没有符合此标签的作品" : "暂无作品")
                            .font(.footnote).foregroundStyle(.white.opacity(0.6))
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount), spacing: 18) {
                            ForEach(items) { item in
                                NavigationLink {
                                    ItemDetailView(item: item, api: api, tagScope: route,
                                                   source: items, continuation: continuation)
                                } label: {
                                    PeachCard(item: item, api: api)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if hasMore {
                            Button {
                                Task { await loadMore() }
                            } label: {
                                HStack(spacing: 8) {
                                    if loadingMore { ProgressView().tint(PeachTheme.coral) }
                                    Text(loadingMore ? "加载中…" : "加载更多")
                                        .font(.subheadline.weight(.medium))
                                }
                                .foregroundStyle(PeachTheme.coral)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(PeachTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(loadingMore)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .refreshable { await load() }
        }
        .background(PeachTheme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(title)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .task(id: selectedTag) {
            if loading || error != nil {
                syncVersions()
                await load()
            } else if recordVersion != api.recordVersion || playVersion != api.playVersion {
                syncVersions()
                await load()
            } else if tagVersion != api.tagVersion {
                filteredCount -= api.reconcileTags(&items, since: &tagVersion, filter: route.filter.tag)
                if items.isEmpty && filteredCount > 0 { await load() }
                else if !isRating, let fresh = try? await api.entity(kind: kind, name: name) { entity = fresh }
            }
        }
    }

    private func syncVersions() {
        tagVersion = api.tagVersion
        recordVersion = api.recordVersion
        playVersion = api.playVersion
    }

    @ViewBuilder
    private func tagChip(_ tag: PeachFacet) -> some View {
        let selected = selectedTag == tag.key
        if filtersInPlace {
            Button {
                loading = true
                error = nil
                selectedTag = selectedTag == tag.key ? nil : tag.key
            } label: {
                Text("\(tag.key) \(tag.count)")
                    .font(.footnote.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? PeachTheme.onCoral : .white.opacity(0.7))
                    .padding(.horizontal, 13).frame(height: 30)
                    .background(selected ? PeachTheme.coral : PeachTheme.surface, in: Capsule())
                    .overlay(Capsule().stroke(selected ? Color.clear : PeachTheme.line))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            NavigationLink(value: route.selectingTag(tag.key)) {
                Text("\(tag.key) \(tag.count)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(selected ? PeachTheme.coral : .white.opacity(0.7))
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(PeachTheme.surface, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(isRating ? PeachTheme.amber.opacity(0.14) : PeachTheme.surface)
                if isRating {
                    Image(systemName: "star.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(PeachTheme.amber)
                } else if let entity, entity.hasImage {
                    RemoteImage(url: api.entityImageURL(kind: kind, id: entity.id, version: entity.imageVersion), sfwRadius: 5)
                        .clipShape(Circle())
                } else {
                    Text(String(name.prefix(1))).font(.largeTitle.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(width: 72, height: 72)
            .overlay(Circle().stroke(isRating ? PeachTheme.amber.opacity(0.32) : .clear, lineWidth: 1))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(.white)
                if isRating, let stars = Int(name), (1...5).contains(stars) {
                    HStack(spacing: 3) {
                        ForEach(1...5, id: \.self) { idx in
                            Image(systemName: idx <= stars ? "star.fill" : "star")
                                .font(.caption)
                                .foregroundStyle(idx <= stars ? PeachTheme.amber : .white.opacity(0.22))
                        }
                    }
                }
                if !filtersInPlace || selectedTag == nil || (!loading && error == nil) {
                    let count = isRating ? filteredCount : (selectedTag == nil ? (entity?.assetCount ?? filteredCount) : filteredCount)
                    Text("\(count) 部作品")
                        .font(.caption).foregroundStyle(.white.opacity(0.42))
                }
                if let aliases = entity?.aliases, !aliases.isEmpty {
                    Text(aliases.prefix(2).joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.white.opacity(0.3)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if !isRating {
                Button {
                    Task { await toggleFavorite() }
                } label: {
                    Image(systemName: favorite ? "star.fill" : "star")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(favorite ? PeachTheme.amber : .white.opacity(0.55))
                        .frame(width: 40, height: 40)
                        .background(PeachTheme.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(favoriteBusy || entity == nil)
                .accessibilityLabel(favorite ? "取消关注" : "关注")
            }
        }
        .padding(.top, 8)
    }

    private func toggleFavorite() async {
        guard let entity else { return }
        favoriteBusy = true
        defer { favoriteBusy = false }
        do {
            let shortcuts = try await api.setFavorite(entityID: entity.id, on: !favorite)
            favorite = shortcuts.favorites.contains { $0.entityID == entity.id }
        } catch let failure {
            self.error = failure.localizedDescription
            PeachRuntimeLogger.shared.log(
                "实体收藏切换失败: \(failure.localizedDescription)",
                level: .error,
                category: "browse",
                source: "EntityDetailView"
            )
        }
    }

    private func load() async {
        let requestedRoute = route
        loading = true
        error = nil
        do {
            let page: PeachPage
            if isRating {
                page = try await api.items(requestedRoute.filter, offset: 0, limit: 60)
                guard !Task.isCancelled, route == requestedRoute else { return }
            } else if !filtersInPlace || entity == nil {
                let loaded = try await api.entity(kind: kind, name: name)
                page = try await api.items(requestedRoute.filter, offset: 0, limit: 60)
                let shortcuts = try? await api.libraryShortcuts()
                guard !Task.isCancelled, route == requestedRoute else { return }
                entity = loaded
                favorite = shortcuts?.favorites.contains { $0.entityID == loaded.id } ?? false
            } else {
                page = try await api.items(requestedRoute.filter, offset: 0, limit: 60)
                guard !Task.isCancelled, route == requestedRoute else { return }
            }
            items = page.items
            filteredCount = page.total ?? page.items.count
            let more = page.hasMore ?? page.total.map { page.items.count < $0 } ?? (page.items.count == 60)
            hasMore = more
            continuation = more ? requestedRoute.filter : nil
            syncVersions()
        } catch let failure {
            guard !Task.isCancelled, route == requestedRoute else { return }
            error = failure.localizedDescription
            PeachRuntimeLogger.shared.log(
                "实体详情加载失败 kind=\(kind) name=\(name): \(failure.localizedDescription)",
                level: .error,
                category: "browse",
                source: "EntityDetailView"
            )
        }
        loading = false
    }

    private func loadMore() async {
        guard !loadingMore, hasMore else { return }
        let requestedRoute = route
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await api.items(requestedRoute.filter, offset: items.count, limit: 60)
            guard !Task.isCancelled, route == requestedRoute else { return }
            let known = Set(items.map(\.id))
            let added = page.items.filter { !known.contains($0.id) }
            items.append(contentsOf: added)
            filteredCount = page.total ?? items.count
            let more = !added.isEmpty && (page.hasMore ?? page.total.map { items.count < $0 } ?? (page.items.count == 60))
            hasMore = more
            continuation = more ? requestedRoute.filter : nil
        } catch let failure {
            guard !Task.isCancelled, route == requestedRoute else { return }
            error = failure.localizedDescription
        }
    }
}
