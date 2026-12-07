import Foundation
import CoreGraphics

enum Intensity: Int, CaseIterable {
    case light = 0
    case normal = 1
    case heavy = 2

    var title: String {
        switch self {
        case .light: return "Ligera"
        case .normal: return "Normal"
        case .heavy: return "Intensa"
        }
    }

    var multiplier: CGFloat {
        switch self {
        case .light: return 0.55
        case .normal: return 1.0
        case .heavy: return 1.9
        }
    }
}

enum Depth: Int, CaseIterable {
    case thin = 0
    case normal = 1
    case deep = 2

    var title: String {
        switch self {
        case .thin: return "Fina"
        case .normal: return "Normal"
        case .deep: return "Profunda"
        }
    }

    /// Maximum height of the snow layer, in points.
    var points: CGFloat {
        switch self {
        case .thin: return 3.5
        case .normal: return 7
        case .deep: return 13
        }
    }
}

/// User preferences, persisted in UserDefaults. Every change posts `didChange`.
final class SnowSettings {
    static let shared = SnowSettings()
    static let didChange = Notification.Name("SnowfallSettingsDidChange")

    private let defaults = UserDefaults.standard

    private func bool(_ key: String, _ fallback: Bool) -> Bool {
        return (defaults.object(forKey: key) as? Bool) ?? fallback
    }

    private func store(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: SnowSettings.didChange, object: nil)
    }

    var enabled: Bool {
        get { return bool("enabled", true) }
        set { store(newValue, "enabled") }
    }

    var onWindows: Bool {
        get { return bool("onWindows", true) }
        set { store(newValue, "onWindows") }
    }

    var onDock: Bool {
        get { return bool("onDock", true) }
        set { store(newValue, "onDock") }
    }

    var pauseInFullscreen: Bool {
        get { return bool("pauseInFullscreen", true) }
        set { store(newValue, "pauseInFullscreen") }
    }

    var intensity: Intensity {
        get { return Intensity(rawValue: (defaults.object(forKey: "intensity") as? Int) ?? 1) ?? .normal }
        set { store(newValue.rawValue, "intensity") }
    }

    var depth: Depth {
        get { return Depth(rawValue: (defaults.object(forKey: "depth") as? Int) ?? 1) ?? .normal }
        set { store(newValue.rawValue, "depth") }
    }

    func currentConfig() -> SnowConfig {
        return SnowConfig(
            density: intensity.multiplier,
            depth: depth.points,
            onWindows: onWindows,
            onDock: onDock
        )
    }
}
