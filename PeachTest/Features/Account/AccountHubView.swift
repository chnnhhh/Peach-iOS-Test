import SwiftUI

struct AccountHubView: View {
    let api: PeachAPI
    @ObservedObject var session: PeachSession
    let libraryCount: Int
    let version: PeachVersion?
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var offlinePreviews: OfflinePreviewScan
    @State private var clearingCache = false
    @State private var cacheNotice: String?

    var body: some View {
        List {
            Section {
                Toggle(isOn: $preferences.sfw) {
                    Label("SFW 模式", systemImage: preferences.sfw ? "eye.slash.fill" : "eye")
                }
                .accessibilityIdentifier("account.sfw")
                NavigationLink(value: AccountRoute.accentColor) {
                    HStack(spacing: 10) {
                        Label("主色调", systemImage: "paintpalette")
                        Spacer()
                        HStack(spacing: 6) {
                            Circle()
                                .fill(preferences.accentPalette.color)
                                .frame(width: 14, height: 14)
                                .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 0.8))
                            Text(preferences.accentPalette.name)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("account.accentColor")
                NavigationLink(value: AccountRoute.playbackGestures) {
                    HStack {
                        Label("播放手势", systemImage: "hand.draw")
                        Spacer()
                        Text("进 \(preferences.swipeSeekForward) · 退 \(preferences.swipeSeekBackward)")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("account.playbackGestures")
            } footer: {
                Text("SFW 模式会模糊封面、头像和预览。点击「主色调」可即时切换全局主题色，点击「播放手势」可分别调节左右滑动灵敏度。")
            }
            Section("个人记录") {
                NavigationLink(value: AccountRoute.savedFilters) {
                    Label("已保存的筛选", systemImage: "bookmark")
                }
                if version?.supportsPersonalLists == true {
                    NavigationLink(value: AccountRoute.personalList(.liked)) {
                        Label("我喜欢的", systemImage: "heart.fill")
                    }
                    NavigationLink(value: AccountRoute.personalList(.dislike)) {
                        Label("不合口味", systemImage: "hand.thumbsdown.fill")
                    }
                }
                NavigationLink(value: AccountRoute.stats) {
                    Label("统计与观看历史", systemImage: "chart.bar.xaxis")
                }
                NavigationLink(value: AccountRoute.playlists) {
                    Label("播放列表", systemImage: "playlist")
                }
            }
            Section("管理") {
                NavigationLink(value: AccountRoute.tasks) {
                    Label("任务中心", systemImage: "clock.arrow.circlepath")
                }
                NavigationLink(value: AccountRoute.management) {
                    Label("数据管理与配置", systemImage: "wrench.and.screwdriver")
                }
                NavigationLink(value: AccountRoute.logs) {
                    Label("日志", systemImage: "doc.text.magnifyingglass")
                }
            }
            Section("连接") {
                LabeledContent("服务", value: session.address)
                LabeledContent("馆藏", value: "\(libraryCount) 个")
                LabeledContent("Peach", value: version?.text ?? "未获取")
                LabeledContent("登录密码", value: session.passwordSaved ? "已保存在此设备" : "下次输入后保存")
                if let notice = session.credentialNotice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            }
            Section("本机缓存") {
                Toggle("扫描并缓存全部预览图", isOn: Binding(
                    get: { offlinePreviews.enabled },
                    set: { offlinePreviews.setEnabled($0, api: api) }
                ))
                .disabled(clearingCache || (offlinePreviews.running && !offlinePreviews.enabled))
                LabeledContent("预览原图占用", value: ByteCountFormatter.string(
                    fromByteCount: offlinePreviews.bytes, countStyle: .file))
                if let status = offlinePreviews.status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
                Button("清除封面、预览图和视频片段缓存") { Task { await clearCache() } }
                    .disabled(clearingCache || offlinePreviews.enabled || offlinePreviews.running)
                if let cacheNotice { Text(cacheNotice).font(.footnote).foregroundStyle(.secondary) }
            }
            SeekPreviewSettings()
            Section {
                Button("退出登录", role: .destructive) { session.signOut() }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PeachTheme.background)
        .foregroundStyle(.white)
        .task(id: api.baseURL) { await offlinePreviews.refreshSize(for: api) }
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func clearCache() async {
        clearingCache = true
        defer { clearingCache = false }
        do {
            try await OfflinePreviewStore.shared.clear(origin: api.baseURL)
            await offlinePreviews.refreshSize(for: api)
            try await PeachImageCache.shared.clear(origin: api.baseURL)
            cacheNotice = "已清除"
        } catch { cacheNotice = "清除失败：\(error.localizedDescription)" }
    }
}

struct StatsView: View {
    let api: PeachAPI
    @State private var stats: PeachStats?
    @State private var error: String?
    @State private var opened: PeachItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let stats {
                    HStack(spacing: 10) {
                        metric("看过", "\(stats.consumption?.played ?? 0)")
                        metric("高潮", "\(stats.consumption?.oTotal ?? 0)")
                        metric("喜欢", "\(stats.consumption?.liked ?? 0)")
                    }
                    if !stats.recent.isEmpty {
                        Text("最近观看").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.4))
                        ForEach(stats.recent) { item in
                            Button {
                                Task { opened = try? await api.item(id: item.id) }
                            } label: {
                                HStack(spacing: 12) {
                                    RemoteImage(url: api.posterURL(id: item.id))
                                        .frame(width: 72, height: 44)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.name).font(.footnote).foregroundStyle(.white).lineLimit(1)
                                        ProgressView(value: item.progress).tint(PeachTheme.coral)
                                        Text("\(Int(item.progress * 100))%").font(.caption2).foregroundStyle(.white.opacity(0.4))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if let error {
                    Text(error).foregroundStyle(PeachTheme.coral)
                } else {
                    ProgressView().tint(PeachTheme.coral)
                }
            }
            .padding(20)
        }
        .background(PeachTheme.background.ignoresSafeArea())
        .navigationTitle("统计")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .task {
            do { stats = try await api.stats() }
            catch let failure { self.error = failure.localizedDescription }
        }
        .sheet(item: $opened) { item in
            NavigationStack {
                ItemDetailView(item: item, api: api)
                    .navigationDestination(for: EntityRoute.self) { route in
                        EntityDetailView(api: api, kind: route.kind, name: route.name, selectedTag: route.tag)
                    }
                    .navigationDestination(for: PeachItem.self) { next in
                        ItemDetailView(item: next, api: api)
                    }
            }
                .preferredColorScheme(.dark)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(.white)
            Text(title).font(.caption2).foregroundStyle(.white.opacity(0.42))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(PeachTheme.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct TaskCenterView: View {
    let api: PeachAPI
    @State private var tasks: PeachTasks?
    @State private var error: String?

    var body: some View {
        List {
            if let tasks {
                Section("进行中") {
                    if tasks.running.isEmpty { Text("没有进行中的任务").foregroundStyle(.secondary) }
                    ForEach(tasks.running) { task in row(task) }
                }
                Section("已结束") {
                    ForEach(tasks.finished.prefix(20)) { task in row(task) }
                }
            } else if let error {
                Text(error).foregroundStyle(PeachTheme.coral)
            } else {
                ProgressView().tint(PeachTheme.coral)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PeachTheme.background)
        .foregroundStyle(.white)
        .navigationTitle("任务中心")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ task: PeachTask) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(task.taskLabel).font(.footnote.weight(.medium))
                Spacer()
                Text(task.status).font(.caption2).foregroundStyle(.secondary)
            }
            if let total = task.progressTotal, total > 0 {
                ProgressView(value: Double(task.progressCurrent ?? 0), total: Double(total))
                    .tint(PeachTheme.coral)
            }
            if let label = task.progressLabel, !label.isEmpty {
                Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func load() async {
        do { tasks = try await api.tasks() }
        catch let failure { self.error = failure.localizedDescription }
    }
}

struct ManagementView: View {
    let api: PeachAPI
    let version: PeachVersion?
    @State private var configuration: PeachConfiguration?
    @State private var processing: PeachLibraryProcessing?
    @State private var follow: PeachFollow?
    @State private var downloads: PeachDownloads?
    @State private var error: String?

    var body: some View {
        List {
            Section("Peach 配置") {
                if let configuration {
                    LabeledContent("版本", value: version?.text ?? configuration.serverVersion?.text ?? "未获取")
                    LabeledContent("端口", value: "\(configuration.port ?? 0)")
                    LabeledContent("馆藏目录", value: "\(configuration.libraryCount ?? 0) 个")
                    LabeledContent("访问模式", value: configuration.accessMode ?? "—")
                    Text("配置修改属于服务端操作，本测试版只展示当前值。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("扫描与资料") {
                if let processing {
                    LabeledContent("状态", value: processing.status ?? "—")
                    LabeledContent("阶段", value: processing.stage ?? "—")
                    LabeledContent("已检查", value: "\(processing.checked ?? 0) / \(processing.total ?? 0)")
                    LabeledContent("待复核", value: "\(processing.issueCount ?? 0)")
                }
                Text("启动全库扫描会写入生产馆藏，本测试版不触发。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("关注") {
                if let follow {
                    LabeledContent("新", value: "\(follow.counts?.new ?? 0)")
                    LabeledContent("已保存", value: "\(follow.counts?.saved ?? 0)")
                    LabeledContent("来源", value: "\(follow.sources.count)")
                    if follow.sources.isEmpty {
                        Text("当前没有关注来源；添加来源属于 Peach 网页管理操作。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("下载") {
                if let downloads {
                    LabeledContent("可用", value: downloads.available == true ? "是" : "否")
                    LabeledContent("任务", value: "\(downloads.tasks.count)")
                }
            }
            if let error { Section { Text(error).foregroundStyle(PeachTheme.coral) } }
        }
        .scrollContentBackground(.hidden)
        .background(PeachTheme.background)
        .foregroundStyle(.white)
        .navigationTitle("数据管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .task { await load() }
    }

    private func load() async {
        error = nil
        configuration = try? await api.configuration()
        processing = try? await api.libraryProcessing()
        follow = try? await api.follow()
        downloads = try? await api.downloads()
        if configuration == nil { error = "无法读取 Peach 配置" }
    }
}

struct PlaylistsView: View {
    let api: PeachAPI
    @State private var playlists: [PeachPlaylist] = []
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        List {
            Section("新建") {
                HStack {
                    TextField("播放列表名称", text: $name)
                    Button("创建") { Task { await create() } }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Section("播放列表") {
                if playlists.isEmpty { Text("还没有播放列表").foregroundStyle(.secondary) }
                ForEach(playlists) { playlist in
                    Button {
                        Task { await open(playlist) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(playlist.name).font(.footnote.weight(.medium))
                            Text("\(playlist.itemCount) 个视频").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            if let error { Section { Text(error).foregroundStyle(PeachTheme.coral) } }
        }
        .scrollContentBackground(.hidden)
        .background(PeachTheme.background)
        .foregroundStyle(.white)
        .navigationTitle("播放列表")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .task { await load() }
        .fullScreenCover(item: $queue) { queue in
            ImmersiveView(api: api, filter: LibraryFilter(), startID: queue.first.id, queue: queue.items)
        }
    }

    @State private var queue: PlaylistQueue?

    private func open(_ playlist: PeachPlaylist) async {
        do {
            let full = try await api.playlist(id: playlist.id)
            let items = full.items ?? []
            guard !items.isEmpty else {
                error = "这个播放列表还没有视频"
                return
            }
            let first = full.currentAssetID.flatMap { id in
                items.first(where: { $0.id == id })
            } ?? items[0]
            queue = PlaylistQueue(first: first, items: items)
        } catch let failure {
            self.error = failure.localizedDescription
        }
    }

    private func load() async {
        do { playlists = try await api.playlists() }
        catch let failure { self.error = failure.localizedDescription }
    }

    private func create() async {
        do {
            _ = try await api.addPlaylist(name: name.trimmingCharacters(in: .whitespaces), ids: [])
            name = ""
            await load()
        } catch let failure {
            self.error = failure.localizedDescription
        }
    }
}

struct PlaylistQueue: Identifiable {
    let first: PeachItem
    let items: [PeachItem]
    var id: Int { first.id }
}

struct PlaybackGesturesView: View {
    @EnvironmentObject private var preferences: Preferences

    private var isDefault: Bool {
        preferences.swipeSeekForward == SwipeSeekSensitivity.defaultCoefficient
            && preferences.swipeSeekBackward == SwipeSeekSensitivity.defaultCoefficient
    }

    var body: some View {
        List {
            Section {
                sensitivityRow(
                    title: "快进灵敏度",
                    icon: "forward.fill",
                    value: $preferences.swipeSeekForward,
                    identifier: "gestures.swipeSeekForward"
                )
                sensitivityRow(
                    title: "快退灵敏度",
                    icon: "backward.fill",
                    value: $preferences.swipeSeekBackward,
                    identifier: "gestures.swipeSeekBackward"
                )
            } header: {
                Text("画面左右滑动")
            } footer: {
                Text("系数范围 1–100（默认 50），51 起越大约快、49 起越小越慢，快进与快退独立生效，无需重启。")
            }

            Section {
                Button("恢复默认（50）") {
                    preferences.swipeSeekForward = SwipeSeekSensitivity.defaultCoefficient
                    preferences.swipeSeekBackward = SwipeSeekSensitivity.defaultCoefficient
                }
                .foregroundStyle(isDefault ? .secondary : PeachTheme.coral)
                .disabled(isDefault)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PeachTheme.background)
        .foregroundStyle(.white)
        .navigationTitle("播放手势")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
    }

    private func sensitivityRow(title: String, icon: String, value: Binding<Int>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Label(title, systemImage: icon)
                Spacer()
                Text("\(value.wrappedValue)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(PeachTheme.coral)
                    .frame(minWidth: 32, alignment: .trailing)
                Stepper("", value: value, in: SwipeSeekSensitivity.range)
                    .labelsHidden()
                    .accessibilityIdentifier(identifier + ".stepper")
            }
            Slider(
                value: Binding(
                    get: { Double(value.wrappedValue) },
                    set: { value.wrappedValue = Int($0.rounded()) }
                ),
                in: Double(SwipeSeekSensitivity.range.lowerBound)...Double(SwipeSeekSensitivity.range.upperBound),
                step: 1
            )
            .tint(PeachTheme.coral)
            .accessibilityIdentifier(identifier + ".slider")
        }
        .padding(.vertical, 2)
    }
}

struct AccentColorPickerView: View {
    @EnvironmentObject private var preferences: Preferences

    private var selected: PeachAccentPalette { preferences.accentPalette }
    private var isDefault: Bool { selected.id == PeachAccentPalette.defaultID }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                previewCard

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("预设主色调")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.45))
                            .tracking(0.6)
                        Spacer()
                        Text("\(PeachAccentPalette.presets.count) 种 · 点选立即生效")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.42))
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 12)], spacing: 12) {
                        ForEach(PeachAccentPalette.presets) { preset in
                            swatch(preset)
                        }
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        preferences.accentColorID = PeachAccentPalette.defaultID
                    }
                } label: {
                    Text("恢复默认（\(PeachAccentPalette.default.name)）")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isDefault ? .white.opacity(0.35) : PeachTheme.coral)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(PeachTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(PeachTheme.line)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isDefault)
                .accessibilityIdentifier("accent.reset")
            }
            .padding(20)
            .padding(.bottom, 40)
        }
        .background(PeachTheme.background.ignoresSafeArea())
        .navigationTitle("主色调")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("当前色调")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
                Text(selected.name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(PeachTheme.onCoral)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(PeachTheme.coral, in: Capsule())
            }

            // Preview of the redesigned play progress capsule & active glass button.
            HStack(spacing: 10) {
                ZStack(alignment: .leading) {
                    Capsule().fill(PeachTheme.coralSoft)
                    GeometryReader { geo in
                        PeachTheme.coralDeep
                            .frame(width: geo.size.width * 0.42)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill").font(.subheadline.weight(.bold))
                        Text("继续播放 36:10").font(.subheadline.weight(.bold).monospacedDigit())
                        Spacer(minLength: 4)
                        Text("已播 3 次")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(PeachTheme.onCoral.opacity(0.12), in: Capsule())
                    }
                    .foregroundStyle(PeachTheme.onCoral)
                    .padding(.horizontal, 14)
                }
                .frame(height: 44)
                .clipShape(Capsule())

                Image(systemName: "heart.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PeachTheme.coral)
                    .frame(width: 44, height: 44)
                    .background(PeachTheme.coral.opacity(0.18), in: Circle())
                    .overlay(Circle().stroke(PeachTheme.coral.opacity(0.42), lineWidth: 1))
            }

            ProgressView(value: 0.62)
                .tint(PeachTheme.coral)
        }
        .padding(16)
        .background(PeachTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(PeachTheme.coral.opacity(0.28), lineWidth: 1)
        )
    }

    private func swatch(_ preset: PeachAccentPalette) -> some View {
        let active = preset.id == selected.id
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                preferences.accentColorID = preset.id
            }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(preset.color)
                        .frame(width: 42, height: 42)
                        .overlay(
                            Circle().stroke(.white.opacity(active ? 0.5 : 0.16), lineWidth: active ? 2 : 1)
                        )
                        .shadow(color: active ? preset.color.opacity(0.45) : .clear, radius: 10, y: 3)
                    if active {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(preset.onAccent)
                    }
                }
                Text(preset.name)
                    .font(.caption.weight(active ? .semibold : .medium))
                    .foregroundStyle(active ? .white : .white.opacity(0.68))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                active ? preset.color.opacity(0.14) : PeachTheme.surface,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(active ? preset.color.opacity(0.65) : PeachTheme.line, lineWidth: active ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("accent.swatch.\(preset.id)")
    }
}

