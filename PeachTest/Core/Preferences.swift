import Foundation
import SwiftUI

/// Local display and playback preferences. They are kept in UserDefaults so a
/// density change or muted wall survives relaunching the app, matching the
/// browser's `localStorage` behaviour for density and photo size.
@MainActor
final class Preferences: ObservableObject {
    private enum Key {
        static let sfw = "peach.sfw"
        static let density = "peach.density"
        static let wallImage = "peach.wall.image"
        static let wallMuted = "peach.wall.muted"
        static let seekSeconds = "peach.seek.seconds"
        static let swipeSeekForward = "peach.swipeSeek.forward"
        static let swipeSeekBackward = "peach.swipeSeek.backward"
        static let accentColorID = "peach.accent.color"
    }

    @Published var sfw: Bool {
        didSet { defaults.set(sfw, forKey: Key.sfw) }
    }
    @Published var density: PeachDensity {
        didSet { defaults.set(density.rawValue, forKey: Key.density) }
    }
    @Published var wallImage: WallImage {
        didSet { defaults.set(wallImage.rawValue, forKey: Key.wallImage) }
    }
    @Published var wallMuted: Bool {
        didSet { defaults.set(wallMuted, forKey: Key.wallMuted) }
    }
    @Published var seekSeconds: Double {
        didSet { defaults.set(seekSeconds, forKey: Key.seekSeconds) }
    }
    @Published var swipeSeekForward: Int {
        didSet {
            let clamped = SwipeSeekSensitivity.clamped(swipeSeekForward)
            if clamped != swipeSeekForward { swipeSeekForward = clamped; return }
            defaults.set(clamped, forKey: Key.swipeSeekForward)
        }
    }
    @Published var swipeSeekBackward: Int {
        didSet {
            let clamped = SwipeSeekSensitivity.clamped(swipeSeekBackward)
            if clamped != swipeSeekBackward { swipeSeekBackward = clamped; return }
            defaults.set(clamped, forKey: Key.swipeSeekBackward)
        }
    }
    @Published var accentColorID: String {
        didSet {
            let resolved = PeachAccentPalette.resolve(accentColorID)
            if resolved.id != accentColorID { accentColorID = resolved.id; return }
            defaults.set(resolved.id, forKey: Key.accentColorID)
            PeachThemeStore.shared.palette = resolved
        }
    }

    var accentPalette: PeachAccentPalette {
        PeachAccentPalette.resolve(accentColorID)
    }

    private let defaults = UserDefaults.standard

    init() {
        sfw = defaults.bool(forKey: Key.sfw)
        density = PeachDensity(rawValue: defaults.string(forKey: Key.density) ?? "") ?? .big
        wallImage = WallImage(rawValue: defaults.string(forKey: Key.wallImage) ?? "") ?? .cover
        // The web wall mounts the normal stage player on a user click, so it
        // starts audible. Keep the same default; the speaker control is ours.
        wallMuted = defaults.object(forKey: Key.wallMuted) as? Bool ?? false
        let seek = defaults.double(forKey: Key.seekSeconds)
        // The 0.52.0 player defaults to 10 seconds; keep parity unless the
        // user changed the stored value.
        seekSeconds = seek >= 1 && seek <= 300 ? seek : 10
        let forward = defaults.object(forKey: Key.swipeSeekForward) as? Int
        swipeSeekForward = SwipeSeekSensitivity.clamped(forward ?? SwipeSeekSensitivity.defaultCoefficient)
        let backward = defaults.object(forKey: Key.swipeSeekBackward) as? Int
        swipeSeekBackward = SwipeSeekSensitivity.clamped(backward ?? SwipeSeekSensitivity.defaultCoefficient)
        let savedAccent = PeachAccentPalette.resolve(defaults.string(forKey: Key.accentColorID))
        accentColorID = savedAccent.id
        PeachThemeStore.shared.palette = savedAccent
    }
}
