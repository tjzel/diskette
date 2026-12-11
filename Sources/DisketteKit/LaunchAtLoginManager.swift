import Foundation
import ServiceManagement

public enum LaunchAtLoginState: Equatable, Sendable {
    case enabled
    case disabled
    case requiresApproval
    case unavailable
}

public enum LaunchAtLoginOutcome: Equatable, Sendable {
    case updated(LaunchAtLoginState)
    case openedSettings
    case failed(String)
}

public protocol LoginItemControlling {
    var isAvailable: Bool { get }
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
    func openSystemSettings()
}

public struct MainAppLoginItemController: LoginItemControlling {
    public init() {}

    public var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    public var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }

    public func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

public final class LaunchAtLoginManager {
    private let controller: LoginItemControlling

    public init(controller: LoginItemControlling = MainAppLoginItemController()) {
        self.controller = controller
    }

    public var state: LaunchAtLoginState {
        guard controller.isAvailable else {
            return .unavailable
        }
        return mapStatus(controller.status)
    }

    public func toggle() -> LaunchAtLoginOutcome {
        switch state {
        case .unavailable:
            return .failed("Launch at Login requires running the bundled Diskette.app.")
        case .requiresApproval:
            controller.openSystemSettings()
            return .openedSettings
        case .enabled:
            do {
                try controller.unregister()
                return .updated(state)
            } catch {
                return .failed(error.localizedDescription)
            }
        case .disabled:
            do {
                try controller.register()
                return .updated(state)
            } catch {
                let current = state
                if current == .requiresApproval {
                    return .updated(.requiresApproval)
                }
                return .failed(error.localizedDescription)
            }
        }
    }

    public func openSystemSettings() {
        guard controller.isAvailable else {
            return
        }
        controller.openSystemSettings()
    }

    private func mapStatus(_ status: SMAppService.Status) -> LaunchAtLoginState {
        switch status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .disabled
        @unknown default:
            return .disabled
        }
    }
}
