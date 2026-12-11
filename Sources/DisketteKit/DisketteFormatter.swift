import Foundation

public enum DisketteFormatter {
    public static func formatBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))))
    }

    public static func formatPercent(_ percent: UInt8) -> String {
        "\(percent)%"
    }

    public static func formatInterval(seconds: UInt64) -> String {
        let minutes = seconds / 60
        let remainingSeconds = seconds % 60
        if minutes == 0 {
            return "\(remainingSeconds)s"
        }
        if remainingSeconds == 0 {
            return "\(minutes)m"
        }
        return "\(minutes)m \(remainingSeconds)s"
    }

    public static func formatCpuPercent(_ utilization: Double) -> String {
        let clamped = min(max(utilization, 0.0), 1.0)
        return "\(Int((clamped * 100.0).rounded()))%"
    }
}
