import AppKit

public enum FloppyGaugeRenderer {
    public static let iconSize = NSSize(width: 16, height: 16)

    public static func renderIcon(usedRatio: Double, level: DiskPressureLevel) -> NSImage {
        let clampedRatio = min(max(usedRatio, 0.0), 1.0)
        let image = NSImage(size: iconSize, flipped: true) { _ in
            drawFloppy(usedRatio: clampedRatio, level: level)
            return true
        }
        image.isTemplate = (level == .normal)
        return image
    }

    public static func attributedPercentage(
        _ percent: UInt8,
        level: DiskPressureLevel
    ) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
        ]
        if level == .hardWarning {
            attributes[.foregroundColor] = NSColor.systemRed
        }
        return NSAttributedString(string: " \(percent)%", attributes: attributes)
    }

    private static func drawFloppy(usedRatio: Double, level: DiskPressureLevel) {
        let strokeColor: NSColor
        let fillColor: NSColor
        let labelStrokeAlpha: CGFloat

        switch level {
        case .normal:
            strokeColor = .black
            fillColor = .black
            labelStrokeAlpha = 0.5
        case .softWarning:
            strokeColor = .labelColor
            fillColor = .systemOrange
            labelStrokeAlpha = 0.45
        case .hardWarning:
            strokeColor = .systemRed
            fillColor = .systemRed
            labelStrokeAlpha = 0.6
        }

        drawOuterBody(strokeColor: strokeColor)
        drawShutter(strokeColor: strokeColor)
        drawLabelWindow(
            usedRatio: usedRatio,
            strokeColor: strokeColor.withAlphaComponent(labelStrokeAlpha),
            fillColor: fillColor
        )
    }

    private static func drawOuterBody(strokeColor: NSColor) {
        let body = NSBezierPath()
        body.move(to: NSPoint(x: 2.0, y: 0.5))
        body.line(to: NSPoint(x: 11.5, y: 0.5))
        body.line(to: NSPoint(x: 15.5, y: 4.5))
        body.line(to: NSPoint(x: 15.5, y: 14.0))
        body.curve(
            to: NSPoint(x: 13.8, y: 15.5),
            controlPoint1: NSPoint(x: 15.5, y: 15.0),
            controlPoint2: NSPoint(x: 14.8, y: 15.5)
        )
        body.line(to: NSPoint(x: 2.0, y: 15.5))
        body.curve(
            to: NSPoint(x: 0.5, y: 13.8),
            controlPoint1: NSPoint(x: 1.0, y: 15.5),
            controlPoint2: NSPoint(x: 0.5, y: 14.8)
        )
        body.line(to: NSPoint(x: 0.5, y: 2.2))
        body.curve(
            to: NSPoint(x: 2.0, y: 0.5),
            controlPoint1: NSPoint(x: 0.5, y: 1.2),
            controlPoint2: NSPoint(x: 1.0, y: 0.5)
        )
        body.close()
        body.lineWidth = 1.25
        body.lineJoinStyle = .round
        strokeColor.setStroke()
        body.stroke()
    }

    private static func drawShutter(strokeColor: NSColor) {
        let shutter = NSBezierPath(
            roundedRect: NSRect(x: 4.0, y: 0.7, width: 6.5, height: 4.2),
            xRadius: 0.6,
            yRadius: 0.6
        )
        shutter.lineWidth = 1.0
        strokeColor.setStroke()
        shutter.stroke()

        let slot = NSBezierPath(rect: NSRect(x: 8.2, y: 1.7, width: 1.1, height: 2.2))
        strokeColor.setFill()
        slot.fill()
    }

    private static func drawLabelWindow(
        usedRatio: Double,
        strokeColor: NSColor,
        fillColor: NSColor
    ) {
        let frameRect = NSRect(x: 3.0, y: 7.5, width: 10.0, height: 7.6)
        let framePath = NSBezierPath(roundedRect: frameRect, xRadius: 1.0, yRadius: 1.0)
        framePath.lineWidth = 0.9
        strokeColor.setStroke()
        framePath.stroke()

        let maxFillHeight: CGFloat = 6.9
        let fillHeight = CGFloat(usedRatio) * maxFillHeight
        guard fillHeight >= 0.4 else {
            return
        }

        let fillRect = NSRect(
            x: 3.5,
            y: 14.8 - fillHeight,
            width: 9.0,
            height: fillHeight
        )
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 0.5, yRadius: 0.5)
        fillColor.setFill()
        fillPath.fill()
    }
}
