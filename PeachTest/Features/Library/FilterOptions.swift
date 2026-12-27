import SwiftUI

enum FilterOptionSource {
    case fixed([PeachFacet])
    case ratings
    case index(EntityKind)
    case column(String)

    func label(_ key: String) -> String {
        switch self {
        case .ratings: return key == "0" ? "未评分" : key + " 星"
        case .fixed(let options): return options.first { $0.key == key }?.label ?? (key == "none" ? "未知" : key)
        case .column("resolution"): return key == "none" ? "未知" : key.replacingOccurrences(of: "x", with: " × ")
        default: return key
        }
    }
}

struct FilterOptions: View {
    let title: String
    let api: PeachAPI
    let scope: LibraryFilter
    let source: FilterOptionSource
    let single: Bool
    let blocked: Set<String>
    @Binding var selection: Set<String>
    @State private var query = ""
    @State private var items: [PeachFacet] = []
    @State private var offset = 0
    @State private var more = false
    @State private var loading = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if !selection.isEmpty {
                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(selection.sorted(), id: \.self) { key in
                            Button { selection.remove(key) } label: {
                                HStack(spacing: 6) {
                                    Text(source.label(key))
                                    Image(systemName: "xmark").font(.caption2)
                                }
                                .font(.subheadline).padding(.horizontal, 10).frame(minHeight: 34)
                                .background(PeachTheme.coral.opacity(0.12), in: Capsule())
                            }.buttonStyle(.borderless)
                        }
                    }
                } header: { Text("已选 · \(selection.count)") }
            }
            Section {
                ForEach(items) { item in
                    let selected = selection.contains(item.key)
                    Button {
                        if selected { selection.remove(item.key) }
                        else if single { selection = [item.key] }
                        else { selection.insert(item.key) }
                        if single { dismiss() }
                    } label: {
                        HStack {
                            Text(source.label(item.key)).foregroundStyle(.primary)
                            Spacer()
                            if item.count > 0 { Text("\(item.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
                            if blocked.contains(item.key) { Text("另一组已选").font(.caption).foregroundStyle(.secondary) }
                            else if selected { Image(systemName: "checkmark").foregroundStyle(PeachTheme.coral) }
                        }
                    }
                    .disabled(blocked.contains(item.key))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let error {
                    Text(error).foregroundStyle(.secondary)
                    Button("重试") { Task { await load(reset: offset == 0) } }
                } else if more {
                    Button("加载更多") { Task { await load(reset: false) } }
                } else if items.isEmpty {
                    Text("没有匹配的选项").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if !single { Button("完成") { dismiss() } }
            }
        }
        .searchable(text: $query, prompt: "搜索" + title)
        .task(id: query) { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        let requested = query
        let search = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        if reset { items = []; offset = 0; more = false }
        loading = true
        error = nil
        defer { if requested == query && !Task.isCancelled { loading = false } }
        do {
            if reset && !search.isEmpty { try await Task.sleep(for: .milliseconds(220)) }
            let page: [PeachFacet]
            let hasMore: Bool
            switch source {
            case .fixed(let options):
                page = options.filter { search.isEmpty || source.label($0.key).localizedCaseInsensitiveContains(search) }
                hasMore = false
            case .ratings:
                page = (0...5).reversed().map { PeachFacet(key: String($0), count: 0) }
                    .filter { search.isEmpty || source.label($0.key).localizedCaseInsensitiveContains(search) }
                hasMore = false
            case .column(let column):
                let result = try await api.columnOptions(column, scope: scope, search: search, offset: offset)
                page = result.items
                hasMore = result.hasMore == true
            case .index(let kind):
                page = try await api.index(kind: kind.apiKind, query: search, limit: 100, offset: offset)
                hasMore = page.count == 100
            }
            guard !Task.isCancelled, requested == query else { return }
            offset += page.count
            more = hasMore && !page.isEmpty
            var known = Set(items.map(\.key))
            items += page.filter { known.insert($0.key).inserted }
        } catch {
            if !Task.isCancelled && requested == query { self.error = error.localizedDescription }
        }
    }
}
