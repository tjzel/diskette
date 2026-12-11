import AppKit
import DisketteKit

@MainActor
enum ThresholdSettingsDialog {
    static func present(preferences: DiskettePreferences, onSave: () -> Void) {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Disk Warning Settings"
        alert.informativeText = "Configure fullness percentages and repeat cooldown for disk alerts."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let currentThresholds = preferences.thresholds
        let softField = makeNumberField(value: Int(currentThresholds.softPercent))
        let hardField = makeNumberField(value: Int(currentThresholds.hardPercent))
        let cooldownField = makeNumberField(value: preferences.cooldownMinutes)
        let enabledCheckbox = NSButton(
            checkboxWithTitle: "Send macOS notifications when thresholds are crossed",
            target: nil,
            action: nil
        )
        enabledCheckbox.state = preferences.notificationsEnabled ? .on : .off

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Soft warning (%):"), softField],
            [NSTextField(labelWithString: "Hard warning (%):"), hardField],
            [NSTextField(labelWithString: "Cooldown (minutes):"), cooldownField],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing

        let container = NSStackView(views: [grid, enabledCheckbox])
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 12
        container.frame = NSRect(x: 0, y: 0, width: 340, height: 118)
        alert.accessoryView = container

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            return
        }

        let soft = UInt8(clamping: softField.integerValue)
        let hard = UInt8(clamping: hardField.integerValue)
        preferences.thresholds = DiskThresholds(softPercent: soft, hardPercent: hard)
        preferences.cooldownMinutes = cooldownField.integerValue
        preferences.notificationsEnabled = (enabledCheckbox.state == .on)
        onSave()
    }

    private static func makeNumberField(value: Int) -> NSTextField {
        let field = NSTextField(string: "\(value)")
        field.alignment = .right
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = 1
        formatter.maximum = 1_440
        field.formatter = formatter
        field.widthAnchor.constraint(equalToConstant: 72).isActive = true
        return field
    }
}
