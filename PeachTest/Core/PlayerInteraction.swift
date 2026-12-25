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
