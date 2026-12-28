import Foundation

@MainActor
final class LibraryModel: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published private(set) var items: [PeachItem] = []
    @Published private(set) var total = 0
    @Published private(set) var hasMore = false
    @Published private(set) var state: LoadState = .idle
    @Published var filter = LibraryFilter()
    @Published var selectedLibraryID: String = ""

    private let defaults: UserDefaults
    private static let sortKey = "peach.library.sort"
    private static let ascendingKey = "peach.library.ascending"
    private var api: PeachAPI?
    private var tagVersion = 0
    private var recordVersion = 0
    private var playVersion = 0
    private var loadedFilter: LibraryFilter?
    private var paging = false
    private let personal: Bool

    func reconcileChanges() async {
        guard let api else { return }
        let dependsOnPlays = [.played, .fresh].contains(filter.state)
            || filter.advanced.ranges[.plays]?.isEmpty == false
            || [.plays, .played].contains(filter.sort)
        // A change may add a row, change its ordering, or invalidate its
        // membership. Requery compound predicates instead of guessing locally.
        if recordVersion != api.recordVersion || (dependsOnPlays && playVersion != api.playVersion)
            || (tagVersion != api.tagVersion && (filter.advanced.tags.count > 1
                || !filter.advanced.excludedTags.isEmpty || !filter.query.isEmpty)) {
            await reload()
            return
        }
        guard tagVersion != api.tagVersion else { return }
        generation += 1
        total -= api.reconcileTags(&items, since: &tagVersion, filter: filter.tag)
        if items.isEmpty && hasMore || state == .loading { await reload(); return }
        paging = false
    }

    private var generation = 0
    private let pageSize = 60

    init(defaults: UserDefaults = .standard, personalList: CatalogState? = nil) {
        self.defaults = defaults
        personal = personalList != nil
        if let personalList {
            filter = LibraryFilter(javOnly: false, state: personalList, sort: .new)
            return
        }
        let sort = CatalogSort(rawValue: defaults.string(forKey: Self.sortKey) ?? "") ?? .seed
        filter = LibraryFilter(sort: sort, ascending: sort.supportsDirection && defaults.bool(forKey: Self.ascendingKey))
    }

    private func saveOrder() {
        guard !personal else { return }
        defaults.set(filter.sort.rawValue, forKey: Self.sortKey)
        defaults.set(filter.sort.supportsDirection && filter.ascending, forKey: Self.ascendingKey)
    }

    func attach(_ api: PeachAPI) {
        self.api = api
    }

    func select(libraryID: String) async {
        selectedLibraryID = libraryID
        await reload()
    }

    func reload() async {
        guard let api else { return }
        generation += 1
        let current = generation
        filter.libraryID = selectedLibraryID
        let requested = filter
        let versions = (api.tagVersion, api.recordVersion, api.playVersion)
        if loadedFilter != requested {
            items = []
            total = 0
            hasMore = false
        }
        paging = false
        state = .loading
        do {
            // Keep the visible page after editing on a later screen.
            let limit = min(200, max(pageSize, items.count))
            let page = try await api.items(requested, offset: 0, limit: limit)
            guard current == generation else { return }
            items = page.items
            total = page.total ?? page.items.count
            hasMore = !page.items.isEmpty && (page.hasMore ?? (items.count < total))
            loadedFilter = requested
            (tagVersion, recordVersion, playVersion) = versions
            state = .loaded
            PeachRuntimeLogger.shared.log(
                "媒体库加载完成 count=\(items.count) total=\(total) hasMore=\(hasMore)",
                level: .debug,
                category: "library",
                source: "LibraryModel"
            )
        } catch {
            guard current == generation else { return }
            state = .failed(error.localizedDescription)
            PeachRuntimeLogger.shared.log(
                "媒体库加载失败: \(error.localizedDescription)",
                level: .error,
                category: "library",
                source: "LibraryModel"
            )
        }
    }

    func loadMoreIfNeeded(current item: PeachItem) async {
        guard hasMore, !paging, state == .loaded, let api else { return }
        guard let index = items.firstIndex(where: { $0.id == item.id }), index >= items.count - 12 else { return }
        let current = generation
        paging = true
        defer { if current == generation { paging = false } }
        do {
            let page = try await api.items(filter, offset: items.count, limit: pageSize)
            guard current == generation else { return }
            let known = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !known.contains($0.id) })
            hasMore = !page.items.isEmpty && (page.hasMore ?? (items.count < total))
        } catch {
            PeachRuntimeLogger.shared.log(
                "媒体库分页加载失败: \(error.localizedDescription)",
                level: .warning,
                category: "library",
                source: "LibraryModel"
            )
        }
    }

    func clearFilter() async {
        filter = LibraryFilter(libraryID: selectedLibraryID, sort: filter.sort, ascending: filter.ascending, seed: filter.seed)
        await reload()
    }

    func setState(_ state: CatalogState) async {
        filter.state = state
        await reload()
    }

    func setSort(_ sort: CatalogSort) async {
        if filter.sort == sort {
            if sort.supportsDirection { filter.ascending.toggle() }
        } else {
            filter.sort = sort
            filter.ascending = false
        }
        if sort == .seed { filter.seed = Int.random(in: 1...99990) }
        saveOrder()
        await reload()
    }

    func shuffle() async {
        filter.sort = .seed
        filter.seed = Int.random(in: 1...99990)
        saveOrder()
        await reload()
    }

    func applySheet(_ updated: LibraryFilter) async {
        selectedLibraryID = updated.libraryID
        filter = updated
        saveOrder()
        await reload()
    }

    func apply(_ patch: (inout LibraryFilter) -> Void) async {
        patch(&filter)
        filter.libraryID = selectedLibraryID
        await reload()
    }
}
