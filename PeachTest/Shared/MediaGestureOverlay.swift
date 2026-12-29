import SwiftUI
import UIKit
import MediaPlayer
import AVFAudio
import UIKit.UIGestureRecognizerSubclass

struct PlayerLevel {
    let control: PlayerPan
    let value: Double?

    var hud: PlayerHUD {
        let level = value ?? 0
        let icon = control == .brightness ? "sun.max.fill" : (level > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill")
        return PlayerHUD(icon: icon, text: value == nil ? "请使用音量键" : "\(Int((level * 100).rounded()))%", fraction: level)
    }
}

/// All coordinates are local to the video surface, including after rotation.
struct MediaGestureOverlay: UIViewRepresentable {
    var onTouchBegan: () -> Void = {}
    var onTap: () -> Void
    var onDoubleTap: (CGFloat) -> Void
    var onSeekChanged: (CGFloat) -> Void
    var onSeekEnded: (CGFloat) -> Void
    var allowsHorizontalSeek = true
    var onSeekBegan: () -> Void = {}
    var onSeekCancelled: () -> Void = {}
    var onHoldBegan: () -> Void = {}
    var onHoldEnded: () -> Void = {}
    var allowsDownwardDismiss = false
    var onDismissChanged: (CGFloat) -> Void = { _ in }
    var onDismissEnded: (Bool) -> Void = { _ in }
    var onTimedTap: ((CGFloat, TimeInterval) -> Void)? = nil
    var holdDuration: TimeInterval = 0.45
    var allowsPaging = false
    var onLevel: ((PlayerLevel?) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> GestureView {
        let view = GestureView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.coordinator = context.coordinator
        view.install()
        return view
    }

    func updateUIView(_ view: GestureView, context: Context) {
        context.coordinator.parent = self
        view.coordinator = context.coordinator
    }

    final class Coordinator {
        var parent: MediaGestureOverlay

        init(_ parent: MediaGestureOverlay) {
            self.parent = parent
        }
    }
}

final class GestureView: UIView, UIGestureRecognizerDelegate {
    weak var coordinator: MediaGestureOverlay.Coordinator?
    private var action: PlayerPan?
    private var initialLevel = 0.0
    private var originalBrightness: CGFloat?
    private var volumeView: MPVolumeView?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Reset the idle timer before single-tap recognition waits for a possible double tap.
        coordinator?.parent.onTouchBegan()
        super.touchesBegan(touches, with: event)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil, let originalBrightness {
            window?.windowScene?.screen.brightness = originalBrightness
            self.originalBrightness = nil
        }
        super.willMove(toWindow: newWindow)
    }

    func install() {
        if coordinator?.parent.onLevel != nil {
            // Keep the system volume control attached to the active scene and audio route.
            let volume = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 140, height: 32))
            volume.alpha = 0.01
            volume.isUserInteractionEnabled = false
            volume.accessibilityElementsHidden = true
            addSubview(volume)
            volumeView = volume
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold(_:)))
        hold.minimumPressDuration = coordinator?.parent.holdDuration ?? 0.45
        hold.allowableMovement = 12
        hold.delegate = self
        addGestureRecognizer(hold)
        addGestureRecognizer(pan)
        if coordinator?.parent.onTimedTap != nil {
            let tap = TimestampedTap(target: self, action: #selector(handleTimedTap(_:)))
            tap.require(toFail: hold)
            addGestureRecognizer(tap)
        } else {
            let double = UITapGestureRecognizer(target: self, action: #selector(handleDouble(_:)))
            double.numberOfTapsRequired = 2
            let single = UITapGestureRecognizer(target: self, action: #selector(handleSingle(_:)))
            single.require(toFail: double)
            single.require(toFail: hold)
            double.require(toFail: hold)
            addGestureRecognizer(single)
            addGestureRecognizer(double)
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        guard let parent = coordinator?.parent else { return false }
        let velocity = pan.velocity(in: self)
        let startX = pan.location(in: self).x - pan.translation(in: self).x
        action = PlayerPan.resolve(x: startX / max(1, bounds.width), dx: velocity.x, dy: velocity.y,
                                   seek: parent.allowsHorizontalSeek, levels: parent.onLevel != nil,
                                   dismiss: parent.allowsDownwardDismiss, paging: parent.allowsPaging)
        return action != nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        // Side gestures get first refusal. Centre vertical swipes belong to the pager.
        coordinator?.parent.allowsPaging == true && gestureRecognizer is UIPanGestureRecognizer
            && (other.view as? UIScrollView)?.panGestureRecognizer === other
    }

    private var volumeSlider: UISlider? {
        volumeView?.subviews.compactMap { $0 as? UISlider }.first
    }

    private func adjustLevel(_ control: PlayerPan, pan: UIPanGestureRecognizer, dy: CGFloat) {
        guard let screen = window?.windowScene?.screen, let callback = coordinator?.parent.onLevel else { return }
        guard pan.state == .began || pan.state == .changed else {
            if control == .volume, pan.state == .ended { volumeSlider?.sendActions(for: .touchUpInside) }
            callback(nil)
            return
        }
        if pan.state == .began {
            initialLevel = control == .brightness ? screen.brightness : Double(AVAudioSession.sharedInstance().outputVolume)
        }
        let level = PlayerPan.level(start: initialLevel, translation: dy, height: bounds.height)
        if control == .brightness {
            if originalBrightness == nil { originalBrightness = screen.brightness }
            screen.brightness = level
        } else if let slider = volumeSlider, slider.isEnabled {
            slider.setValue(Float(level), animated: false)
            slider.sendActions(for: .valueChanged)
        } else {
            callback(PlayerLevel(control: control, value: nil))
            return
        }
        callback(PlayerLevel(control: control, value: level))
    }

    @objc private func handleHold(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began: coordinator?.parent.onHoldBegan()
        case .ended, .cancelled, .failed: coordinator?.parent.onHoldEnded()
        default: break
        }
    }

    @objc private func handleSingle(_ recognizer: UITapGestureRecognizer) {
        coordinator?.parent.onTap()
    }

    @objc private func handleDouble(_ recognizer: UITapGestureRecognizer) {
        coordinator?.parent.onDoubleTap(recognizer.location(in: self).x / max(bounds.width, 1))
    }

    @objc private func handleTimedTap(_ recognizer: TimestampedTap) {
        coordinator?.parent.onTimedTap?(recognizer.location(in: self).x / max(bounds.width, 1), recognizer.timestamp)
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        // Use the parent as the coordinate space while the player follows the finger.
        let translation = recognizer.translation(in: superview)
        guard let action else { return }
        if action == .brightness || action == .volume {
            adjustLevel(action, pan: recognizer, dy: translation.y)
            return
        }
        if action == .dismiss {
            switch recognizer.state {
            case .began, .changed: coordinator?.parent.onDismissChanged(max(0, translation.y))
            case .ended: coordinator?.parent.onDismissEnded(translation.y >= 80)
            case .cancelled, .failed: coordinator?.parent.onDismissEnded(false)
            default: break
            }
            return
        }
        let distance = translation.x
        switch recognizer.state {
        case .began:
            coordinator?.parent.onSeekBegan()
        case .changed:
            coordinator?.parent.onSeekChanged(distance)
        case .ended:
            coordinator?.parent.onSeekEnded(distance)
        case .cancelled, .failed:
            coordinator?.parent.onSeekCancelled()
        default:
            break
        }
    }
}

private final class TimestampedTap: UITapGestureRecognizer {
    private(set) var timestamp: TimeInterval = 0

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        timestamp = touches.first?.timestamp ?? event.timestamp
        super.touchesEnded(touches, with: event)
    }
}
