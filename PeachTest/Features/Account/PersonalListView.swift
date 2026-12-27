import SwiftUI

/// These lists span the server's libraries, independent of the home filters.
struct PersonalListView: View {
    let api: PeachAPI
    @StateObject private var model: LibraryModel
    @EnvironmentObject private var preferences: Preferences

    init(api: PeachAPI, state: CatalogState) {
        self.api = api
        _model = StateObject(wrappedValue: LibraryModel(personalList: state))
    }

    private var liked: Bool { model.filter.state == .liked }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                if model.items.isEmpty {
                    empty.frame(minHeight: geometry.size.height * 0.8)
                } else {
                    HStack {
                        Text("全部媒体库 · \(model.total) 部")
                        Spacer()
                        Menu {
                            ForEach(CatalogSort.allCases) { sort in
                                Button(sort.label) { Task { await model.setSort(sort) } }
                            }
                        } label: {
                            Label(model.filter.sort.label, systemImage: sortIcon)
                        }
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.vertical, 12)
                    LazyVGrid(columns: columns(geometry.size.width), spacing: 16) {
                        ForEach(model.items) { item in
                            NavigationLink {
                                ItemDetailView(item: item, api: api, source: model.items,
                                               continuation: model.hasMore ? model.filter : nil)
                            } label: {
                                PeachCard(item: item, api: api, density: preferences.density, portrait: true)
                            }
                            .buttonStyle(.plain)
                            .task { await model.loadMoreIfNeeded(current: item) }
                        }
                    }
                    if model.hasMore { ProgressView() }
                }
            }
            .padding(.horizontal, 20)
            .refreshable { await model.reload() }
        }
        .background(PeachTheme.background.ignoresSafeArea())
        .navigationTitle(liked ? "我喜欢的" : "不合口味")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PeachTheme.background, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .duoRightBackButton()
        .task {
            model.attach(api)
            if model.state == .idle { await model.reload() }
            else { await model.reconcileChanges() }
        }
    }

    private var sortIcon: String {
        if !model.filter.sort.supportsDirection { return "shuffle" }
        return model.filter.ascending ? "arrow.up" : "arrow.down"
    }

    private func columns(_ width: CGFloat) -> [GridItem] {
        let count = CatalogGridLayout.columnCount(width: width, density: preferences.density)
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    @ViewBuilder private var empty: some View {
        switch model.state {
        case .loading, .idle: ProgressView("正在读取…")
        case .failed(let error):
            ContentUnavailableView {
                Label("无法读取清单", systemImage: "wifi.exclamationmark")
            } description: { Text(error) } actions: {
                Button("重试") { Task { await model.reload() } }
            }
        case .loaded:
            ContentUnavailableView(liked ? "还没有喜欢的作品" : "还没有标记不合口味的作品",
                                   systemImage: liked ? "heart" : "hand.thumbsdown",
                                   description: Text("在作品详情中标记后会显示在这里。"))
        }
    }
}
