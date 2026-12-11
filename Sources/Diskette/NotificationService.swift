import DisketteKit
import Foundation
import UserNotifications

@MainActor
final class NotificationService {
    private let canUseNotificationCenter: Bool

    init() {
        self.canUseNotificationCenter = Bundle.main.bundleIdentifier != nil
    }

    func requestAuthorizationIfNeeded() {
        guard canUseNotificationCenter else {
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
        }
    }

    func deliverAlert(
        trigger: AlertTrigger,
        volumeName: String,
        usedPercent: UInt8,
        availableBytes: UInt64,
        mode: DiskMetricMode
    ) {
        guard canUseNotificationCenter, trigger != .none else {
            return
        }

        let content = UNMutableNotificationContent()
        let availableText = DisketteFormatter.formatBytes(availableBytes)
        switch trigger {
        case .softWarning:
            content.title = "\(volumeName) is \(usedPercent)% full"
            content.body = "Soft warning reached (\(mode.label) metric). \(availableText) remaining."
            content.sound = .default
        case .hardWarning:
            content.title = "\(volumeName) is critically full (\(usedPercent)%)"
            content.body = "Hard warning reached (\(mode.label) metric). Only \(availableText) remaining."
            content.sound = .defaultCritical
        case .none:
            return
        }

        let identifier = "diskette.alert.\(volumeName).\(trigger.rawValue)"
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
