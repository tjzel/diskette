import CDisketteCore
import Foundation

public enum DiskMetricMode: UInt8, CaseIterable, Sendable {
    case finder = 0
    case strict = 1

    public var label: String {
        switch self {
        case .finder:
            return "Finder"
        case .strict:
            return "Strict"
        }
    }

    var cValue: DiskMetricModeC {
        switch self {
        case .finder:
            return DISKETTE_METRIC_FINDER
        case .strict:
            return DISKETTE_METRIC_STRICT
        }
    }
}

public enum DiskPressureLevel: UInt8, Equatable, Sendable {
    case normal = 0
    case softWarning = 1
    case hardWarning = 2

    init(_ cValue: DiskPressureLevelC) {
        switch cValue {
        case DISKETTE_PRESSURE_SOFT_WARNING:
            self = .softWarning
        case DISKETTE_PRESSURE_HARD_WARNING:
            self = .hardWarning
        default:
            self = .normal
        }
    }
}

public enum AlertTrigger: UInt8, Equatable, Sendable {
    case none = 0
    case softWarning = 1
    case hardWarning = 2

    init(_ cValue: AlertTriggerC) {
        switch cValue {
        case DISKETTE_ALERT_SOFT_WARNING:
            self = .softWarning
        case DISKETTE_ALERT_HARD_WARNING:
            self = .hardWarning
        default:
            self = .none
        }
    }
}

public struct DiskThresholds: Equatable, Sendable {
    public static let defaultSoftPercent: UInt8 = 80
    public static let defaultHardPercent: UInt8 = 95

    public let softPercent: UInt8
    public let hardPercent: UInt8

    public init(
        softPercent: UInt8 = DiskThresholds.defaultSoftPercent,
        hardPercent: UInt8 = DiskThresholds.defaultHardPercent
    ) {
        let normalized = diskette_normalize_thresholds(
            ThresholdConfigC(soft_percent: softPercent, hard_percent: hardPercent)
        )
        self.softPercent = normalized.soft_percent
        self.hardPercent = normalized.hard_percent
    }

    var cValue: ThresholdConfigC {
        ThresholdConfigC(soft_percent: softPercent, hard_percent: hardPercent)
    }
}

public struct DiskAlertPolicy: Equatable, Sendable {
    public static let defaultCooldownSeconds: UInt64 = 1_800
    public static let defaultHysteresisPercent: UInt8 = 2

    public let thresholds: DiskThresholds
    public let cooldownSeconds: UInt64
    public let hysteresisPercent: UInt8

    public init(
        thresholds: DiskThresholds = DiskThresholds(),
        cooldownSeconds: UInt64 = DiskAlertPolicy.defaultCooldownSeconds,
        hysteresisPercent: UInt8 = DiskAlertPolicy.defaultHysteresisPercent
    ) {
        self.thresholds = thresholds
        self.cooldownSeconds = cooldownSeconds
        self.hysteresisPercent = hysteresisPercent
    }

    var cValue: AlertPolicyC {
        AlertPolicyC(
            soft_percent: thresholds.softPercent,
            hard_percent: thresholds.hardPercent,
            cooldown_seconds: cooldownSeconds,
            hysteresis_percent: hysteresisPercent
        )
    }
}

public struct DiskAlertState: Sendable {
    private var raw: AlertStateC

    public init() {
        self.raw = diskette_alert_state_new()
    }

    public mutating func evaluate(
        usedPercent: UInt8,
        nowSeconds: UInt64,
        policy: DiskAlertPolicy
    ) -> AlertTrigger {
        let trigger = diskette_evaluate_alert(&raw, usedPercent, nowSeconds, policy.cValue)
        return AlertTrigger(trigger)
    }
}

public struct MountedVolume: Equatable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let readOnly: Bool

    public init(path: String, name: String, readOnly: Bool) {
        self.path = path
        self.name = name
        self.readOnly = readOnly
    }
}

public struct DiskSnapshot: Equatable, Sendable {
    private let raw: DiskSnapshotC

    public var totalBytes: UInt64 { raw.total_bytes }
    public var strictAvailableBytes: UInt64 { raw.strict_available_bytes }
    public var finderAvailableBytes: UInt64 { raw.finder_available_bytes }
    public var purgeableBytes: UInt64 { raw.purgeable_bytes }
    public var strictUsedBytes: UInt64 { raw.strict_used_bytes }
    public var finderUsedBytes: UInt64 { raw.finder_used_bytes }
    public var strictUsedRatio: Double { raw.strict_used_ratio }
    public var finderUsedRatio: Double { raw.finder_used_ratio }
    public var strictUsedPercent: UInt8 { raw.strict_used_percent }
    public var finderUsedPercent: UInt8 { raw.finder_used_percent }
    public var strictLevel: DiskPressureLevel { DiskPressureLevel(raw.strict_level) }
    public var finderLevel: DiskPressureLevel { DiskPressureLevel(raw.finder_level) }
    public var ok: Bool { raw.ok }

    init(raw: DiskSnapshotC) {
        self.raw = raw
    }

    public static func == (lhs: DiskSnapshot, rhs: DiskSnapshot) -> Bool {
        lhs.totalBytes == rhs.totalBytes
            && lhs.strictAvailableBytes == rhs.strictAvailableBytes
            && lhs.finderAvailableBytes == rhs.finderAvailableBytes
            && lhs.purgeableBytes == rhs.purgeableBytes
            && lhs.strictUsedPercent == rhs.strictUsedPercent
            && lhs.finderUsedPercent == rhs.finderUsedPercent
            && lhs.strictLevel == rhs.strictLevel
            && lhs.finderLevel == rhs.finderLevel
            && lhs.ok == rhs.ok
    }

    public func usedPercent(for mode: DiskMetricMode) -> UInt8 {
        diskette_snapshot_percent(raw, mode.cValue)
    }

    public func usedRatio(for mode: DiskMetricMode) -> Double {
        diskette_snapshot_ratio(raw, mode.cValue)
    }

    public func pressureLevel(for mode: DiskMetricMode) -> DiskPressureLevel {
        DiskPressureLevel(diskette_snapshot_level(raw, mode.cValue))
    }
}

public struct CpuSampleResult: Equatable, Sendable {
    public let utilization: Double
    public let nextIntervalSeconds: UInt64

    public init(utilization: Double, nextIntervalSeconds: UInt64) {
        self.utilization = utilization
        self.nextIntervalSeconds = nextIntervalSeconds
    }
}

public struct CpuLoadTracker: Sendable {
    private var previousTicks: CpuTicksC?

    public init() {}

    public mutating func sample() -> CpuSampleResult {
        let current = diskette_read_cpu_ticks()
        guard current.ok else {
            return CpuSampleResult(
                utilization: 0.0,
                nextIntervalSeconds: DiskCore.pollIntervalSeconds(cpuLoad: 0.0)
            )
        }

        let utilization: Double
        if let previous = previousTicks {
            utilization = diskette_compute_cpu_utilization(previous, current)
        } else {
            utilization = 0.0
        }
        previousTicks = current

        return CpuSampleResult(
            utilization: utilization,
            nextIntervalSeconds: DiskCore.pollIntervalSeconds(cpuLoad: utilization)
        )
    }
}

public enum DiskCore {
    public static func readSnapshot(
        path: String,
        thresholds: DiskThresholds = DiskThresholds()
    ) -> DiskSnapshot {
        let raw = path.withCString { cPath in
            diskette_read_snapshot(cPath, thresholds.cValue)
        }
        return DiskSnapshot(raw: raw)
    }

    public static func computeSnapshot(
        totalBytes: UInt64,
        strictAvailableBytes: UInt64,
        finderAvailableBytes: UInt64,
        thresholds: DiskThresholds = DiskThresholds()
    ) -> DiskSnapshot {
        let raw = diskette_compute_snapshot(
            totalBytes,
            strictAvailableBytes,
            finderAvailableBytes,
            thresholds.cValue
        )
        return DiskSnapshot(raw: raw)
    }

    public static func listVolumes() -> [MountedVolume] {
        let list = diskette_list_volumes()
        defer { diskette_free_volumes(list) }

        guard let base = list.items, list.len > 0 else {
            return []
        }

        var volumes: [MountedVolume] = []
        volumes.reserveCapacity(list.len)
        for index in 0..<list.len {
            let item = base.advanced(by: index).pointee
            let path = item.path.map { String(cString: $0) } ?? ""
            let name = item.name.map { String(cString: $0) } ?? ""
            if !path.isEmpty {
                volumes.append(MountedVolume(path: path, name: name, readOnly: item.read_only))
            }
        }
        return volumes
    }

    public static func pollIntervalSeconds(cpuLoad: Double) -> UInt64 {
        diskette_compute_poll_interval_seconds(cpuLoad)
    }
}
