import AppKit
import UsageBarCore

@MainActor
enum StatusBarImageRenderer {
    static func render(chatGPT: Double?, claude: Double?, stale: Bool) -> NSImage {
        let size = NSSize(width: 28, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            drawBar(in: NSRect(x: 2, y: 8, width: 24, height: 4),
                    remaining: chatGPT, color: .systemBlue)
            drawBar(in: NSRect(x: 2, y: 2, width: 24, height: 4),
                    remaining: claude, color: .systemRed)
            if stale || chatGPT == nil || claude == nil {
                NSColor.systemOrange.setFill()
                NSBezierPath(ovalIn: NSRect(x: 24, y: 11, width: 3, height: 3)).fill()
            }
            return rect.width > 0
        }
        image.isTemplate = false
        return image
    }

    private static func drawBar(in track: NSRect, remaining: Double?, color: NSColor) {
        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()

        let width = BarGeometry.fillWidth(trackWidth: track.width, remaining: remaining)
        guard width > 0 else { return }
        color.setFill()
        let fillRect = NSRect(x: track.minX, y: track.minY, width: width, height: track.height)
        NSBezierPath(roundedRect: fillRect, xRadius: min(2, width / 2), yRadius: 2).fill()
    }

    static func accessibilityLabel(chatGPT: Double?, claude: Double?) -> String {
        func value(_ provider: String, _ remaining: Double?) -> String {
            guard let remaining else { return "\(provider) usage unavailable" }
            return "\(provider) \(Int((remaining * 100).rounded())) percent remaining"
        }
        return "\(value("ChatGPT", chatGPT)); \(value("Claude", claude))"
    }
}
