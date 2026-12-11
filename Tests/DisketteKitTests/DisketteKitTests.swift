import AppKit
import DisketteKit
import Foundation
import ServiceManagement
import XCTest

final class DisketteKitTests: XCTestCase {
    func testComputeSnapshotCalculatesFinderStrictAndPurgeableViaRustFFI() {
        let snapshot = DiskCore.computeSnapshot(
            totalBytes: 1_000,
            strictAvailableBytes: 150,
            finderAvailableBytes: 250,
            thresholds: DiskThresholds(softPercent: 80, hardPercent: 95)
        )

        XCTAssertTrue(snapshot.ok)
        XCTAssertEqual(snapshot.purgeableBytes, 100)
        XCTAssertEqual(snapshot.strictUsedPercent, 85)
        XCTAssertEqual(snapshot.finderUsedPercent, 75)
        XCTAssertEqual(snapshot.usedPercent(for: .strict), 85)
        XCTAssertEqual(snapshot.usedPercent(for: .finder), 75)
        XCTAssertEqual(snapshot.pressureLevel(for: .strict), .softWarning)
        XCTAssertEqual(snapshot.pressureLevel(for: .finder), .normal)
    }

    func testCpuThrottlingStartsAtTwentyPercentBaseline() {
        XCTAssertEqual(DiskCore.pollIntervalSeconds(cpuLoad: 0.0), 60)
        XCTAssertEqual(DiskCore.pollIntervalSeconds(cpuLoad: 0.20), 60)
        XCTAssertEqual(DiskCore.pollIntervalSeconds(cpuLoad: 0.60), 330)
        XCTAssertEqual(DiskCore.pollIntervalSeconds(cpuLoad: 1.0), 600)
    }

    func testAlertStateEscalatesAndRespectsCooldownAcrossFFI() {
        let policy = DiskAlertPolicy(
            thresholds: DiskThresholds(softPercent: 80, hardPercent: 95),
            cooldownSeconds: 1_800,
            hysteresisPercent: 2
        )
        var state = DiskAlertState()

        XCTAssertEqual(state.evaluate(usedPercent: 80, nowSeconds: 100, policy: policy), .softWarning)
        XCTAssertEqual(state.evaluate(usedPercent: 79, nowSeconds: 200, policy: policy), .none)
        XCTAssertEqual(state.evaluate(usedPercent: 80, nowSeconds: 300, policy: policy), .none)
        XCTAssertEqual(state.evaluate(usedPercent: 95, nowSeconds: 400, policy: policy), .hardWarning)
        XCTAssertEqual(state.evaluate(usedPercent: 90, nowSeconds: 500, policy: policy), .none)
    }

    func testReadsRootVolumeAndListsMountedVolumesOnMacOS() {
        let snapshot = DiskCore.readSnapshot(path: "/")
        XCTAssertTrue(snapshot.ok)
        XCTAssertGreaterThan(snapshot.totalBytes, 0)

        let volumes = DiskCore.listVolumes()
        XCTAssertFalse(volumes.isEmpty)
        XCTAssertEqual(volumes.first?.path, "/")
    }

    func testPreferencesPersistAndNormalizeCustomThresholds() {
        let suiteName = "com.diskette.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = DiskettePreferences(defaults: defaults)
        XCTAssertEqual(prefs.metricMode, .finder)
        XCTAssertEqual(prefs.selectedVolumePath, "/")
        XCTAssertEqual(prefs.thresholds, DiskThresholds(softPercent: 80, hardPercent: 95))
        XCTAssertEqual(prefs.cooldownMinutes, 30)
        XCTAssertTrue(prefs.notificationsEnabled)

        prefs.metricMode = .strict
        prefs.selectedVolumePath = "/Volumes/External"
        prefs.thresholds = DiskThresholds(softPercent: 92, hardPercent: 85)
        prefs.cooldownMinutes = 0
        prefs.notificationsEnabled = false

        XCTAssertEqual(prefs.metricMode, .strict)
        XCTAssertEqual(prefs.selectedVolumePath, "/Volumes/External")
        XCTAssertEqual(prefs.thresholds.softPercent, 84)
        XCTAssertEqual(prefs.thresholds.hardPercent, 85)
        XCTAssertEqual(prefs.cooldownMinutes, 1)
        XCTAssertFalse(prefs.notificationsEnabled)
    }

    func testFormatterFormatsIntervalsAndPercentages() {
        XCTAssertEqual(DisketteFormatter.formatInterval(seconds: 45), "45s")
        XCTAssertEqual(DisketteFormatter.formatInterval(seconds: 60), "1m")
        XCTAssertEqual(DisketteFormatter.formatInterval(seconds: 330), "5m 30s")
        XCTAssertEqual(DisketteFormatter.formatInterval(seconds: 600), "10m")
        XCTAssertEqual(DisketteFormatter.formatCpuPercent(0.204), "20%")
    }

    func testFloppyGaugeRendererProducesExpectedTemplateBehavior() {
        let normal = FloppyGaugeRenderer.renderIcon(usedRatio: 0.42, level: .normal)
        XCTAssertTrue(normal.isTemplate)
        XCTAssertEqual(normal.size, FloppyGaugeRenderer.iconSize)

        let soft = FloppyGaugeRenderer.renderIcon(usedRatio: 0.84, level: .softWarning)
        XCTAssertFalse(soft.isTemplate)

        let hard = FloppyGaugeRenderer.renderIcon(usedRatio: 0.96, level: .hardWarning)
        XCTAssertFalse(hard.isTemplate)
    }

    func testLaunchAtLoginManagerHandlesToggleApprovalAndUnbundledStates() {
        let unbundled = FakeLoginItemController(isAvailable: false, status: .notRegistered)
        let unbundledManager = LaunchAtLoginManager(controller: unbundled)
        XCTAssertEqual(unbundledManager.state, .unavailable)
        if case .failed = unbundledManager.toggle() {
        } else {
            XCTFail("Expected unavailable toggle to fail")
        }

        let controller = FakeLoginItemController(isAvailable: true, status: .notRegistered)
        let manager = LaunchAtLoginManager(controller: controller)
        XCTAssertEqual(manager.state, .disabled)
        XCTAssertEqual(manager.toggle(), .updated(.enabled))
        XCTAssertEqual(manager.state, .enabled)
        XCTAssertEqual(manager.toggle(), .updated(.disabled))
        XCTAssertEqual(manager.state, .disabled)

        controller.status = .requiresApproval
        XCTAssertEqual(manager.state, .requiresApproval)
        XCTAssertEqual(manager.toggle(), .openedSettings)
        XCTAssertEqual(controller.openedSettingsCount, 1)
    }
}

private final class FakeLoginItemController: LoginItemControlling {
    var isAvailable: Bool
    var status: SMAppService.Status
    var openedSettingsCount = 0

    init(isAvailable: Bool, status: SMAppService.Status) {
        self.isAvailable = isAvailable
        self.status = status
    }

    func register() throws {
        status = .enabled
    }

    func unregister() throws {
        status = .notRegistered
    }

    func openSystemSettings() {
        openedSettingsCount += 1
    }
}
