import SwiftUI

struct SaveFilterView: View {
    let api: PeachAPI
    let filter: LibraryFilter
    let onSaved: (SavedLibraryFilter) -> Void
    @State private var name = ""
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField("筛选名称", text: $name)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("saveFilter.name")
                LabeledContent("排序", value: filter.sort.label)
                LabeledContent("筛选条件", value: "\(filter.activeFilterCount) 项")
            } footer: {
                Text("每次打开都会按当前条件重新查找作品，新入库的作品也会加入队列。")
            }
            Section {
                if api.canSyncFilter(filter) {
                    Label("同步到 Peach", systemImage: "icloud")
                    Text("可以在连接到这台服务器的其他设备上使用。")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Label("仅保存在本机", systemImage: "iphone")
                    Text(filter.libraryID.isEmpty
                         ? "Peach 无法保存部分高级条件，所有条件将完整保留在本机。"
                         : "Peach 无法保存指定媒体库的筛选。如需同步，可返回选择全部媒体库，再检查其他条件。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let error { Text(error).foregroundStyle(PeachTheme.coral) }
            Button {
                focused = false
                saving = true
                Task {
                    defer { saving = false }
                    do { onSaved(try await api.saveFilter(filter, name: title)) }
                    catch { self.error = error.localizedDescription }
                }
            } label: {
                if saving { ProgressView() } else { Text("保存") }
            }
            .accessibilityIdentifier("saveFilter.confirm")
            .disabled(!(1...80).contains(title.unicodeScalars.count) || saving)
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .navigationBarBackButtonHidden(saving)
        .navigationTitle("保存筛选")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = true }
    }
}

struct SavedFiltersView: View {
    let api: PeachAPI
    let version: PeachVersion?
    let libraries: [PeachLibrary]
    let apply: (LibraryFilter) -> Void
    @State private var local: [SavedLibraryFilter] = []
    @State private var remote: [SavedLibraryFilter] = []
    @State private var loading = true
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var deleting: SavedLibraryFilter?
    @State private var requested: SavedLibraryFilter?
    @State private var presentation: Presentation?
    @State private var deletingID: String?

    private struct Presentation: Identifiable {
        let id = UUID()
        let entry: SavedLibraryFilter
        let page: SavedFilterQueue
        let startID: Int
    }

    var body: some View {
        List {
            if loading { ProgressView("正在读取筛选") }
            if let loadError {
                Section {
                    Text(loadError).font(.footnote).foregroundStyle(.secondary)
                    Button("重试") { Task { await reload() } }
                }
            }
            if !remote.isEmpty { section("Peach", entries: remote) }
            if !local.isEmpty { section("仅本机", entries: local) }
            if !loading && loadError == nil && remote.isEmpty && local.isEmpty {
                ContentUnavailableView("还没有保存的筛选", systemImage: "bookmark",
                                       description: Text("在馆藏右上角打开筛选，设置好条件后选择「保存筛选」。"))
            } else if !remote.isEmpty || !local.isEmpty {
                Text("点名称在馆藏中查看，点播放按钮按最新结果进入沉浸模式。向左滑动可以删除筛选。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PeachTheme.background)
        .navigationTitle("已保存的筛选")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .task { await reload() }
        .refreshable { if !loading && deletingID == nil { await reload() } }
        .task(id: requested?.id) {
            guard let requested else { return }
            await open(requested)
        }
        .fullScreenCover(item: $presentation) { playback in
            ImmersiveView(api: api, filter: playback.entry.filter ?? LibraryFilter(),
                          startID: playback.startID, queue: playback.page.items,
                          queueContinuation: playback.page.continuation,
                          truncated: playback.page.truncated)
        }
        .alert("删除这个筛选？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { entry in
            Button("删除筛选", role: .destructive) { Task { await remove(entry) } }
            Button("取消", role: .cancel) {}
        } message: { entry in
            Text("将从\(entry.isLocal ? "本机" : "Peach")删除「\(entry.name)」，保留所有影片。")
        }
        .alert("操作未完成", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(actionError ?? "") }
    }

    private func section(_ title: String, entries: [SavedLibraryFilter]) -> some View {
        Section(title) {
            ForEach(entries) { entry in
                HStack {
                    Button {
                        if let filter = entry.filter { apply(filter) }
                        else { requested = entry }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.name).font(.body.weight(.medium))
                            Text(summary(entry)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("saved.apply." + entry.id)
                    Button { requested = entry } label: {
                        if requested?.id == entry.id { ProgressView() }
                        else { Image(systemName: "play.circle.fill").font(.title).foregroundStyle(PeachTheme.coral) }
                    }
                    .frame(width: 44, height: 44)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("播放" + entry.name)
                    .accessibilityIdentifier("saved.play." + entry.id)
                }
                .disabled(!available(entry) || requested != nil || deletingID != nil)
                .swipeActions(allowsFullSwipe: false) {
                    Button("删除", role: .destructive) { deleting = entry }
                        .disabled(loading || deletingID != nil || requested != nil)
                }
            }
        }
    }

    private func available(_ entry: SavedLibraryFilter) -> Bool {
        guard entry.isSupported(on: version) else { return false }
        guard let id = entry.filter?.libraryID, !id.isEmpty else { return true }
        return libraries.contains { $0.id == id }
    }

    private func summary(_ entry: SavedLibraryFilter) -> String {
        guard entry.isSupported(on: version) else { return "当前版本无法使用这组条件" }
        guard let filter = entry.filter else { return "网页专用条件 · 点此播放" }
        guard available(entry) else { return "原媒体库不可用" }
        let scope = libraries.first { $0.id == filter.libraryID }?.name ?? "全部媒体库"
        let state = filter.state == .all ? nil : filter.state.label
        return [scope, state, filter.advanced.webScopeLabel, filter.sort.label].compactMap { $0 }.joined(separator: " · ")
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        var errors = [String]()
        do { local = try api.localFilters() }
        catch { errors.append("本机筛选读取失败") }
        do {
            let saved = try await api.serverFilters()
            guard !Task.isCancelled else { return }
            remote = saved
        } catch {
            if !Task.isCancelled { errors.append("Peach 筛选读取失败，" + error.localizedDescription) }
        }
        loadError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    private func remove(_ entry: SavedLibraryFilter) async {
        deletingID = entry.id
        defer { deletingID = nil }
        do {
            try await api.deleteFilter(entry)
            local.removeAll { $0.id == entry.id }
            remote.removeAll { $0.id == entry.id }
        } catch { actionError = error.localizedDescription }
    }

    private func open(_ entry: SavedLibraryFilter) async {
        defer { requested = nil }
        do {
            let page = try await api.filterQueue(entry, version: version)
            guard !Task.isCancelled else { return }
            guard let first = page.items.first(where: \.canPreviewVideo) else {
                actionError = "当前筛选下没有可直接播放的作品。"
                return
            }
            presentation = Presentation(entry: entry, page: page, startID: first.id)
        } catch {
            if !Task.isCancelled { actionError = error.localizedDescription }
        }
    }
}
