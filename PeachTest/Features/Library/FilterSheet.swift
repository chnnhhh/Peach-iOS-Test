import SwiftUI

struct FilterSheet: View {
    let api: PeachAPI
    let version: PeachVersion?
    let libraries: [PeachLibrary]
    @ObservedObject var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LibraryFilter
    @State private var facets: PeachFacets?
    @State private var loadedScope: LibraryFilter?
    @State private var saved: SavedLibraryFilter?
    @State private var naming = false
    @State private var error: String?
    @FocusState private var typing: Bool

    init(api: PeachAPI, version: PeachVersion?, libraries: [PeachLibrary], model: LibraryModel) {
        self.api = api
        self.version = version
        self.libraries = libraries
        self.model = model
        _draft = State(initialValue: model.filter)
    }

    private var columns: Bool { version?.supportsColumns == true }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("片名、番号、演员、标签", text: $draft.query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($typing)
                        .submitLabel(.search)
                        .onSubmit { apply() }
                    if !libraries.isEmpty {
                        Picker("媒体库", selection: $draft.libraryID) {
                            Text("全部媒体库").tag("")
                            ForEach(libraries) { library in Text(library.name).tag(library.id) }
                        }
                    }
                    if let scope = draft.advanced.webScopeLabel {
                        LabeledContent("网页范围") {
                            Text(scope)
                            Button("移除") { draft.advanced.clearWebScope() }
                        }
                    }
                    Toggle("仅看 JAV", isOn: $draft.javOnly)
                    Picker("状态", selection: $draft.state) {
                        ForEach(CatalogState.available(on: version)) { state in
                            Text(state.label).tag(state)
                        }
                    }
                    Picker("排序", selection: $draft.sort) {
                        ForEach(CatalogSort.allCases) { sort in
                            Text(sort.label).tag(sort)
                        }
                    }
                    if draft.sort.supportsDirection { Toggle("升序", isOn: $draft.ascending) }
                    Button { naming = true } label: {
                        Label("保存筛选", systemImage: "bookmark")
                    }
                    .disabled(draft.advanced.validationError != nil)
                    .accessibilityIdentifier("filter.save")
                    if let saved {
                        Text("已\(saved.isLocal ? "在本机保存" : "同步到 Peach")「\(saved.name)」")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                subjects
                video
                limits
                if !columns {
                    Text("排除标签、评分与分辨率需要 Peach 0.59，体积与次数范围需要 0.60。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(PeachTheme.background)
            .navigationTitle("筛选与排序")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $naming) {
                SaveFilterView(api: api, filter: draft) { entry in
                    saved = entry
                    naming = false
                }
            }
            .onChange(of: draft) { _, _ in saved = nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用", action: apply).disabled(draft.advanced.validationError != nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { typing = false }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("清除筛选") {
                        draft = LibraryFilter(libraryID: draft.libraryID, sort: draft.sort,
                                              ascending: draft.ascending, seed: draft.seed)
                    }.disabled(!draft.hasActiveFilter)
                    Spacer()
                    if let message = draft.advanced.validationError {
                        Text(message).font(.footnote).foregroundStyle(PeachTheme.coral)
                    } else {
                        Text("已选 \(draft.activeFilterCount) 项").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 22).frame(minHeight: 48).background(.bar)
            }
            .task(id: facetScope) { await loadFacets() }
        }
        .tint(PeachTheme.coral)
        .preferredColorScheme(.dark)
    }

    private var subjects: some View {
        Section("人物与标签") {
            choices("演员", single($draft.performer), source: .index(.performer), single: true)
            choices("厂牌", single($draft.studio), source: .index(.studio), single: true)
            choices("包含标签", $draft.advanced.tags, source: columns ? .column("tags") : .index(.tag),
                    blocked: draft.advanced.excludedTags)
            if draft.advanced.tags.count > 1 {
                Picker("匹配方式", selection: $draft.advanced.matchAny) {
                    Text("同时满足").tag(false)
                    Text("任意一个").tag(true)
                }.pickerStyle(.segmented)
            }
            if columns {
                choices("排除标签", $draft.advanced.excludedTags, source: .column("tags"),
                        blocked: draft.advanced.tags)
            }
        }
    }

    private var video: some View {
        Section("影片") {
            if let facets {
                choices("发行年份", $draft.advanced.years, source: .fixed(facets.years))
                choices("产地", $draft.advanced.regions, source: .fixed(facets.regions))
                Picker("画幅", selection: $draft.advanced.orientation) {
                    Text("不限").tag("")
                    ForEach(facets.orientations) { option in
                        Text(orientationName(option.key)).tag(option.key)
                    }
                }
            } else if let error {
                Button { Task { await loadFacets() } } label: {
                    Label("筛选项读取失败，点此重试", systemImage: "arrow.clockwise")
                }
                Text(error).font(.footnote).foregroundStyle(.secondary)
            } else {
                ProgressView("正在读取筛选项")
            }
            if columns {
                choices("分辨率", $draft.advanced.resolutions, source: .column("resolution"))
            }
            Toggle(isOn: $draft.advanced.thumbnailsOnly) {
                Text("仅看有缩略图的作品")
                Text("在线作品不受此限制。")
            }
        }
    }

    private var limits: some View {
        Section {
            if columns {
                choices("评分", $draft.advanced.ratings, source: .ratings)
            }
            ForEach(CatalogMetric.allCases.filter { version?.supportsRanges == true || $0 == .duration }) { metric in
                let bounds = $draft.advanced[metric]
                HStack(spacing: 8) {
                    Text(metric.label).font(.subheadline).fixedSize()
                    Spacer(minLength: 0)
                    boundField("最低", metric, bounds.minimum)
                    Text("–").foregroundStyle(.secondary)
                    boundField("最高", metric, bounds.maximum)
                }
            }
        } header: { Text("评分与范围") } footer: {
            Text("只填一端即可。范围包含上下限。")
        }
    }

    private func boundField(_ title: String, _ metric: CatalogMetric, _ value: Binding<String>) -> some View {
        TextField(title, text: value)
            .accessibilityLabel(metric.label + title)
            .keyboardType(metric.allowsDecimals ? .decimalPad : .numberPad)
            .focused($typing).multilineTextAlignment(.center)
            .textFieldStyle(.roundedBorder).frame(maxWidth: 95)
    }

    private func orientationName(_ key: String) -> String {
        switch key {
        case "portrait": return "竖屏"
        case "landscape": return "横屏"
        default: return key
        }
    }

    private func single(_ binding: Binding<String?>) -> Binding<Set<String>> {
        Binding(get: { binding.wrappedValue.map { [$0] } ?? [] }, set: { binding.wrappedValue = $0.first })
    }

    private func choices(_ title: String, _ values: Binding<Set<String>>, source: FilterOptionSource,
                         single: Bool = false, blocked: Set<String> = []) -> some View {
        let summary = values.wrappedValue.sorted().map { source.label($0) }.joined(separator: "、")
        return NavigationLink {
            FilterOptions(title: title, api: api, scope: draft, source: source,
                          single: single, blocked: blocked, selection: values)
        } label: {
            LabeledContent(title) {
                Text(summary.isEmpty ? "不限" : summary)
                    .foregroundStyle(summary.isEmpty ? Color.secondary : PeachTheme.coral)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }

    private var facetScope: LibraryFilter {
        LibraryFilter(libraryID: draft.libraryID, javOnly: draft.javOnly)
    }

    private func loadFacets() async {
        let scope = facetScope
        guard facets == nil || loadedScope != scope else { return }
        facets = nil
        error = nil
        do {
            let result = try await api.facets(scope)
            try Task.checkCancellation()
            guard facetScope == scope else { return }
            loadedScope = scope
            facets = result
        } catch {
            if !Task.isCancelled, facetScope == scope { self.error = error.localizedDescription }
        }
    }

    private func apply() {
        guard draft.advanced.validationError == nil else { return }
        draft.query = draft.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let updated = draft
        dismiss()
        Task { await model.applySheet(updated) }
    }
}
