import AVKit
import SwiftUI

/// Keep orientation and the source queue alive across per-video sessions.
/// Each page gets fresh gestures, marks, presentation and decoder state.
struct PlayerView: View {
    let preserveOnExit: Bool
    @StateObject private var orientation = PlaybackOrientation()
    @State private var session: PlayerPresentation
    @State private var queue: PlaybackQueue
    @State private var showsQueue = false
    @State private var refill: Task<Void, Never>?
    @State private var pendingAdvance: Int?
    @State private var refillFailed = false

    init(session: PlayerPresentation, preserveOnExit: Bool = false) {
        self.preserveOnExit = preserveOnExit
        _session = State(initialValue: session)
        _queue = State(initialValue: session.playbackQueue ?? PlaybackQueue(start: session.item))
    }

    private var index: Int { queue.items.firstIndex { $0.id == session.item.id } ?? 0 }

    private var actions: PlayerQueueActions? {
        guard !preserveOnExit, session.item.canPreviewVideo || queue.items.count > 1 || queue.continuation != nil else { return nil }
        return PlayerQueueActions(index: index, count: queue.items.count, hasMore: queue.continuation != nil,
                                  advance: advance, show: { showsQueue = true })
    }

    var body: some View {
        PlayerPage(session: session, model: session.controller, orientation: orientation,
                   preserveOnExit: preserveOnExit, queue: actions, showsQueue: showsQueue)
            .id(session.id)
            .allowsHitTesting(!showsQueue)
            .overlay {
                if showsQueue {
                    PlayerQueuePanel(api: session.api, mixReasons: queue.mixReasons, startMix: startMix,
                                     items: queue.items, currentID: session.item.id,
                                     hasMore: queue.continuation != nil, loading: refill != nil,
                                     failed: refillFailed, loadMore: loadMore, select: select,
                                     close: { showsQueue = false })
                }
            }
            .onChange(of: session.id, initial: true) { _, _ in
                if queue.isMix { enableMixPlayback() }
                if index >= queue.items.count - 3 { loadMore() }
            }
            .onDisappear {
                if queue.isMix { session.controller.onEnded = nil }
                refill?.cancel()
                orientation.restore()
            }
    }

    private func enableMixPlayback() {
        let id = session.id
        session.controller.onEnded = {
            guard session.id == id, queue.isMix, !session.controller.isPiPActive else { return }
            advance(1)
        }
    }

    private func startMix(_ mix: PlaybackQueue) {
        guard mix.items.first?.id == session.item.id else { return }
        refill?.cancel()
        pendingAdvance = nil
        refillFailed = false
        queue = mix
        session.playbackQueue = mix
        enableMixPlayback()
        showsQueue = false
        session.message = "Mix 已开启，接下来自动播放 \(mix.items.count - 1) 部相似作品"
    }

    private func select(_ item: PeachItem) {
        showsQueue = false
        pendingAdvance = nil
        guard item.id != session.item.id, !session.controller.isPiPActive else { return }
        let muted = session.controller.isMuted
        if queue.isMix { session.controller.onEnded = nil }
        session.close()
        let next = PlayerPresentation.regular(item: item, api: session.api, queue: queue)
        next.controller.setMuted(muted)
        session = next
    }

    private func advance(_ delta: Int) {
        let target = index + delta
        if queue.items.indices.contains(target) {
            select(queue.items[target])
        } else if delta > 0, queue.continuation != nil {
            pendingAdvance = session.item.id
            loadMore()
        }
    }

    private func loadMore() {
        guard refill == nil, queue.continuation != nil else { return }
        refillFailed = false
        refill = Task {
            defer { refill = nil }
            let count = queue.items.count
            do {
                while queue.items.count == count, let filter = queue.continuation {
                    let page = try await session.api.items(filter, offset: queue.offset, limit: 60)
                    try Task.checkCancellation()
                    queue.append(page, limit: 60)
                }
                session.playbackQueue = queue
                if pendingAdvance == session.item.id, index + 1 < queue.items.count {
                    select(queue.items[index + 1])
                }
                pendingAdvance = nil
            } catch {
                guard !Task.isCancelled else { return }
                refillFailed = true
                if pendingAdvance == session.item.id {
                    pendingAdvance = nil
                    session.message = "队列加载失败，请再试一次"
                }
            }
        }
    }
}

private struct PlayerPage: View {
    private enum PlaybackFeedback: Equatable {
        case toggle
        case seek(seconds: Int, forward: Bool)
    }

    @ObservedObject var session: PlayerPresentation
    @ObservedObject var model: PlaybackController
    @ObservedObject var orientation: PlaybackOrientation
    let preserveOnExit: Bool
    let queue: PlayerQueueActions?
    let showsQueue: Bool
    private var item: PeachItem { session.item }
    private var api: PeachAPI { session.api }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @EnvironmentObject private var preferences: Preferences
    @State private var toast: String?
    @State private var undoAction: SingleUseAction?
    @State private var toastID = UUID()
    @State private var feedbackBusy = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var level: PlayerLevel?
    @State private var gestureFeedback: String?
    @State private var feedbackID = UUID()
    @State private var feedback: PlaybackFeedback?
    @State private var feedbackTask: Task<Void, Never>?
    @State private var tapSequence = PlaybackTapSequence()
    @State private var singleTapTask: Task<Void, Never>?
    @State private var skipAnchor = 0.0
    @State private var controls = PlayerControlsVisibility()
    @State private var screenScrubOrigin: Double?
    @State private var dismissOffset: CGFloat = 0
    @State private var marks: [ClimaxMark] = []

    private var fullscreen: Bool { verticalSizeClass == .compact && !preserveOnExit }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.hasVideoSurface {
                SessionVideoSurface(session: session).ignoresSafeArea().offset(y: dismissOffset)
                screenGestures.ignoresSafeArea()
            }

            switch model.phase {
            case .preparing:
                loading
            case .failed(let message):
                failure(message)
            case .ready:
                EmptyView()
            }

            if model.isBoosting {
                Text("2×").font(.headline.monospacedDigit()).foregroundStyle(.white)
                    .padding(12).background(.black.opacity(0.6), in: Capsule()).allowsHitTesting(false)
            }
            if preserveOnExit, let gestureFeedback {
                Text(gestureFeedback).font(.headline).foregroundStyle(.white)
                    .padding(16).background(.black.opacity(0.5), in: Capsule())
                    .allowsHitTesting(false)
            }
            if let level {
                level.hud
            } else if !preserveOnExit, model.phase == .ready, model.seekPreview == nil {
                playbackFeedback
            }
            PlayerControls(session: session, model: model, orientation: orientation, visibility: $controls,
                           fullscreen: fullscreen, preserveOnExit: preserveOnExit, queue: queue,
                           keepVisibleDuringWallScrub: screenScrubOrigin != nil,
                           marks: marks, feedbackBusy: feedbackBusy, onClose: closePlayer,
                           onRecord: {
                               let position = model.climaxPosition
                               Task { await recordClimax(at: position) }
                           }, onRotate: {
                               model.endBoost()
                               orientation.toggle { showToast("屏幕切换失败：\($0)") }
                           }, onPiP: { session.startPiP() })
                .opacity(showsQueue ? 0 : 1)
                .offset(y: dismissOffset)
        }
        .overlay(alignment: .bottom) {
            if let toast { ToastBar(message: toast, undo: undoAction).padding(20) }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await model.activate()
        }
        .onAppear {
            marks = ClimaxMarks.local.list(origin: api.baseURL, item: item)
            session.appear()
            session.onPiPStarted = { dismiss() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                level = nil
                screenScrubOrigin = nil; dismissOffset = 0
                resetTapSequence()
                feedbackTask?.cancel()
                feedback = nil
            }
            model.setActive(phase == .active)
        }
        .onDisappear {
            resetTapSequence()
            feedbackTask?.cancel()
            session.disappear(keepPlayback: preserveOnExit)
        }
        .onChange(of: session.message) { _, message in if let message { showToast(message) } }
        .onChange(of: model.isScrubbing) { _, scrubbing in
            if scrubbing { resetTapSequence() }
        }
        .onChange(of: fullscreen) { _, _ in controls.show() }
        .onChange(of: showsQueue) { _, open in
            if !open { controls.show() }
        }
        .onChange(of: model.isPlaying) { _, playing in
            guard preserveOnExit, playing else { return }
            withAnimation(.easeInOut(duration: 0.2)) { controls.visible = false }
        }
    }

    private var screenGestures: some View {
        GeometryReader { geometry in
            screenGestureLayer(width: geometry.size.width)
        }
    }

    private func screenGestureLayer(width: CGFloat) -> some View {
        let dragScale: Double = preserveOnExit ? 0.5 : 0.05
        let forwardCoeff = preferences.swipeSeekForward
        let backwardCoeff = preferences.swipeSeekBackward
        let timeForDrag: (CGFloat, Double) -> Double = { dx, origin in
            SwipeSeekSensitivity.targetTime(
                origin: origin,
                dx: Double(dx),
                width: Double(max(1, width)),
                duration: model.duration,
                baseScale: dragScale,
                forwardCoefficient: forwardCoeff,
                backwardCoefficient: backwardCoeff
            )
        }
        var overlay = MediaGestureOverlay(
            onTap: { toggleControls() },
            onDoubleTap: { fraction in showGesture(model.doubleTap(at: Double(fraction))) },
            onSeekChanged: { dx in
                if let origin = screenScrubOrigin { model.previewSeek(timeForDrag(dx, origin)) }
            },
            onSeekEnded: { dx in
                guard let origin = screenScrubOrigin else { return }
                screenScrubOrigin = nil
                model.endScrubbing(at: timeForDrag(dx, origin))
                if fullscreen { controls.show() }
            },
            allowsHorizontalSeek: session.allowsScreenScrubbing && model.phase == .ready && model.duration > 0,
            onSeekBegan: {
                guard !model.isScrubbing else { return }
                resetTapSequence()
                screenScrubOrigin = model.currentTime
                model.beginScrubbing(pausesPlayback: preserveOnExit)
                model.previewSeek(model.currentTime)
                if fullscreen { controls.show() }
            },
            onSeekCancelled: {
                guard screenScrubOrigin != nil else { return }
                screenScrubOrigin = nil
                model.cancelScrubbing()
                if fullscreen { controls.show() }
            },
            onHoldBegan: { resetTapSequence(); model.beginBoost() }, onHoldEnded: { model.endBoost() },
            allowsDownwardDismiss: !preserveOnExit && !orientation.landscape && verticalSizeClass != .compact,
            onDismissChanged: { offset in
                if dismissOffset == 0 { resetTapSequence() }
                dismissOffset = offset
            },
            onDismissEnded: { close in
                if close { closePlayer() }
                else { withAnimation(.snappy) { dismissOffset = 0 } }
            }
        )
        overlay.onLevel = { value in
            if level == nil { resetTapSequence() }
            if value?.control == .volume, value?.value != nil, model.isMuted { model.setMuted(false) }
            level = value
        }
        if !preserveOnExit {
            overlay.onTimedTap = { fraction, timestamp in handleTimedTap(fraction, timestamp) }
            overlay.holdDuration = 0.25
        }
        return overlay
            .accessibilityElement()
            .accessibilityLabel("视频画面")
            .accessibilityAction(named: "播放或暂停") { model.togglePlayback() }
            .accessibilityAction(named: "前进 10 秒") { model.skip(by: 10) }
            .accessibilityAction(named: "后退 10 秒") { model.skip(by: -10) }
    }

    private var playbackFeedback: some View {
        GeometryReader { geometry in
            let center = geometry.size.width / 2
            if model.isPausedByUser || feedback == .toggle {
                feedbackSymbol(model.isPausedByUser ? "pause.fill" : "play.fill")
                    .position(x: center, y: geometry.size.height / 2)
            }
            if case .seek(let seconds, let forward) = feedback {
                Text(seconds > 0 ? "+\(seconds)" : "\(seconds)")
                    .font(.system(size: 18, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                .position(x: geometry.size.width * (forward ? 0.875 : 0.125), y: geometry.size.height / 2)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func feedbackSymbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 42, weight: .semibold)).foregroundStyle(.white)
    }

    private func handleTimedTap(_ fraction: CGFloat, _ timestamp: TimeInterval) {
        guard !model.isScrubbing else { return }
        singleTapTask?.cancel()
        switch tapSequence.register(PlaybackTap.action(at: Double(fraction)), at: timestamp) {
        case .wait(let deadline, let showPreviousSingle):
            if showPreviousSingle { toggleControls() }
            singleTapTask = Task { @MainActor in
                let delay = max(0, deadline - ProcessInfo.processInfo.systemUptime)
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                tapSequence.finishSingle()
                singleTapTask = nil
                toggleControls()
            }
        case .togglePlayback:
            if fullscreen { controls.noteActivity() }
            model.togglePlayback()
            showPlaybackFeedback(.toggle)
        case .seek(let offset, let startsSequence):
            if fullscreen { controls.noteActivity() }
            if startsSequence { skipAnchor = model.currentTime }
            // Seek callbacks may still be reporting the old position during rapid taps.
            model.seek(to: skipAnchor + offset, interactive: true)
            let seconds = Int((model.currentTime - skipAnchor).rounded())
            showPlaybackFeedback(.seek(seconds: seconds, forward: offset > 0))
        }
    }

    private func resetTapSequence() {
        singleTapTask?.cancel()
        singleTapTask = nil
        tapSequence.finishSingle()
    }

    private func toggleControls() {
        guard fullscreen || preserveOnExit else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            controls.visible.toggle()
            controls.noteActivity()
        }
    }

    private func showPlaybackFeedback(_ value: PlaybackFeedback) {
        feedbackTask?.cancel()
        feedback = value
        feedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            feedback = nil
        }
    }

    private var loading: some View {
        VStack(spacing: 14) {
            ProgressView().tint(PeachTheme.coral).scaleEffect(1.2)
            Text("正在连接播放源…").font(.subheadline).foregroundStyle(.white.opacity(0.65))
            Text(item.displayNumber.isEmpty ? item.title : item.displayNumber)
                .font(.caption.monospaced())
                .foregroundStyle(.white.opacity(0.35))
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34))
                .foregroundStyle(PeachTheme.coral)
            Text("无法播放")
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
            if !preserveOnExit {
                Button("从头重试") { Task { await model.retryFromBeginning() } }
                    .buttonStyle(.borderedProminent)
                    .tint(PeachTheme.coral)
                Button("关闭", action: closePlayer)
                    .foregroundStyle(.white)
            } else {
                Button("关闭") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(PeachTheme.coral)
            }
        }
    }

    private func closePlayer() {
        if !preserveOnExit { session.close() }
        dismiss()
    }

    private func recordClimax(at position: Double?) async {
        guard !feedbackBusy else { return }
        feedbackBusy = true
        defer { feedbackBusy = false }
        do {
            let (count, mark) = try await ClimaxMarks.local.record(api: api, item: item, at: position)
            marks = ClimaxMarks.local.list(origin: api.baseURL, item: item)
            showToast("已记录 · \(count)", undo: {
                Task {
                    do {
                        _ = try await ClimaxMarks.local.undo(api: api, item: item, mark: mark)
                        marks = ClimaxMarks.local.list(origin: api.baseURL, item: item)
                        showToast("已撤销本次记录")
                    } catch { showToast("撤销失败：\(error.localizedDescription)") }
                }
            })
        } catch { showToast("记录失败：\(error.localizedDescription)") }
    }

    private func showToast(_ message: String, undo: (() -> Void)? = nil) {
        let token = UUID(); toastID = token; toast = message
        undoAction = undo.map { SingleUseAction($0) }
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toastID == token { toast = nil; undoAction = nil }
        }
    }

    private func showGesture(_ message: String) {
        let identifier = UUID()
        feedbackID = identifier
        gestureFeedback = message
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if feedbackID == identifier { gestureFeedback = nil }
        }
    }

}

final class PlayerLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
