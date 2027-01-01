import SwiftUI

enum RootTab: String, CaseIterable, Identifiable {
    case home = "首页"
    case library = "馆藏"
    case browse = "索引"
    case account = "我的"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "rectangle.stack.fill"
        case .browse: return "square.grid.2x2.fill"
        case .account: return "person.crop.circle.fill"
        }
    }
}

struct LibraryRootView: View {
    let api: PeachAPI
    @ObservedObject var session: PeachSession
    @EnvironmentObject private var preferences: Preferences
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @StateObject private var model = LibraryModel()
    @State private var serverVersion: PeachVersion?
    @State private var checkedVersion = false
    @State private var homePlayback: HomePlayback?
    @State private var refreshHighlights = 0
    @State private var mixSeedIndex = 0
    @State private var libraries: [PeachLibrary] = []
    @State private var showFilter = false
    @State private var searchText = ""
    @State private var tab: RootTab = .home
    @State private var showImmersive = false
    @State private var showWall = false
    @State private var path = NavigationPath()
    @State private var history: [String] = []
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var playbackSessions = PlaybackSessions.shared
    @State private var previewID: Int?
    @State private var previewBounds: [Int: CGRect] = [:]
    @State private var previewViewport = CGSize.zero

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geometry in
                let rail = navigationRail(in: geometry)
                let railWidth = rail?.width ?? 0
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 0) {
                        header
                            .padding(.trailing, railWidth)
                        switch tab {
                        case .home:
                            homeContent(trailingRailWidth: railWidth)
                        case .library:
                            Group {
                                filterBar
                                searchBar
                                content
                            }
                            .padding(.trailing, railWidth)
                        case .browse:
                            EntityBrowseView(api: api)
                                .padding(.trailing, railWidth)
                        case .account:
                            AccountHubView(api: api, session: session, libraryCount: libraries.count, version: serverVersion)
                                .padding(.trailing, railWidth)
                        }
                        if rail == nil { bottomBar }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    if let rail {
                        sideBar
                            .offset(x: -RightBackButtonLayout.bezelFlushOpticalInset)
                            .frame(width: rail.width)
                            .padding(.top, rail.centerY - NavigationRailLayout.height / 2)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .ignoresSafeArea(.container, edges: rail == nil ? .bottom : .trailing)
            }
            .background(PeachTheme.background.ignoresSafeArea())
            .navigationBarHidden(true)
            .toolbar(.hidden, for: .navigationBar)
            .task(id: tab) {
                guard serverVersion == nil else { return }
                let version = await api.serverVersion()
                guard !Task.isCancelled else { return }
                serverVersion = version
                api.supportsPlaybackMemory = version?.supportsPlayerHistory == true
                checkedVersion = true
            }
            .task {
                if !libraries.isEmpty { await model.reconcileChanges(); return }
                model.attach(api)
                await loadLibraries()
                history = (try? await api.searchHistory()) ?? []
            }
            .sheet(isPresented: $showFilter) {
                FilterSheet(api: api, version: serverVersion, libraries: libraries, model: model)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .navigationDestination(for: EntityRoute.self) { route in
                EntityDetailView(api: api, kind: route.kind, name: route.name, selectedTag: route.tag)
            }
            .navigationDestination(for: AccountRoute.self) { route in
                switch route {
                case .stats: StatsView(api: api)
                case .tasks: TaskCenterView(api: api)
                case .management: ManagementView(api: api, version: serverVersion)
                case .savedFilters:
                    SavedFiltersView(api: api, version: serverVersion, libraries: libraries) { filter in
                        path = NavigationPath()
                        tab = .library
                        Task { await model.applySheet(filter) }
                    }
                case .personalList(let state): PersonalListView(api: api, state: state)
                case .playlists: PlaylistsView(api: api)
                case .logs: AppLogsView()
                case .playbackGestures: PlaybackGesturesView()
                case .accentColor: AccentColorPickerView()
                }
            }
            .navigationDestination(for: PeachItem.self) { item in
                ItemDetailView(item: item, api: api, activeTags: tab == .library ? model.filter.advanced.tags : [],
                               source: tab == .library ? model.items : [],
                               continuation: tab == .library && model.hasMore ? model.filter : nil)
            }
            .fullScreenCover(item: $homePlayback, onDismiss: refreshAfterPlayback) { playback in
                HomePlayerView(api: api, queue: playback.queue, startItem: playback.startItem)
                    .preferredColorScheme(.dark)
            }
            .fullScreenCover(isPresented: $showImmersive, onDismiss: refreshAfterPlayback) {
                ImmersiveView(api: api, filter: model.filter, startID: nil)
            }
            .fullScreenCover(isPresented: $showWall, onDismiss: refreshAfterPlayback) {
                VideoWallView(api: api, filter: model.filter)
            }
        }
        .tint(PeachTheme.coral)
        .onChange(of: path.count) { _, _ in validateActivePreview() }
        .onChange(of: tab) { _, _ in validateActivePreview() }
        .onChange(of: showWall) { _, _ in validateActivePreview() }
        .onChange(of: showImmersive) { _, _ in validateActivePreview() }
        .onChange(of: showFilter) { _, _ in validateActivePreview() }
        .onChange(of: preferences.sfw) { validateActivePreview() }
        .onChange(of: preferences.density) { _, _ in validateActivePreview() }
        .onChange(of: model.filter) { _, _ in stopPreview() }
        .onChange(of: model.filter.query) { _, value in searchText = value }
        .onChange(of: playbackSessions.retained?.id) { _, _ in validateActivePreview() }
        .onChange(of: scenePhase) { old, current in
            validateActivePreview()
            if old != .active && current == .active && path.isEmpty && homePlayback == nil {
                refreshHighlights += 1
            }
        }
        .onDisappear { stopPreview() }
    }

    private func refreshAfterPlayback() {
        refreshHighlights += 1
        Task { await model.reconcileChanges() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            PeachMark(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.rawValue)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
            }
            Spacer()
            if tab == .home {
                Button { preferences.sfw.toggle() } label: {
                    Image(systemName: preferences.sfw ? "eye.slash.fill" : "eye")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(preferences.sfw ? PeachTheme.coral : .white.opacity(0.8))
                        .frame(width: 38, height: 38)
                        .background(preferences.sfw ? PeachTheme.coral.opacity(0.14) : PeachTheme.field,
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("SFW 模式")
                .accessibilityValue(preferences.sfw ? "已开启" : "已关闭")
                .accessibilityIdentifier("home.sfw")
            } else if tab == .library {
                Button { showImmersive = true } label: {
                    Image(systemName: "play.rectangle.on.rectangle")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 34, height: 38)
                }
                .accessibilityLabel("进入沉浸模式")
                Button { showWall = true } label: {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 34, height: 38)
                }
                .accessibilityLabel("进入播放墙")
                Button {
                    stopPreview()
                    preferences.density = preferences.density == .big ? .dense : .big
                } label: {
                    Image(systemName: preferences.density == .big ? "rectangle.split.2x1" : "square.grid.3x3")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 34, height: 38)
                }
                .accessibilityLabel(preferences.density == .big ? "切换为四列小图" : "切换为两列大图")
                Button { showFilter = true } label: {
                    Image(systemName: model.filter.hasActiveFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 19))
                        .foregroundStyle(model.filter.hasActiveFilter ? PeachTheme.coral : .white.opacity(0.75))
                        .frame(width: 32, height: 38)
                }
                .accessibilityLabel("筛选")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    NavigationLink(value: AccountRoute.savedFilters) {
                        Image(systemName: "bookmark.fill")
                            .font(.footnote).foregroundStyle(PeachTheme.coral)
                            .frame(width: 36, height: 32).background(PeachTheme.surface, in: Capsule())
                    }
                    .accessibilityLabel("已保存的筛选")
                    .accessibilityIdentifier("library.savedFilters")
                    activeFilters
                    ForEach(CatalogState.available(on: serverVersion)) { state in
                        chip(state.label, selected: model.filter.state == state) {
                            Task { await model.setState(state) }
                        }
                    }
                    if libraries.count > 1 || (!libraries.isEmpty && model.selectedLibraryID.isEmpty) {
                        chip("全部媒体库", selected: model.selectedLibraryID.isEmpty) {
                            Task { await model.select(libraryID: "") }
                        }
                        ForEach(libraries) { library in
                            chip(library.name, selected: model.selectedLibraryID == library.id) {
                                Task { await model.select(libraryID: library.id) }
                            }
                        }
                    }
                    Menu {
                        ForEach(CatalogSort.allCases) { sort in
                            Button {
                                Task { await model.setSort(sort) }
                            } label: {
                                HStack {
                                    Text(sort.label)
                                    if model.filter.sort == sort { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.arrow.down")
                            Text(sortLabel)
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(PeachTheme.surface, in: Capsule())
                    }
                }.padding(.leading, 20).padding(.trailing, 4)
            }
            Button { stopPreview(); Task { await model.shuffle() } } label: {
                Label("换一批", systemImage: "shuffle")
                    .font(.footnote.weight(.medium)).foregroundStyle(PeachTheme.coral)
                    .padding(.horizontal, 10).frame(height: 36)
                    .background(PeachTheme.coral.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain).fixedSize().frame(minHeight: 44).padding(.trailing, 16)
        }.padding(.bottom, 8)
    }

    @ViewBuilder
    private var activeFilters: some View {
        if let performer = model.filter.performer {
            activeChip("演员 · \(performer)") { Task { await model.apply { $0.performer = nil } } }
        }
        if let studio = model.filter.studio {
            activeChip("厂牌 · \(studio)") { Task { await model.apply { $0.studio = nil } } }
        }
        let advanced = model.filter.advanced
        if !model.filter.javOnly {
            activeChip("含非 JAV") { Task { await model.apply { $0.javOnly = true } } }
        }
        if advanced.activeCount > 0 {
            let label = advanced.activeCount == 1 && model.filter.tag != nil
                ? "标签 · " + (model.filter.tag ?? "") : "高级筛选 · \(advanced.activeCount)"
            activeChip(label) { Task { await model.apply { $0.advanced = CatalogFilters() } } }
        }
        if let series = model.filter.series {
            activeChip("系列 · \(series)") { Task { await model.apply { $0.series = nil } } }
        }
    }

    private var searchBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.35))
                    TextField("搜索片名、番号、演员、标签", text: $searchText)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(.white)
                        .onSubmit { applySearch() }
                        .accessibilityIdentifier("library.search")
                    if !searchText.isEmpty {
                        Button { searchText = ""; applySearch() } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.3))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(PeachTheme.field, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(PeachTheme.line))
                Button { preferences.sfw.toggle() } label: {
                    Image(systemName: preferences.sfw ? "eye.slash.fill" : "eye")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(preferences.sfw ? PeachTheme.coral : .white.opacity(0.75))
                        .frame(width: 44, height: 44)
                        .background(preferences.sfw ? PeachTheme.coral.opacity(0.14) : PeachTheme.field,
                                    in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("SFW 模式")
                .accessibilityValue(preferences.sfw ? "已开启" : "已关闭")
                .accessibilityIdentifier("library.sfw")
            }
            .padding(.horizontal, 20)
            if !history.isEmpty, model.filter.query.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(history.prefix(8), id: \.self) { item in
                            Button {
                                searchText = item
                                applySearch()
                            } label: {
                                Text(item)
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.55))
                                    .padding(.horizontal, 9)
                                    .frame(height: 24)
                                    .background(PeachTheme.surface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .padding(.bottom, 10)
    }

    private func columns(for width: CGFloat) -> [GridItem] {
        let count = CatalogGridLayout.columnCount(width: width, density: preferences.density)
        let spacing: CGFloat = preferences.density == .big ? 12 : 10
        return Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)
    }

    private var mixCandidates: [PeachItem] {
        HomeMix.candidates(in: Array(model.items.prefix(60)))
    }

    private var currentMixSeed: PeachItem? {
        let candidates = mixCandidates
        guard !candidates.isEmpty else { return nil }
        return candidates[mixSeedIndex % candidates.count]
    }

    private func homeContent(trailingRailWidth: CGFloat) -> some View {
        ScrollView {
            if checkedVersion {
                LibraryHighlightsView(
                    api: api,
                    version: serverVersion,
                    filter: model.filter,
                    seed: currentMixSeed,
                    canCycleMix: mixCandidates.count > 1,
                    trailingRailWidth: trailingRailWidth,
                    refresh: refreshHighlights,
                    play: { playback in
                        stopPreview()
                        homePlayback = playback
                    },
                    cycleMix: {
                        mixSeedIndex += 1
                    },
                    openLibrary: {
                        withAnimation(.easeInOut(duration: 0.18)) { tab = .library }
                    }
                )
                .id(model.filter.arrivalsFilter.libraryID + (model.filter.javOnly ? "-jav" : "-all"))
            } else {
                VStack(spacing: 14) {
                    ProgressView().tint(PeachTheme.coral)
                    Text("正在加载首页…").font(.subheadline).foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, minHeight: 280)
            }
        }
        .ignoresSafeArea(.container, edges: trailingRailWidth > 0 ? .trailing : [])
        .refreshable {
            refreshHighlights += 1
            if mixCandidates.count > 1 { mixSeedIndex += 1 }
            await model.reconcileChanges()
        }
    }

    private var content: some View {
        GeometryReader { viewport in
        ScrollView {
            if model.items.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, minHeight: 380)
            } else {
                LazyVGrid(columns: columns(for: viewport.size.width), spacing: preferences.density == .big ? 22 : 14) {
                    ForEach(model.items) { item in
                        Button {
                            handleCardTap(item)
                        } label: {
                            PeachCard(
                                item: item,
                                api: api,
                                density: preferences.density,
                                portrait: true,
                                previewing: preferences.density == .big && !preferences.sfw && previewID == item.id
                            )
                        }
                        .buttonStyle(.plain)
                        .task { await model.loadMoreIfNeeded(current: item) }
                        .onDisappear {
                            if previewID == item.id { stopPreview() }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)

                if model.hasMore {
                    ProgressView().tint(PeachTheme.coral).padding(.bottom, 12)
                }
            }
        }
        .coordinateSpace(name: "libraryViewport")
        .onPreferenceChange(PreviewBoundsKey.self) { bounds in
            previewBounds = bounds
            previewViewport = viewport.size
            validateActivePreview()
        }
        .refreshable { stopPreview(); refreshHighlights += 1; await model.reload() }
        }
    }

    private func handleCardTap(_ item: PeachItem) {
        switch CatalogPreviewPolicy.actionOnTap(
            itemID: item.id,
            canPreview: item.canPreviewVideo,
            density: preferences.density,
            sfw: preferences.sfw,
            activePreviewID: previewID
        ) {
        case .startPreview(let id):
            withAnimation(.easeInOut(duration: 0.16)) {
                previewID = id
            }
        case .openDetail:
            stopPreview()
            path.append(item)
        }
    }

    private func validateActivePreview() {
        guard let active = previewID else { return }
        guard !preferences.sfw, tab == .library, path.isEmpty, !showFilter, !showWall, !showImmersive, homePlayback == nil,
              preferences.density == .big, scenePhase == .active, playbackSessions.retained == nil else {
            stopPreview()
            return
        }
        if previewBounds[active] != nil,
           !CatalogPreviewPolicy.shouldRetainPreview(
               activeID: active,
               bounds: previewBounds,
               viewport: CGRect(origin: .zero, size: previewViewport)
           ) {
            stopPreview()
        }
    }

    private func stopPreview() {
        previewID = nil
    }

    @ViewBuilder
    private var emptyState: some View {
        switch model.state {
        case .loading, .idle:
            VStack(spacing: 16) {
                ProgressView().tint(PeachTheme.coral)
                Text("正在读取馆藏…").font(.subheadline).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, minHeight: 320)
        case .failed(let message):
            ContentUnavailableView {
                Label("无法读取馆藏", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("重试") { Task { await model.reload() } }.buttonStyle(.borderedProminent)
            }
            .foregroundStyle(.white)
        case .loaded:
            ContentUnavailableView {
                Label("没有匹配的作品", systemImage: "rectangle.stack")
            } description: {
                Text(model.filter.query.isEmpty ? "这个筛选下没有作品。" : "试试其它关键词或清除筛选。")
            } actions: {
                Button("清除筛选") { Task { await model.clearFilter() } }
            }
            .foregroundStyle(.white)
        }
    }

    private func navigationRail(in geometry: GeometryProxy) -> NavigationRailLayout? {
        NavigationRailLayout(
            size: geometry.size,
            trailing: geometry.safeAreaInsets.trailing,
            regular: horizontalSizeClass == .regular && verticalSizeClass == .regular,
            obstructions: duoOcclusionRects(in: geometry)
        )
    }

    private func tabButtons(vertical: Bool) -> some View {
        ForEach(RootTab.allCases) { item in
            let selected = tab == item
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { tab = item }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: item.icon)
                        .font(.system(size: 19, weight: .semibold))
                    Text(item.rawValue)
                        .font(.system(size: vertical ? 11 : 10, weight: .medium))
                }
                .foregroundStyle(selected ? PeachTheme.coral : .white.opacity(0.68))
                .frame(maxWidth: .infinity)
                .frame(height: vertical ? NavigationRailLayout.buttonHeight : 48)
                .background(vertical && selected ? PeachTheme.coral.opacity(0.18) : .clear,
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("tab." + item.rawValue)
        }
    }

    private var sideBar: some View {
        VStack(spacing: NavigationRailLayout.spacing) { tabButtons(vertical: true) }
            .padding(NavigationRailLayout.inset)
            .frame(width: 64, height: NavigationRailLayout.height)
            .duoGlass(RoundedRectangle(cornerRadius: 28, style: .continuous), interactive: true)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) { tabButtons(vertical: false) }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, ignoresSafeAreaEdges: [])
        .background(PeachTheme.background.opacity(0.82), ignoresSafeAreaEdges: [])
    }

    private var subtitle: String {
        if tab == .library, !model.filter.query.isEmpty { return "搜索 · \(model.filter.query)" }
        if tab == .library, model.total > 0 { return "\(model.total) 部作品" }
        if libraries.count == 1, tab == .library { return libraries[0].name }
        return serverVersion.map { "Peach " + $0.text } ?? "Peach"
    }

    private var sortLabel: String {
        if model.filter.sort == .seed { return "随机" }
        return model.filter.sort.label + (model.filter.ascending ? " ↑" : " ↓")
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? .black : .white.opacity(0.7))
                .padding(.horizontal, 13)
                .frame(height: 30)
                .background(selected ? PeachTheme.coral : PeachTheme.surface, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.clear : PeachTheme.line))
        }
        .buttonStyle(.plain)
    }

    private func activeChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(label).lineLimit(1)
                Image(systemName: "xmark").font(.caption2)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(PeachTheme.coral)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(PeachTheme.coral.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func loadLibraries() async {
        do {
            libraries = try await api.libraries()
            let library = libraries.first(where: { $0.id == model.selectedLibraryID }) ?? libraries.first
            model.selectedLibraryID = library?.id ?? ""
            await model.reload()
        } catch {
            model.selectedLibraryID = ""
            model.filter.libraryID = ""
            await model.reload()
        }
    }

    private func applySearch() {
        model.filter.query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await model.reload()
            await api.rememberSearch(model.filter.query)
            history = (try? await api.searchHistory()) ?? history
        }
    }
}

enum AccountRoute: Hashable {
    case stats
    case savedFilters
    case personalList(CatalogState)
    case tasks
    case management
    case playlists
    case logs
    case playbackGestures
    case accentColor
}
