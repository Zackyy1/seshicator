import Foundation
import Observation

/// User preferences for focus nudges, persisted in UserDefaults.
@MainActor
@Observable
final class FocusSettings {
    static let intervalChoices: [TimeInterval] = [30, 60, 120, 180, 300, 600]
    static let soundChoices = ["Glass", "Ping", "Tink", "Pop", "Purr", "Hero", "Submarine"]

    private enum Key {
        static let interval = "focus.nudgeInterval"
        static let sound = "focus.soundEnabled"
        static let soundName = "focus.soundName"
    }

    private static let defaultInterval: TimeInterval = 60
    private static let defaultSound = "Submarine"

    @ObservationIgnored private let defaults: UserDefaults

    var nudgeInterval: TimeInterval { didSet { defaults.set(nudgeInterval, forKey: Key.interval) } }
    var isSoundEnabled: Bool { didSet { defaults.set(isSoundEnabled, forKey: Key.sound) } }
    var soundName: String { didSet { defaults.set(soundName, forKey: Key.soundName) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedInterval = defaults.double(forKey: Key.interval)
        nudgeInterval = Self.intervalChoices.contains(storedInterval) ? storedInterval : Self.defaultInterval
        isSoundEnabled = defaults.object(forKey: Key.sound) as? Bool ?? true
        let storedSound = defaults.string(forKey: Key.soundName) ?? Self.defaultSound
        soundName = Self.soundChoices.contains(storedSound) ? storedSound : Self.defaultSound
    }
}
