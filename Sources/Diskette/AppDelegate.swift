import AppKit
import DisketteKit

private struct RenderedStatusKey: Equatable {
    let percent: UInt8?
    let level: DiskPressureLevel
}

private struct RefreshPayload: Sendable {
    let volumes: [MountedVolume]
    let resolvedVolumePath: String
    let snapshot: DiskSnapshot
    let cpuSample: CpuSampleResult
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let preferences = DiskettePreferences()
    private let notificationService = NotificationService()
    private let launchAtLogin = LaunchAtLoginManager()
    private let workerQueue = DispatchQueue(label: "com.diskette.worker", qos: .utility)

    private var statusItem: NSStatusItem?
    private let menu = NSMenu()

    private var volumes: [MountedVolume] = []
    private var currentSnapshot: DiskSnapshot?
    private var lastCpuSample = CpuSampleResult(utilization: 0.0, nextIntervalSeconds: 60)
    private var lastRenderedKey: RenderedStatusKey?
    private var alertStates: [String: DiskAlertState] = [:]

    private var cpuTracker = CpuLoadTracker()
    private var pollTimer: DispatchSourceTimer?
    private var isRefreshing = false
    private var isScreenAsleep = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        observeWorkspaceNotifications()
        notificationService.requestAuthorizationIfNeeded()
        triggerRefresh(rescheduleTimer: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        cancelTimer()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
        triggerRefresh(rescheduleTimer: true)
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.imagePosition = .imageLeading
            button.image = FloppyGaugeRenderer.renderIcon(usedRatio: 0.0, level: .normal)
            button.title = " --%"
        }
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private func observeWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self,
            selector: #selector(handleWakeOrVolumeChange),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleWakeOrVolumeChange),
            name: NSWorkspace.didMountNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleWakeOrVolumeChange),
            name: NSWorkspace.didUnmountNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleScreensDidSleep),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleScreensDidWake),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )
    }

    @objc private func handleWakeOrVolumeChange(_ notification: Notification) {
        triggerRefresh(rescheduleTimer: true)
    }

    @objc private func handleScreensDidSleep(_ notification: Notification) {
        isScreenAsleep = true
        cancelTimer()
    }

    @objc private func handleScreensDidWake(_ notification: Notification) {
        isScreenAsleep = false
        triggerRefresh(rescheduleTimer: true)
    }

    @objc private func handleSelectVolume(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else {
            return
        }
        preferences.selectedVolumePath = path
        triggerRefresh(rescheduleTimer: true)
    }

    @objc private func handleSelectFinderMode(_ sender: NSMenuItem) {
        preferences.metricMode = .finder
        applySnapshotToUI()
    }

    @objc private func handleSelectStrictMode(_ sender: NSMenuItem) {
        preferences.metricMode = .strict
        applySnapshotToUI()
    }

    @objc private func handleToggleNotifications(_ sender: NSMenuItem) {
        preferences.notificationsEnabled.toggle()
        if preferences.notificationsEnabled {
            notificationService.requestAuthorizationIfNeeded()
        }
        rebuildMenu()
    }

    @objc private func handleConfigureWarnings(_ sender: NSMenuItem) {
        ThresholdSettingsDialog.present(preferences: preferences) { [weak self] in
            guard let self else { return }
            self.alertStates.removeAll()
            if self.preferences.notificationsEnabled {
                self.notificationService.requestAuthorizationIfNeeded()
            }
            self.triggerRefresh(rescheduleTimer: false)
        }
    }

    @objc private func handleToggleLaunchAtLogin(_ sender: NSMenuItem) {
        let outcome = launchAtLogin.toggle()
        rebuildMenu()

        if case let .failed(message) = outcome {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Could Not Update Launch at Login"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            if launchAtLogin.state != .unavailable {
                alert.addButton(withTitle: "Open Login Items")
            }
            if alert.runModal() == .alertSecondButtonReturn {
                launchAtLogin.openSystemSettings()
            }
        }
    }

    @objc private func handleManualRefresh(_ sender: NSMenuItem) {
        triggerRefresh(rescheduleTimer: true)
    }

    @objc private func handleQuit(_ sender: NSMenuItem) {
        NSApp.terminate(nil)
    }

    private func triggerRefresh(rescheduleTimer: Bool) {
        guard !isRefreshing else {
            return
        }
        isRefreshing = true

        let requestedPath = preferences.selectedVolumePath
        let thresholds = preferences.thresholds
        let trackerSnapshot = cpuTracker

        workerQueue.async { [weak self] in
            var tracker = trackerSnapshot
            let discoveredVolumes = DiskCore.listVolumes()
            let resolvedPath: String
            if discoveredVolumes.contains(where: { $0.path == requestedPath }) {
                resolvedPath = requestedPath
            } else {
                resolvedPath = discoveredVolumes.first?.path ?? "/"
            }

            let snapshot = DiskCore.readSnapshot(path: resolvedPath, thresholds: thresholds)
            let cpuSample = tracker.sample()
            let payload = RefreshPayload(
                volumes: discoveredVolumes,
                resolvedVolumePath: resolvedPath,
                snapshot: snapshot,
                cpuSample: cpuSample
            )
            let updatedTracker = tracker

            DispatchQueue.main.async {
                guard let self else { return }
                self.isRefreshing = false
                self.cpuTracker = updatedTracker
                self.handleRefreshPayload(payload, rescheduleTimer: rescheduleTimer)
            }
        }
    }

    private func handleRefreshPayload(_ payload: RefreshPayload, rescheduleTimer: Bool) {
        volumes = payload.volumes
        if payload.resolvedVolumePath != preferences.selectedVolumePath {
            preferences.selectedVolumePath = payload.resolvedVolumePath
        }
        currentSnapshot = payload.snapshot
        lastCpuSample = payload.cpuSample

        applySnapshotToUI()
        evaluateThresholdAlert(for: payload.resolvedVolumePath, snapshot: payload.snapshot)

        if rescheduleTimer && !isScreenAsleep {
            scheduleNextPoll(afterSeconds: payload.cpuSample.nextIntervalSeconds)
        }
    }

    private func applySnapshotToUI() {
        updateStatusButton()
        rebuildMenu()
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else {
            return
        }

        let mode = preferences.metricMode
        guard let snapshot = currentSnapshot, snapshot.ok else {
            let key = RenderedStatusKey(percent: nil, level: .normal)
            if lastRenderedKey != key {
                lastRenderedKey = key
                button.image = FloppyGaugeRenderer.renderIcon(usedRatio: 0.0, level: .normal)
                button.attributedTitle = NSAttributedString(
                    string: " --%",
                    attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)]
                )
            }
            return
        }

        let percent = snapshot.usedPercent(for: mode)
        let ratio = snapshot.usedRatio(for: mode)
        let level = snapshot.pressureLevel(for: mode)
        let key = RenderedStatusKey(percent: percent, level: level)

        if lastRenderedKey != key {
            lastRenderedKey = key
            button.image = FloppyGaugeRenderer.renderIcon(usedRatio: ratio, level: level)
            button.attributedTitle = FloppyGaugeRenderer.attributedPercentage(percent, level: level)
        }
    }

    private func evaluateThresholdAlert(for volumePath: String, snapshot: DiskSnapshot) {
        guard snapshot.ok, preferences.notificationsEnabled else {
            return
        }

        let mode = preferences.metricMode
        let usedPercent = snapshot.usedPercent(for: mode)
        let nowSeconds = UInt64(Date().timeIntervalSince1970)
        var state = alertStates[volumePath] ?? DiskAlertState()
        let trigger = state.evaluate(
            usedPercent: usedPercent,
            nowSeconds: nowSeconds,
            policy: preferences.alertPolicy
        )
        alertStates[volumePath] = state

        guard trigger != .none else {
            return
        }

        let availableBytes = mode == .finder
            ? snapshot.finderAvailableBytes
            : snapshot.strictAvailableBytes
        notificationService.deliverAlert(
            trigger: trigger,
            volumeName: activeVolumeName(),
            usedPercent: usedPercent,
            availableBytes: availableBytes,
            mode: mode
        )
    }

    private func scheduleNextPoll(afterSeconds seconds: UInt64) {
        cancelTimer()

        let interval = max(seconds, 1)
        let leewaySeconds = max(interval / 5, 1)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now() + .seconds(Int(interval)),
            leeway: .seconds(Int(leewaySeconds))
        )
        timer.setEventHandler { [weak self] in
            self?.triggerRefresh(rescheduleTimer: true)
        }
        timer.resume()
        pollTimer = timer
    }

    private func cancelTimer() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        let mode = preferences.metricMode
        let volumeName = activeVolumeName()

        if let snapshot = currentSnapshot, snapshot.ok {
            let percent = snapshot.usedPercent(for: mode)
            menu.addItem(makeInfoItem("\(volumeName) — \(percent)% Full (\(mode.label))"))
            menu.addItem(.separator())
            menu.addItem(makeInfoItem("Total: \(DisketteFormatter.formatBytes(snapshot.totalBytes))"))
            menu.addItem(makeInfoItem(
                "Used (Finder): \(DisketteFormatter.formatBytes(snapshot.finderUsedBytes)) (\(snapshot.finderUsedPercent)%)"
            ))
            menu.addItem(makeInfoItem(
                "Used (Strict): \(DisketteFormatter.formatBytes(snapshot.strictUsedBytes)) (\(snapshot.strictUsedPercent)%)"
            ))
            menu.addItem(makeInfoItem("Purgeable: \(DisketteFormatter.formatBytes(snapshot.purgeableBytes))"))
            menu.addItem(makeInfoItem(
                "Available (Finder): \(DisketteFormatter.formatBytes(snapshot.finderAvailableBytes))"
            ))
            menu.addItem(makeInfoItem(
                "Available (Strict): \(DisketteFormatter.formatBytes(snapshot.strictAvailableBytes))"
            ))
        } else {
            menu.addItem(makeInfoItem("\(volumeName) — Unable to read capacity"))
        }

        let intervalText = DisketteFormatter.formatInterval(seconds: lastCpuSample.nextIntervalSeconds)
        let cpuText = DisketteFormatter.formatCpuPercent(lastCpuSample.utilization)
        menu.addItem(makeInfoItem("Polling: every \(intervalText) (CPU \(cpuText))"))

        menu.addItem(.separator())
        addVolumeSection()
        menu.addItem(.separator())
        addMetricSection(currentMode: mode)
        menu.addItem(.separator())
        addWarningSection()
        menu.addItem(.separator())
        addLaunchAtLoginItem()
        menu.addItem(.separator())

        let refreshItem = NSMenuItem(
            title: "Refresh Now",
            action: #selector(handleManualRefresh),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        let quitItem = NSMenuItem(
            title: "Quit Diskette",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func addVolumeSection() {
        menu.addItem(makeInfoItem("Volume"))
        let selectedPath = preferences.selectedVolumePath
        let list = volumes.isEmpty
            ? [MountedVolume(path: "/", name: "Macintosh HD", readOnly: false)]
            : volumes

        for volume in list {
            let suffix = volume.readOnly && volume.path != "/" ? " (Read-only)" : ""
            let item = NSMenuItem(
                title: "\(volume.name)\(suffix)",
                action: #selector(handleSelectVolume),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = volume.path
            item.state = (volume.path == selectedPath) ? .on : .off
            menu.addItem(item)
        }
    }

    private func addMetricSection(currentMode: DiskMetricMode) {
        menu.addItem(makeInfoItem("Metric"))

        let finderItem = NSMenuItem(
            title: "Finder / System Settings (includes purgeable)",
            action: #selector(handleSelectFinderMode),
            keyEquivalent: ""
        )
        finderItem.target = self
        finderItem.state = (currentMode == .finder) ? .on : .off
        menu.addItem(finderItem)

        let strictItem = NSMenuItem(
            title: "Strict / df (excludes purgeable)",
            action: #selector(handleSelectStrictMode),
            keyEquivalent: ""
        )
        strictItem.target = self
        strictItem.state = (currentMode == .strict) ? .on : .off
        menu.addItem(strictItem)
    }

    private func addWarningSection() {
        let thresholds = preferences.thresholds
        menu.addItem(makeInfoItem(
            "Warnings: Soft \(thresholds.softPercent)% · Hard \(thresholds.hardPercent)% · Cooldown \(preferences.cooldownMinutes)m"
        ))

        let notifyItem = NSMenuItem(
            title: "Enable Warning Notifications",
            action: #selector(handleToggleNotifications),
            keyEquivalent: ""
        )
        notifyItem.target = self
        notifyItem.state = preferences.notificationsEnabled ? .on : .off
        menu.addItem(notifyItem)

        let configureItem = NSMenuItem(
            title: "Configure Warnings…",
            action: #selector(handleConfigureWarnings),
            keyEquivalent: ","
        )
        configureItem.target = self
        menu.addItem(configureItem)
    }

    private func addLaunchAtLoginItem() {
        let state = launchAtLogin.state
        let title: String
        let itemState: NSControl.StateValue
        let enabled: Bool

        switch state {
        case .enabled:
            title = "Launch at Login"
            itemState = .on
            enabled = true
        case .disabled:
            title = "Launch at Login"
            itemState = .off
            enabled = true
        case .requiresApproval:
            title = "Launch at Login (Approve in System Settings…)"
            itemState = .mixed
            enabled = true
        case .unavailable:
            title = "Launch at Login (Run from Diskette.app)"
            itemState = .off
            enabled = false
        }

        let item = NSMenuItem(
            title: title,
            action: #selector(handleToggleLaunchAtLogin),
            keyEquivalent: ""
        )
        item.target = self
        item.state = itemState
        item.isEnabled = enabled
        menu.addItem(item)
    }

    private func activeVolumeName() -> String {
        let selectedPath = preferences.selectedVolumePath
        if let match = volumes.first(where: { $0.path == selectedPath }) {
            return match.name
        }
        return selectedPath == "/" ? "Macintosh HD" : selectedPath
    }

    private func makeInfoItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
