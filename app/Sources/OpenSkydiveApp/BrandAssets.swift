import AppKit
import SwiftUI

enum BrandAssets {
    static let icon = load("OpenSkydive", extension: "icns")
    static let menu = load("OpenSkydiveTemplate", extension: "png")

    private static func load(_ name: String, extension ext: String) -> NSImage {
        if let image = NSImage(named: name) { return image }
        #if DEBUG
        // 命令行直接运行调试版时，资源还没有装入应用包。
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        let url = resources.appendingPathComponent(name).appendingPathExtension(ext)
        if let image = NSImage(contentsOf: url) { return image }
        #endif
        return NSImage(systemSymbolName: "cursorarrow", accessibilityDescription: "OpenSkydive") ?? NSImage()
    }
}

struct AppMark: View {
    let size: CGFloat
    var body: some View {
        Image(nsImage: BrandAssets.icon)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

enum StatusIcon {
    private static let size = NSSize(width: 18, height: 18)

    static func image(running: Bool) -> NSImage {
        let icon = NSImage(size: size, flipped: true) { bounds in
            let badge = NSRect(x: 13.5, y: 0.5, width: 4, height: 4)
            if running {
                // 单色模板依靠透明间隙区分圆环和运行指示点。
                let mask = NSBezierPath(rect: bounds)
                mask.appendOval(in: badge.insetBy(dx: -1.25, dy: -1.25))
                mask.windingRule = .evenOdd
                NSGraphicsContext.saveGraphicsState()
                mask.addClip()
            }
            BrandAssets.menu.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            if running {
                NSGraphicsContext.restoreGraphicsState()
                NSColor.black.setFill()
                NSBezierPath(ovalIn: badge).fill()
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
