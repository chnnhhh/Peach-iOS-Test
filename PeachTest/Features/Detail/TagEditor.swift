import SwiftUI

struct TagEditor: View {
    let api: PeachAPI
    let original: PeachItem
    let save: ([String]) async throws -> [String]
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: [String] = []
    @State private var recent: [String] = []
    @State private var results: [String] = []
    @State private var query = ""
    @State private var busy = false
    @State private var loading = false
    @State private var searchError: String?
    @State private var failure: String?

    private var key: String { "peach.recentTags." + PeachAPI.originKey(for: api.baseURL) }
    private var normalizedQuery: String { TagEditorDraft.normalize(query) }
    private var creationState: TagCreationState {
        TagEditorDraft.creationState(
            query: query,
            selected: selected,
            results: results,
            loading: loading,
            hasSearchError: searchError != nil
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    chips("已选标签 · \(selected.count)", values: selected, removing: true)
                    TextField("搜索或新建标签", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(addFromSubmit)
                        .accessibilityIdentifier("tagEditor.search")
                    if let failure { Text(failure).foregroundStyle(PeachTheme.coral) }
                    creationBanner
                    if normalizedQuery.isEmpty {
                        let available = TagEditorDraft.availableRecent(recent: recent, selected: selected)
                        if !available.isEmpty { chips("最近使用", values: available) }
                    }
                    if loading { ProgressView() }
                    else if let searchError { Text(searchError).foregroundStyle(.secondary) }
                    else {
                        let available = TagEditorDraft.availableResults(
                            results: results,
                            selected: selected,
                            recent: recent,
                            query: query
                        )
                        if available.isEmpty {
                            if case .create = creationState { EmptyView() }
                            else if case .alreadySelected = creationState { EmptyView() }
                            else if case .tooLong = creationState { EmptyView() }
                            else { Text("没有其他匹配标签").foregroundStyle(.secondary) }
                        } else {
                            chips(normalizedQuery.isEmpty ? "常用标签" : "搜索结果", values: available)
                        }
                    }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(PeachTheme.background)
            .navigationTitle("编辑标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { Task { await submit() } }
                        .disabled(Set(selected) == Set(original.tags))
                        .accessibilityIdentifier("tagEditor.done")
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .onAppear {
                selected = original.tags
                recent = UserDefaults.standard.stringArray(forKey: key) ?? []
            }
            .task(id: normalizedQuery) {
                loading = true
                searchError = nil
                do {
                    if !normalizedQuery.isEmpty { try await Task.sleep(for: .milliseconds(250)) }
                    let tags = try await api.index(kind: "tags", query: normalizedQuery, limit: 50)
                    try Task.checkCancellation()
                    results = tags.map(\.key)
                } catch {
                    guard !Task.isCancelled else { return }
                    results = []
                    searchError = error.localizedDescription
                }
                loading = false
            }
        }
        .tint(PeachTheme.coral)
    }

    @ViewBuilder
    private var creationBanner: some View {
        switch creationState {
        case .create(let name):
            Button {
                addTag(name)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill")
                    Text("新建「\(name)」")
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("新标签")
                        .font(.caption)
                        .foregroundStyle(PeachTheme.coral.opacity(0.85))
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(PeachTheme.coral)
                .padding(.horizontal, 14)
                .frame(minHeight: 42)
                .background(PeachTheme.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(PeachTheme.coral.opacity(0.35), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tagEditor.create")
        case .alreadySelected(let name):
            Text("「\(name)」已在已选标签中")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .tooLong(let maxLength):
            Text("标签名称不能超过 \(maxLength) 个字符")
                .font(.footnote)
                .foregroundStyle(PeachTheme.coral)
        case .none, .matchesExisting:
            EmptyView()
        }
    }

    private func addTag(_ value: String) {
        let updated = TagEditorDraft.appending(value, to: selected)
        guard updated != selected else { return }
        selected = updated
        failure = nil
        query = ""
    }

    private func addFromSubmit() {
        guard let candidate = TagEditorDraft.submitCandidate(
            query: query,
            selected: selected,
            results: searchError == nil ? results : [],
            recent: recent
        ) else { return }
        addTag(candidate)
    }

    private func chips(_ title: String, values: [String], removing: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.bold()).foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(values, id: \.self) { value in
                    Button {
                        if removing { selected.removeAll { $0 == value } }
                        else { addTag(value) }
                    } label: {
                        HStack(spacing: 6) {
                            Text(value)
                            Image(systemName: removing ? "xmark" : "plus").font(.caption2)
                        }
                        .font(.subheadline).padding(.horizontal, 12).frame(height: 36)
                        .foregroundStyle(removing ? PeachTheme.coral : Color.white)
                        .background(PeachTheme.surface, in: Capsule())
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func submit() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let savedTags = try await save(selected)
            let added = TagEditorDraft.newlyAdded(original: original.tags, saved: savedTags)
            if !added.isEmpty {
                let history = TagEditorDraft.updatedRecent(recent: recent, added: added)
                UserDefaults.standard.set(history, forKey: key)
            }
        } catch let error as PeachAPIError where error.status == 409 {
            await reload()
        } catch { failure = error.localizedDescription }
    }
}
