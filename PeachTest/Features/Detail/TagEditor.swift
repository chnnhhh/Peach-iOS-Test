import SwiftUI

struct TagEditor: View {
    let api: PeachAPI
    let original: PeachItem
    let save: ([String]) async throws -> Void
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    chips("已选标签 · \(selected.count)", values: selected, removing: true)
                    TextField("搜索已有标签", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    if let failure { Text(failure).foregroundStyle(PeachTheme.coral) }
                    if query.isEmpty {
                        let available = recent.filter { !selected.contains($0) }
                        if !available.isEmpty { chips("最近使用", values: available) }
                    }
                    if loading { ProgressView() }
                    else if let searchError { Text(searchError).foregroundStyle(.secondary) }
                    else {
                        let available = results.filter { !selected.contains($0) && (!query.isEmpty || !recent.contains($0)) }
                        if available.isEmpty { Text("没有其他匹配标签").foregroundStyle(.secondary) }
                        else { chips(query.isEmpty ? "常用标签" : "搜索结果", values: available) }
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
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .onAppear {
                selected = original.tags
                recent = UserDefaults.standard.stringArray(forKey: key) ?? []
            }
            .task(id: query) {
                loading = true
                searchError = nil
                do {
                    if !query.isEmpty { try await Task.sleep(for: .milliseconds(250)) }
                    let tags = try await api.index(kind: "tags", query: query, limit: 50)
                    try Task.checkCancellation()
                    results = tags.map(\.key)
                } catch {
                    guard !Task.isCancelled else { return }
                    searchError = error.localizedDescription
                }
                loading = false
            }
        }
        .tint(PeachTheme.coral)
    }

    private func chips(_ title: String, values: [String], removing: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.bold()).foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(values, id: \.self) { value in
                    Button {
                        if removing { selected.removeAll { $0 == value } }
                        else if !selected.contains(value) { selected.append(value); query = "" }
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
            let added = selected.filter { !original.tags.contains($0) }
            try await save(selected)
            let history = added.reversed() + recent.filter { !added.contains($0) }
            UserDefaults.standard.set(Array(history.prefix(12)), forKey: key)
        } catch let error as PeachAPIError where error.status == 409 {
            await reload()
        } catch { failure = error.localizedDescription }
    }
}
