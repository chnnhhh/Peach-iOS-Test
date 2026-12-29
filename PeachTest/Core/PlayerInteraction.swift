import Foundation

/// Layout changes where controls are drawn, never whether they can be hidden.
struct PlayerControlsVisibility {
    static let idleDelay: Duration = .seconds(5)
    private(set) var visible = true
    private var activity = 0

    mutating func noteActivity() { activity &+= 1 }

    mutating func show() {
        visible = true
        noteActivity()
    }

    mutating func toggle() {
        visible.toggle()
        noteActivity()
    }

    func autoHideToken(active: Bool, ready: Bool, interacting: Bool) -> Int? {
        visible && active && ready && !interacting ? activity : nil
    }

    mutating func autoHide(ifCurrent token: Int) {
        guard token == activity else { return }
        visible = false
    }
}

/// Decide once at the start of a pan. Moving across the screen never switches controls.
enum PlayerPan: Equatable {
    case seek, brightness, volume, dismiss

    static func resolve(x: Double, dx: Double, dy: Double, seek: Bool, levels: Bool,
                        dismiss: Bool, paging: Bool = false) -> Self? {
        if abs(dx) > abs(dy) * 1.4 { return seek ? .seek : nil }
        guard abs(dy) > abs(dx) * 1.4 else { return nil }
        let center = (0.4...0.6).contains(x)
        if center && paging { return nil }
        if center && dismiss && dy > 0 { return .dismiss }
        guard levels else { return nil }
        return x < 0.5 ? .brightness : .volume
    }

    static func level(start: Double, translation: Double, height: Double) -> Double {
        min(1, max(0, start - translation / max(1, height * 0.65)))
    }
}

struct TimelineDrag {
    private let offset: Double

    init?(x: Double, y: Double, dx: Double, dy: Double, width: Double, fraction: Double) {
        guard width > 0, abs(y - 22) <= 15, abs(dx) >= 8, abs(dx) > abs(dy) * 1.4 else { return nil }
        // Grabbing the thumb off-centre should not move it until the finger moves.
        let distance = x - width * fraction
        offset = abs(distance) <= 16 ? distance : 0
    }

    func fraction(at x: Double, width: Double) -> Double {
        min(1, max(0, (x - offset) / max(1, width)))
    }
}

enum SwipeSeekSensitivity {
    static let defaultCoefficient = 50
    static let range = 1...100

    static func clamped(_ value: Int) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }

    /// Perceptually uniform multiplier: 50 -> 1.0x, 1 -> ~0.21x, 100 -> 5.0x.
    static func multiplier(for coefficient: Int) -> Double {
        let c = Double(clamped(coefficient))
        return pow(5.0, (c - 50.0) / 50.0)
    }

    static func targetTime(
        origin: Double,
        dx: Double,
        width: Double,
        duration: Double,
        baseScale: Double,
        forwardCoefficient: Int,
        backwardCoefficient: Int
    ) -> Double {
        guard width > 0, duration > 0 else { return origin }
        let coefficient = dx >= 0 ? forwardCoefficient : backwardCoefficient
        let scale = baseScale * multiplier(for: coefficient)
        return origin + (dx / width) * duration * scale
    }
}
