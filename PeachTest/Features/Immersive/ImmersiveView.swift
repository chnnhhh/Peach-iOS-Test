import SwiftUI

struct ImmersiveView: View {
    let api: PeachAPI
    let filter: LibraryFilter
    var startID: Int?
    var queue: [PeachItem]?
    var queueContinuation: LibraryFilter?
    var truncated = false
    @State private var mix: PlaybackQueue?

    @Environment(\.dismiss) private var dismiss
    @State private var items: [PeachItem] = []
    @State private var currentID: Int?
    @State private var showsQueue = false
    @State private var muted = false
    @State private var loading = true
    @State private var error: String?
    @State private var loadMoreError: String?
    @State private var pagination = ImmersivePagination()
    @State private var refillTask: Task<Void, Never>?
    @State private var pendingAdvanceFrom: Int?
    @State private var toast: String?
    @State private var undoAction: SingleUseAction?
    @State private var toastID = UUID()
    @State private var detailItem: PeachItem?
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var controls = PlayerControlsVisibility()
    @State private var fullscreenFeedbackBusy = false
    @StateObject private var orientation = PlaybackOrientation()
    @State private var rotationAnchor: Int?
    @State private var activePresentation: PlayerPresentation?
    @State private var seekBarHeight: CGFloat = 0

    private var fullscreen: Bool { verticalSizeClass == .compact }

    @EnvironmentObject private var preferences: Preferences
    @State private var confirmedPlayback = false

    var body: some View {
        if preferences.sfw && !confirmedPlayback {
            ContentUnavailableView {
                Label("SFW 模式已开启", systemImage: "eye.slash")
            } description: {
                Text("进入沉浸模式后，视频会自动播放。")
            } actions: {
                Button("继续播放") { confirmedPlayback = true }
                    .buttonStyle(.borderedProminent)
                Button("返回") { dismiss() }
                    .accessibilityIdentifier("sfw.cancelPlayback")
            }
            .tint(PeachTheme.coral)
            .duoRightBackButton(icon: "xmark", label: "关闭", alwaysUseRight: true) { dismiss() }
        } else {
            player
        }
    }

    private var player: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if loading {
                ProgressView("加载内容").tint(PeachTheme.coral).foregroundStyle(.white)
            } else if let error {
                VStack(spacing: 16) {
                    Text(error).foregroundStyle(.white.opacity(0.7))
                    Button("关闭") { dismiss() }.buttonStyle(.borderedProminent).tint(PeachTheme.coral)
                }.padding(30)
            } else {
                GeometryReader { safeArea in
                    pager(insets: safeArea.safeAreaInsets).ignoresSafeArea()
                }
            }
            if !fullscreen {
                if !showsQueue && controls.visible { closeButton }
            } else if !showsQueue, detailItem == nil, let session = activePresentation, session.item.id == currentID {
                PlayerControls(session: session, model: session.controller, orientation: orientation, visibility: $controls,
                               fullscreen: true, queue: queueActions, pausesFullscreenPlaybackWhileDragging: true,
                               marks: ClimaxMarks.local.list(origin: api.baseURL, item: session.item),
                               feedbackBusy: fullscreenFeedbackBusy, onClose: { dismiss() },
                               onRecord: { recordFullscreenClimax(session) },
                               onRotate: { rotate { showToast("屏幕切换失败：\($0)") } },
                               onPiP: { startPiP(session) })
                    .onChange(of: session.message) { _, message in if let message { showToast(message) } }
            }
            if let toast {
                ToastBar(message: toast, undo: undoAction)
                    .padding(.horizontal, 20).padding(.top, 68)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            if let loadMoreError {
                VStack {
                    Spacer()
                    Button {
                        requestRefill(force: true)
                    } label: {
                        Label("继续加载失败，点此重试", systemImage: "arrow.clockwise")
                            .font(.caption).padding(12).background(.black.opacity(0.8), in: Capsule())
                    }
                    .foregroundStyle(.white).padding(.bottom, 160)
                    .accessibilityHint(loadMoreError)
                }
            }
        }
        .allowsHitTesting(!showsQueue)
        .overlay {
            if showsQueue, let currentID {
                PlayerQueuePanel(api: api, mixReasons: mix?.mixReasons, startMix: startMix,
                                 items: items, currentID: currentID, hasMore: canRefill,
                                 loading: pagination.loading, failed: loadMoreError != nil,
                                 loadMore: { requestRefill(force: true) },
                                 select: { item in
                                     pendingAdvanceFrom = nil
                                     self.currentID = item.id
                                     showsQueue = false
                                 }, close: { showsQueue = false })
            }
        }
        .background(PlaybackWindowAnchor(orientation: orientation).allowsHitTesting(false))
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task { await load() }
        .onChange(of: currentID) { _, _ in
            pendingAdvanceFrom = nil
            controls.show()
            requestRefill()
        }
        .onChange(of: fullscreen) { _, _ in controls.show() }
        .onChange(of: showsQueue) { _, open in if !open { controls.show() } }
        .onChange(of: detailItem?.id) { _, _ in controls.show() }
        .onDisappear { refillTask?.cancel(); orientation.restore(); activePresentation = nil }
        .environmentObject(orientation)
        .sheet(item: $detailItem) { item in
            NavigationStack {
                ItemDetailView(item: item, api: api, activeTags: filter.advanced.tags, source: items)
                    .navigationDestination(for: EntityRoute.self) { route in
                        EntityDetailView(api: api, kind: route.kind, name: route.name, selectedTag: route.tag)
                    }
                    .navigationDestination(for: PeachItem.self) { next in
                        ItemDetailView(item: next, api: api)
                    }
            }.preferredColorScheme(.dark)
        }
    }

    private func pager(insets: EdgeInsets) -> some View {
        GeometryReader { viewport in
            ScrollViewReader { reader in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            ImmersivePage(api: api, item: item,
                                          isActive: currentID == item.id && detailItem == nil,
                                          controls: $controls, muted: $muted, fullscreen: fullscreen,
                                          showsQueue: showsQueue, insets: insets,
                                          onEnded: { if currentID == item.id { advance(1) } },
                                          onOpenDetail: { detailItem = item },
                                          onFeedback: { kind, count, mark in feedback(kind, item: item, count: count, mark: mark) },
                                          onAdvance: { advance($0) },
                                          onPresent: { activePresentation = $0 })
                                .frame(width: viewport.size.width, height: viewport.size.height)
                                .clipped()
                                .id(item.id)
                        }
                    }.scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: Binding(get: { currentID }, set: { value in
                    if rotationAnchor == nil, let value { currentID = value }
                }), anchor: .top)
                .scrollIndicators(.hidden)
                .clipped()
                .onChange(of: viewport.size) { _, _ in
                    guard let id = rotationAnchor ?? currentID else { return }
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { reader.scrollTo(id, anchor: .top) }
                    rotationAnchor = nil
                }
                .onPreferenceChange(ImmersiveSeekBarHeight.self) { seekBarHeight = $0 }
            }
            .overlay(alignment: .bottomTrailing) {
                if !fullscreen, controls.visible, !showsQueue, detailItem == nil, let session = activePresentation,
                   session.item.id == currentID {
                    HStack(spacing: 0) {
                        PlayerTransport(model: session.controller, queue: queueActions,
                                        onInteraction: { controls.noteActivity() })
                            .padding(.horizontal, 5)
                            .playerGlass(Capsule())
                        Spacer(minLength: 0)
                        ImmersiveModeControls(session: session, landscape: orientation.landscape,
                                              onInteraction: { controls.noteActivity() },
                                              onPiP: { startPiP(session) },
                                              onRotate: { onError in rotate(onError: onError) })
                    }
                    .padding(.leading, insets.leading + 16)
                    .padding(.trailing, insets.trailing + 16)
                    .padding(.bottom, insets.bottom + 16 + seekBarHeight)
                }
            }
        }
    }

    private func rotate(onError: @escaping (String) -> Void) {
        activePresentation?.controller.endBoost()
        let targetLandscape = !orientation.landscape
        if targetLandscape != fullscreen { rotationAnchor = currentID }
        orientation.toggle { message in
            rotationAnchor = nil
            onError(message)
        }
    }

    private func startPiP(_ session: PlayerPresentation) {
        session.playbackQueue = mix ?? PlaybackQueue(start: session.item, source: items)
        session.message = nil
        session.startPiP()
    }

    private func recordFullscreenClimax(_ session: PlayerPresentation) {
        guard !fullscreenFeedbackBusy else { return }
        let position = session.controller.climaxPosition
        fullscreenFeedbackBusy = true
        Task {
            defer { fullscreenFeedbackBusy = false }
            do {
                let (count, mark) = try await ClimaxMarks.local.record(api: api, item: session.item, at: position)
                feedback("o", item: session.item, count: count, mark: mark)
            } catch {
                showToast("写入失败：\(error.localizedDescription)")
            }
        }
    }

    private var closeButton: some View {
        ZStack(alignment: .topLeading) {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    PlayerQueueButton(queue: queueActions)
                    if let session = activePresentation, session.item.id == currentID {
                        PlayerStatus(model: session.controller)
                        PlayerSpecs(model: session.controller).shadow(color: .black, radius: 3)
                    }
                }
                .padding(.leading, 18)
                .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .duoRightBackButton(icon: "xmark", label: "关闭", alwaysUseRight: true) { dismiss() }
    }

    private var canRefill: Bool {
        mix == nil && (queue == nil || queueContinuation != nil) && !pagination.exhausted
    }

    private func startMix(_ queue: PlaybackQueue) {
        guard queue.items.first?.id == currentID else { return }
        refillTask?.cancel()
        pendingAdvanceFrom = nil
        loadMoreError = nil
        mix = queue
        items = queue.items
        showsQueue = false
        showToast("Mix 已开启，接下来自动播放 \(items.count - 1) 部相似作品")
    }

    private var queueActions: PlayerQueueActions {
        PlayerQueueActions(index: items.firstIndex { $0.id == currentID } ?? 0,
                           count: items.count, hasMore: canRefill,
                           advance: advance, show: { showsQueue = true })
    }

    private func advance(_ delta: Int) {
        guard let currentID, let index = items.firstIndex(where: { $0.id == currentID }) else { return }
        let next = min(max(0, index + delta), items.count - 1)
        if next == index {
            if delta > 0, canRefill {
                pendingAdvanceFrom = currentID
                requestRefill()
            }
            return
        }
        pendingAdvanceFrom = nil
        withAnimation(.easeInOut(duration: 0.2)) { self.currentID = items[next].id }
    }

    private func appendPage() async throws {
        guard pagination.begin() else { return }
        var sample = queueContinuation ?? filter
        if queueContinuation == nil {
            sample.sort = .seed
            sample.seed = pagination.seed
        }
        do {
            let page = try await api.items(sample, offset: pagination.offset, limit: 60)
            try Task.checkCancellation()
            guard mix == nil else { throw CancellationError() }
            let end = pagination.offset + page.items.count
            let total = page.hasMore.map { $0 ? end + 1 : end } ?? page.total ?? (end + (page.items.count == 60 ? 1 : 0))
            pagination.finish(received: page.items.count, total: total)
            var known = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter {
                $0.canPreviewVideo && known.insert($0.id).inserted
            })
        } catch {
            pagination.fail()
            throw error
        }
    }

    private func requestRefill(force: Bool = false) {
        guard !pagination.loading else { return }
        refillTask = Task { await refillIfNeeded(force: force) }
    }

    private func refillIfNeeded(force: Bool) async {
        guard !loading, canRefill, !pagination.loading,
              let currentID, let index = items.firstIndex(where: { $0.id == currentID }),
              force || index >= items.count - 3 else { return }
        loadMoreError = nil
        do {
            let previousCount = items.count
            while (index >= items.count - 3 || items.count == previousCount), !pagination.exhausted {
                try await appendPage()
            }
            if pendingAdvanceFrom == self.currentID, let nextIndex = items.firstIndex(where: { $0.id == pendingAdvanceFrom }),
               nextIndex + 1 < items.count {
                pendingAdvanceFrom = nil
                withAnimation(.easeInOut(duration: 0.2)) { self.currentID = items[nextIndex + 1].id }
            }
        } catch is CancellationError {
            return
        } catch let failure {
            loadMoreError = failure.localizedDescription
            PeachRuntimeLogger.shared.log(
                "沉浸模式补充列表失败: \(failure.localizedDescription)",
                level: .error,
                category: "immersive",
                source: "ImmersiveView"
            )
        }
    }

    private func load() async {
        loading = true
        defer { loading = false; requestRefill() }
        if let queue {
            guard let first = queue.first(where: \.canPreviewVideo) else {
                error = "当前队列没有可直接播放的内容"
                return
            }
            items = PlaybackQueue(start: first, source: queue).items
            if truncated { showToast("Peach 仅返回前 200 部，当前可播放 \(items.count) 部") }
            if queueContinuation != nil { pagination.finish(received: queue.count, total: Int.max) }
            currentID = items.contains(where: { $0.id == startID }) ? startID : first.id
            return
        }
        do {
            repeat { try await appendPage() } while items.isEmpty && !pagination.exhausted
            if let startID, !items.contains(where: { $0.id == startID }) {
                let start = try await api.item(id: startID)
                if start.canPreviewVideo { items.insert(start, at: 0) }
            }
            guard !items.isEmpty else { error = "当前筛选下没有可直接播放的内容"; return }
            currentID = items.contains(where: { $0.id == startID }) ? startID : items.first?.id
        } catch is CancellationError {
            return
        } catch let failure {
            error = failure.localizedDescription
            PeachRuntimeLogger.shared.log(
                "沉浸模式初始化加载失败: \(failure.localizedDescription)",
                level: .error,
                category: "immersive",
                source: "ImmersiveView"
            )
        }
    }

    private func feedback(_ kind: String, item: PeachItem, count: Int, mark: ClimaxMark?) {
        let id = item.id
        if kind == "o", let index = items.firstIndex(where: { $0.id == id }) {
            items[index] = items[index].replacing(oCount: count)
        }
        switch kind {
        case "o":
            showToast("已记一次高潮 · \(count)", undo: {
                Task {
                    do {
                        let count = try await ClimaxMarks.local.undo(api: api, item: item, mark: mark)
                        if let index = items.firstIndex(where: { $0.id == id }) {
                            items[index] = items[index].replacing(oCount: count)
                        }
                        showToast("已撤销")
                    } catch let failure {
                        if let fresh = try? await api.item(id: id), let index = items.firstIndex(where: { $0.id == id }) {
                            items[index] = fresh
                        }
                        showToast("撤销结果未确认：\(failure.localizedDescription)")
                    }
                }
            })
        case "seen": showToast("已更新看过状态")
        case "dislike": showToast("已更新不合口味状态")
        default: showToast(kind)
        }
    }

    private func showToast(_ message: String, undo: (() -> Void)? = nil) {
        let identifier = UUID()
        toastID = identifier
        toast = message
        undoAction = undo.map { SingleUseAction($0) }
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toastID == identifier { toast = nil; undoAction = nil }
        }
    }
}

private struct ImmersiveSeekBarHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Keep mode buttons out of the ScrollView's paging and video gesture hit-testing.
private struct ImmersiveModeControls: View {
    @ObservedObject var session: PlayerPresentation
    let landscape: Bool
    let onInteraction: () -> Void
    let onPiP: () -> Void
    let onRotate: (@escaping (String) -> Void) -> Void
    @State private var modeError: String?

    var body: some View {
        HStack(spacing: 12) {
            modeButton("pip.enter", "小窗", action: onPiP)
            modeButton(landscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       landscape ? "返回竖屏" : "横屏全屏") {
                session.controller.endBoost()
                onRotate { modeError = "屏幕切换失败：\($0)" }
            }
        }
        .onChange(of: session.message) { _, message in if let message { modeError = message } }
        .alert("播放模式切换失败", isPresented: Binding(get: { modeError != nil }, set: { if !$0 { modeError = nil } })) {
            Button("好", role: .cancel) { modeError = nil }
        } message: {
            Text(modeError ?? "")
        }
    }

    private func modeButton(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            onInteraction()
            PeachRuntimeLogger.shared.log("随机连播点击\(label) id=\(session.item.id)",
                                          level: .info, category: "immersive", source: "ImmersiveModeControls")
            action()
        } label: {
            Image(systemName: name).frame(width: 44, height: 44).foregroundStyle(.white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

private struct ImmersivePage: View {
    let api: PeachAPI
    let item: PeachItem
    let isActive: Bool
    @Binding var controls: PlayerControlsVisibility
    @Binding var muted: Bool
    let fullscreen: Bool
    let showsQueue: Bool
    let insets: EdgeInsets
    let onEnded: () -> Void
    let onOpenDetail: () -> Void
    let onFeedback: (String, Int, ClimaxMark?) -> Void
    let onAdvance: (Int) -> Void
    let onPresent: (PlayerPresentation) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var preferences: Preferences
    @StateObject private var controller: PlaybackController
    @StateObject private var presentation: PlayerPresentation
    @Environment(\.dismiss) private var dismiss
    @State private var detail: PeachItem?
    @State private var busy = false
    @State private var localCount: Int?
    @State private var marks: [ClimaxMark] = []
    @State private var level: PlayerLevel?
    @State private var seekOrigin = 0.0
    @State private var gestureFeedback: String?
    @State private var feedbackID = UUID()

    init(api: PeachAPI, item: PeachItem, isActive: Bool,
         controls: Binding<PlayerControlsVisibility>, muted: Binding<Bool>, fullscreen: Bool,
         showsQueue: Bool, insets: EdgeInsets,
         onEnded: @escaping () -> Void, onOpenDetail: @escaping () -> Void,
         onFeedback: @escaping (String, Int, ClimaxMark?) -> Void, onAdvance: @escaping (Int) -> Void,
         onPresent: @escaping (PlayerPresentation) -> Void) {
        self.api = api; self.item = item; self.isActive = isActive
        self.insets = insets
        self.onPresent = onPresent
        _controls = controls
        _muted = muted
        self.fullscreen = fullscreen
        self.showsQueue = showsQueue
        self.onEnded = onEnded; self.onOpenDetail = onOpenDetail
        self.onFeedback = onFeedback; self.onAdvance = onAdvance
        let controller = PlaybackController(api: api, item: item)
        _controller = StateObject(wrappedValue: controller)
        _presentation = StateObject(wrappedValue: PlayerPresentation(api: api, item: item, controller: controller))
    }

    private var current: PeachItem { detail ?? item }
    private var authorLine: String {
        let names = current.performers.prefix(3).joined(separator: "、")
        if !names.isEmpty { return names + (current.performers.count > 3 ? " 等 \(current.performers.count) 人" : "") }
        return current.creator ?? current.studio ?? "未归属"
    }
    private var playbackActive: Bool { isActive && scenePhase == .active }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if controller.hasVideoSurface {
                    SessionVideoSurface(session: presentation)
                        .allowsHitTesting(false)
                } else if !isActive {
                    RemoteImage(url: api.coverURL(code: current.coverKey.isEmpty ? current.displayNumber : current.coverKey))
                        .blur(radius: 12).overlay(Color.black.opacity(0.55))
                }
                if playbackActive {
                    MediaGestureOverlay(
                        onTouchBegan: { controls.noteActivity() },
                        onTap: {
                            guard controller.phase == .ready, !controller.isScrubbing else { return }
                            withAnimation(.easeInOut(duration: 0.18)) {
                                controls.toggle()
                            }
                        },
                        onDoubleTap: { showGesture(controller.doubleTap(at: Double($0))) },
                        onSeekChanged: { dx in
                            let target = SwipeSeekSensitivity.targetTime(
                                origin: seekOrigin,
                                dx: Double(dx),
                                width: Double(max(geometry.size.width, 1)),
                                duration: controller.duration,
                                baseScale: 1.0,
                                forwardCoefficient: preferences.swipeSeekForward,
                                backwardCoefficient: preferences.swipeSeekBackward
                            )
                            controller.previewSeek(target)
                        },
                        onSeekEnded: { dx in
                            let target = SwipeSeekSensitivity.targetTime(
                                origin: seekOrigin,
                                dx: Double(dx),
                                width: Double(max(geometry.size.width, 1)),
                                duration: controller.duration,
                                baseScale: 1.0,
                                forwardCoefficient: preferences.swipeSeekForward,
                                backwardCoefficient: preferences.swipeSeekBackward
                            )
                            controller.endScrubbing(at: target)
                            controls.show()
                        },
                        onSeekBegan: {
                            seekOrigin = controller.currentTime
                            controller.beginScrubbing()
                            controls.show()
                        },
                        onSeekCancelled: {
                            controller.cancelScrubbing()
                            controls.show()
                        },
                        onHoldBegan: { controller.beginBoost() }, onHoldEnded: { controller.endBoost() },
                        allowsPaging: true,
                        onLevel: { value in
                            if value?.control == .volume, value?.value != nil, controller.isMuted { controller.setMuted(false) }
                            level = value
                        }
                    )
                    .accessibilityElement().accessibilityLabel("视频画面")
                    .accessibilityAction(named: "播放或暂停") { controller.togglePlayback() }
                    .accessibilityAction(named: "前进 10 秒") { controller.skip(by: 10) }
                    .accessibilityAction(named: "后退 10 秒") { controller.skip(by: -10) }
                }
                if playbackActive, case .preparing = controller.phase {
                    ProgressView("加载中").tint(PeachTheme.coral).foregroundStyle(.white)
                        .allowsHitTesting(false)
                }
                if isActive, case .failed(let message) = controller.phase {
                    VStack(spacing: 12) {
                        Text(message).font(.footnote).foregroundStyle(.white.opacity(0.7))
                        Button("跳过") { onAdvance(1) }.buttonStyle(.borderedProminent).tint(PeachTheme.coral)
                    }.padding(30)
                }
                if playbackActive, let level {
                    level.hud
                } else if !fullscreen, let target = controller.seekPreview {
                    PlayerHUD.seek(target, from: controller.scrubOrigin, duration: controller.duration)
                }
                if controller.isBoosting {
                    Text("2×").font(.headline.monospacedDigit()).foregroundStyle(.white)
                        .padding(12).background(.black.opacity(0.6), in: Capsule()).allowsHitTesting(false)
                }
                if let gestureFeedback {
                    Text(gestureFeedback).font(.headline).foregroundStyle(.white)
                        .padding(16).background(.black.opacity(0.5), in: Capsule()).allowsHitTesting(false)
                }
                if !fullscreen, controls.visible {
                    VStack(spacing: 0) {
                        Spacer()
                        HStack(alignment: .bottom, spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                Button(action: onOpenDetail) {
                                    Text(current.title).font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(.white).multilineTextAlignment(.leading).lineLimit(2)
                                }.buttonStyle(.plain)
                                Text(authorLine)
                                    .font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            VStack(spacing: 14) {
                                Button {
                                    controls.noteActivity()
                                    controller.setMuted(!controller.isMuted)
                                } label: {
                                    Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                        .frame(width: 44, height: 36).foregroundStyle(.white)
                                }.accessibilityLabel(controller.isMuted ? "打开声音" : "静音")
                                feedbackButton(kind: "dislike", icon: "hand.thumbsdown", active: current.feedback == "dislike", count: nil)
                                feedbackButton(kind: "seen", icon: "eye", active: current.feedback == "seen", count: nil)
                                let climaxCount = localCount ?? current.oCount
                                feedbackButton(kind: "o", icon: climaxCount > 0 ? "flame.fill" : "flame",
                                               active: climaxCount > 0, activeColor: PeachTheme.amber, count: climaxCount)
                            }
                        }.padding(.horizontal, 20).padding(.bottom, 12)
                        if isActive {
                            // The interactive buttons live outside the paging/gesture layer.
                            Color.clear.frame(height: 44).allowsHitTesting(false)
                            PlaybackSeekBar(controller: controller, api: api, item: item,
                                            usesLocalSeekThumbnails: true, marks: marks,
                                            onInteraction: { controls.noteActivity() })
                                .background(GeometryReader { bar in
                                    Color.clear.preference(key: ImmersiveSeekBarHeight.self, value: bar.size.height)
                                })
                                .padding(.horizontal, 20).padding(.bottom, 16)
                        }
                    }
                    .padding(.leading, insets.leading)
                    .padding(.trailing, insets.trailing)
                    .padding(.bottom, insets.bottom)
                    .zIndex(1)
                }
            }
        }
        .autoHidePlayerControls($controls, model: controller,
                                active: playbackActive && !showsQueue && level == nil)
        .onChange(of: controller.phase) { _, phase in
            if isActive && phase != .ready { controls.show() }
        }
        .task(id: playbackActive) {
            level = nil
            guard playbackActive else { return }
            controller.setMuted(muted)
            presentation.appear()
            presentation.onPiPStarted = { dismiss() }
            onPresent(presentation)
            controller.onEnded = onEnded
            await controller.activate()
        }
        .onChange(of: playbackActive) { _, active in
            if active { controller.setMuted(muted) }
            controller.setActive(active)
        }
        .onChange(of: controller.isMuted) { _, value in
            if playbackActive { muted = value }
        }
        .onChange(of: item.oCount, initial: true) { _, count in
            localCount = count
            marks = ClimaxMarks.local.list(origin: api.baseURL, item: item)
        }
        .onDisappear { presentation.disappear() }
        .task(id: item.id) {
            if let fresh = try? await api.item(id: item.id), !Task.isCancelled { detail = fresh }
        }
    }

    private func showGesture(_ message: String) {
        let identifier = UUID(); feedbackID = identifier; gestureFeedback = message
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if feedbackID == identifier { gestureFeedback = nil }
        }
    }

    private func feedbackButton(kind: String, icon: String, active: Bool, activeColor: Color = PeachTheme.coral, count: Int?) -> some View {
        Button {
            guard !busy else { return }
            controls.noteActivity()
            busy = true
            let position = controller.climaxPosition
            Task {
                defer { busy = false }
                do {
                    if kind == "o" {
                        let (count, mark) = try await ClimaxMarks.local.record(api: api, item: item, at: position)
                        localCount = count
                        marks = ClimaxMarks.local.list(origin: api.baseURL, item: item)
                        onFeedback(kind, count, mark)
                    } else {
                        let result = try await api.feedback(id: item.id, kind: kind)
                        if let fresh = try? await api.item(id: item.id) { detail = fresh }
                        onFeedback(kind, result.oCount ?? current.oCount, nil)
                    }
                } catch let failure {
                    onFeedback("写入失败：\(failure.localizedDescription)", current.oCount, nil)
                }
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(active ? activeColor : .white)
                    .frame(width: 46, height: 46)
                    .duoGlass(Circle(), interactive: true)
                if let count {
                    Text("高潮 \(count)").font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .buttonStyle(.plain).disabled(busy)
        .accessibilityLabel(kind == "o" ? "记一次高潮" : kind == "seen" ? "看过" : "不合口味")
    }
}
