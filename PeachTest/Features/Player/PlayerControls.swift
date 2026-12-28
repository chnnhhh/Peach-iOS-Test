import SwiftUI

struct PlayerControlsVisibility {
    var visible = true
    private(set) var activity = 0

    mutating func noteActivity() { activity &+= 1 }

    mutating func show() {
        visible = true
        noteActivity()
    }
}

/// Shared player layout. The host owns playback and chooses the actions.
struct PlayerControls: View {
    @ObservedObject var session: PlayerPresentation
    @ObservedObject var model: PlaybackController
    @ObservedObject var orientation: PlaybackOrientation
    @Binding var visibility: PlayerControlsVisibility
    @Environment(\.scenePhase) private var scenePhase
    let fullscreen: Bool
    var preserveOnExit = false
    var queue: PlayerQueueActions?
    var keepVisibleDuringWallScrub = false
    var pausesFullscreenPlaybackWhileDragging = false
    let marks: [ClimaxMark]
    let feedbackBusy: Bool
    let onClose: () -> Void
    let onRecord: () -> Void
    let onRotate: () -> Void
    let onPiP: () -> Void

    private var item: PeachItem { session.item }
    private var api: PeachAPI { session.api }
    private var interacting: Bool { model.isScrubbing || model.isBoosting }

    private var showsChrome: Bool {
        if preserveOnExit { return visibility.visible || keepVisibleDuringWallScrub }
        return !fullscreen || visibility.visible || model.isScrubbing
    }

    private var hideAfterActivity: Int? {
        guard fullscreen, visibility.visible, !interacting, scenePhase == .active else { return nil }
        return visibility.activity
    }

    var body: some View {
        let activity = hideAfterActivity
        Group {
            if showsChrome {
                chrome.transition(.opacity)
            }
        }
        .task(id: activity) {
            guard let activity else { return }
            do { try await Task.sleep(for: .seconds(5)) }
            catch { return }
            guard !Task.isCancelled, visibility.activity == activity, !interacting else { return }
            withAnimation(.easeInOut(duration: 0.18)) { visibility.visible = false }
        }
    }

    private func interaction() {
        if fullscreen { visibility.show() }
    }

    private var chrome: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                DuoGlassCircleButton(
                    icon: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    label: model.isMuted ? "打开声音" : "静音",
                    size: 44,
                    fontSize: 15
                ) {
                    interaction()
                    model.setMuted(!model.isMuted)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayNumber.isEmpty ? item.title : item.displayNumber)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .lineLimit(1)
                    PlayerSpecs(model: model)
                }.shadow(color: .black, radius: 3)
                Spacer(minLength: 0)
                if fullscreen { PlayerStatus(model: model).fixedSize() }
                if let queue {
                    PlayerQueueButton(queue: queue)
                        .disabled(model.isScrubbing)
                }
                DuoGlassCircleButton(
                    icon: "xmark",
                    label: "关闭播放",
                    size: 44,
                    fontSize: 16,
                    action: onClose
                )
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .background(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.64), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 116)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if !fullscreen {
                PlayerStatus(model: model)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
            }

            Spacer()

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    transport.fixedSize()
                    timeline.frame(minWidth: 310)
                    playbackActions.fixedSize()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .playerGlass(Capsule())

                VStack(spacing: 0) {
                    timeline.padding(.horizontal, 12)
                    HStack(spacing: 0) {
                        transport
                        Spacer(minLength: 0)
                        playbackActions
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
                .playerGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .overlay {
            if let target = model.seekPreview {
                PlayerHUD.seek(target, from: model.scrubOrigin, duration: model.duration)
            }
        }
    }

    private var timeline: some View {
        PlaybackSeekBar(controller: model, api: api, item: item, inlineTimes: true,
                        usesLocalSeekThumbnails: fullscreen || !preserveOnExit,
                        marks: fullscreen || !preserveOnExit ? marks : [],
                        pausesPlaybackWhileDragging: fullscreen ? pausesFullscreenPlaybackWhileDragging : preserveOnExit,
                        onInteraction: interaction)
    }

    private var transport: some View {
        PlayerTransport(model: model, queue: queue, onInteraction: interaction)
    }

    private var playbackActions: some View {
        HStack(spacing: 0) {
            playerIcon(marks.isEmpty ? "flame" : "flame.fill", label: "记一次高潮",
                       tint: marks.isEmpty ? .white : PeachTheme.amber, action: onRecord)
                .disabled(feedbackBusy)
            playerIcon("pip.enter", label: "小窗播放", action: onPiP)
                .opacity(session.canStartPiP ? 1 : 0.45)
            playerIcon(orientation.landscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       label: orientation.landscape ? "返回竖屏" : "横屏全屏", action: onRotate)
        }
    }

    private func playerIcon(_ name: String, label: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        PlayerButton(icon: name, label: label, tint: tint) {
            interaction()
            action()
        }
    }
}

struct PlayerTransport: View {
    @ObservedObject var model: PlaybackController
    var queue: PlayerQueueActions?
    var onInteraction: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            if let queue, queue.count > 1 || queue.hasMore {
                playerIcon("backward.end.fill", label: "上一部") { queue.advance(-1) }
                    .disabled(!queue.canGoBack).opacity(queue.canGoBack ? 1 : 0.35)
            }
            Group {
                playerIcon("gobackward.15", label: "后退 15 秒") { model.skip(by: -15) }
                playerIcon(model.isPausedByUser ? "play.fill" : "pause.fill",
                           label: model.isPausedByUser ? "播放" : "暂停") { model.togglePlayback() }
                playerIcon("goforward.15", label: "前进 15 秒") { model.skip(by: 15) }
            }
            .disabled(model.phase != .ready)
            if let queue, queue.count > 1 || queue.hasMore {
                playerIcon("forward.end.fill", label: "下一部") { queue.advance(1) }
                    .disabled(!queue.canGoForward).opacity(queue.canGoForward ? 1 : 0.35)
            }
        }
        .disabled(model.isScrubbing || model.isPiPActive)
    }

    private func playerIcon(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        PlayerButton(icon: name, label: label) {
            onInteraction()
            action()
        }
    }
}

private struct PlayerButton: View {
    let icon: String
    let label: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium))
                .frame(idealWidth: 44, maxWidth: 44, minHeight: 44, maxHeight: 44).foregroundStyle(tint)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension View {
    @ViewBuilder
    func playerGlass<S: InsettableShape>(_ shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(.black.opacity(0.28)), in: shape)
                .environment(\.colorScheme, .dark)
        } else {
            self.background(.black.opacity(0.26), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.32), lineWidth: 0.8).allowsHitTesting(false))
                .environment(\.colorScheme, .dark)
        }
    }
}

struct PlayerHUD: View {
    let icon: String
    let text: String
    let fraction: Double

    static func seek(_ target: Double, from origin: Double, duration: Double) -> Self {
        Self(icon: target >= origin ? "forward.fill" : "backward.fill",
             text: MediaClock.text(target) + " / " + MediaClock.text(duration),
             fraction: target / max(1, duration))
    }

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: icon).font(.title3.weight(.semibold))
            Text(text).font(.callout.monospacedDigit().weight(.medium)).fixedSize()
            Capsule().fill(.white.opacity(0.24))
                .overlay(alignment: .leading) {
                    Capsule().fill(.white).scaleEffect(x: min(1, max(0, fraction)), anchor: .leading)
                }
                .frame(width: 124, height: 3)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 13)
        .playerGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
