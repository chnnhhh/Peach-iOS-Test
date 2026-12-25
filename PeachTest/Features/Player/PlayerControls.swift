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
        VStack {
            HStack {
                Button(action: onClose) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.4), in: Circle())
                }
                .accessibilityLabel("关闭播放")
                Spacer()
                VStack(spacing: 2) {
                    Text(item.displayNumber.isEmpty ? "Peach" : item.displayNumber)
                        .font(.caption.weight(.semibold).monospaced())
                        .foregroundStyle(.white.opacity(0.8))
                    if let note = model.formatNote {
                        Text(note).font(.system(size: 9)).foregroundStyle(.white.opacity(0.38))
                    }
                }
                Spacer()
                Button {
                    interaction()
                    model.setMuted(!model.isMuted)
                } label: {
                    Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.4), in: Circle())
                }
                .accessibilityLabel(model.isMuted ? "打开声音" : "静音")
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)

            Spacer()

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    transport
                    timeline.frame(minWidth: 310)
                    playbackActions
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
        PlayerTransport(model: model, onInteraction: interaction)
    }

    private var playbackActions: some View {
        HStack(spacing: 0) {
            playerIcon("heart", label: "记一次高潮", action: onRecord)
                .disabled(feedbackBusy)
            playerIcon("pip.enter", label: "小窗播放", action: onPiP)
                .opacity(session.canStartPiP ? 1 : 0.45)
            playerIcon(orientation.landscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       label: orientation.landscape ? "返回竖屏" : "横屏全屏", action: onRotate)
        }
    }

    private func playerIcon(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        PlayerButton(icon: name, label: label) {
            interaction()
            action()
        }
    }
}

struct PlayerTransport: View {
    @ObservedObject var model: PlaybackController
    var onInteraction: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            playerIcon("gobackward.15", label: "后退 15 秒") { model.skip(by: -15) }
            playerIcon(model.isPausedByUser ? "play.fill" : "pause.fill",
                       label: model.isPausedByUser ? "播放" : "暂停") { model.togglePlayback() }
            playerIcon("goforward.15", label: "前进 15 秒") { model.skip(by: 15) }
        }
        .disabled(model.phase != .ready || model.isScrubbing)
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium))
                .frame(width: 44, height: 44).foregroundStyle(.white)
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
