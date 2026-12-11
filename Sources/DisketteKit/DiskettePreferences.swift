import Foundation

public final class DiskettePreferences {
    private enum Keys {
        static let metricMode = "diskette.metricMode"
        static let selectedVolumePath = "diskette.selectedVolumePath"
        static let softThresholdPercent = "diskette.softThresholdPercent"
        static let hardThresholdPercent = "diskette.hardThresholdPercent"
        static let cooldownMinutes = "diskette.cooldownMinutes"
        static let notificationsEnabled = "diskette.notificationsEnabled"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var metricMode: DiskMetricMode {
        get {
            guard defaults.object(forKey: Keys.metricMode) != nil else {
                return .finder
            }
            let raw = UInt8(clamping: defaults.integer(forKey: Keys.metricMode))
            return DiskMetricMode(rawValue: raw) ?? .finder
        }
        set {
            defaults.set(Int(newValue.rawValue), forKey: Keys.metricMode)
        }
    }

    public var selectedVolumePath: String {
        get {
            let stored = defaults.string(forKey: Keys.selectedVolumePath) ?? "/"
            return stored.isEmpty ? "/" : stored
        }
        set {
            defaults.set(newValue.isEmpty ? "/" : newValue, forKey: Keys.selectedVolumePath)
        }
    }

    public var thresholds: DiskThresholds {
        get {
            let soft = storedPercent(
                forKey: Keys.softThresholdPercent,
                fallback: DiskThresholds.defaultSoftPercent
            )
            let hard = storedPercent(
                forKey: Keys.hardThresholdPercent,
                fallback: DiskThresholds.defaultHardPercent
            )
            return DiskThresholds(softPercent: soft, hardPercent: hard)
        }
        set {
            let normalized = DiskThresholds(
                softPercent: newValue.softPercent,
                hardPercent: newValue.hardPercent
            )
            defaults.set(Int(normalized.softPercent), forKey: Keys.softThresholdPercent)
            defaults.set(Int(normalized.hardPercent), forKey: Keys.hardThresholdPercent)
        }
    }

    public var cooldownMinutes: Int {
        get {
            guard defaults.object(forKey: Keys.cooldownMinutes) != nil else {
                return 30
            }
            return min(max(defaults.integer(forKey: Keys.cooldownMinutes), 1), 1_440)
        }
        set {
            let clamped = min(max(newValue, 1), 1_440)
            defaults.set(clamped, forKey: Keys.cooldownMinutes)
        }
    }

    public var notificationsEnabled: Bool {
        get {
            guard defaults.object(forKey: Keys.notificationsEnabled) != nil else {
                return true
            }
            return defaults.bool(forKey: Keys.notificationsEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.notificationsEnabled)
        }
    }

    public var alertPolicy: DiskAlertPolicy {
        DiskAlertPolicy(
            thresholds: thresholds,
            cooldownSeconds: UInt64(cooldownMinutes) * 60,
            hysteresisPercent: DiskAlertPolicy.defaultHysteresisPercent
        )
    }

    private func storedPercent(forKey key: String, fallback: UInt8) -> UInt8 {
        guard defaults.object(forKey: key) != nil else {
            return fallback
        }
        return UInt8(clamping: defaults.integer(forKey: key))
    }
}
