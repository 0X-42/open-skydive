import SwiftUI

/// 箭尖始终落在操作点上，非正方形预览按短边缩放并居中。
struct PointerShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let scale = side / Theme.Buddy.size
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX - side / 2 + x * scale, y: rect.midY - side / 2 + y * scale)
        }

        var pointer = Path()
        pointer.move(to: point(Theme.Buddy.tip.x, Theme.Buddy.tip.y))
        pointer.addQuadCurve(to: point(5.3, 3.4), control: point(4.2, 3))
        pointer.addLine(to: point(19, 8.2))
        pointer.addCurve(to: point(18.9, 11), control1: point(20.6, 8.8), control2: point(20.5, 10.5))
        pointer.addLine(to: point(16.1, 11.9))
        pointer.addQuadCurve(to: point(15.8, 13.1), control: point(15, 12.2))
        pointer.addLine(to: point(24.3, 21.6))
        pointer.addCurve(to: point(21.6, 24.3), control1: point(26.1, 23.4), control2: point(23.4, 26.1))
        pointer.addLine(to: point(13.1, 15.8))
        pointer.addQuadCurve(to: point(11.9, 16.1), control: point(12.2, 15))
        pointer.addLine(to: point(11, 18.9))
        pointer.addCurve(to: point(8.2, 19), control1: point(10.5, 20.5), control2: point(8.8, 20.6))
        pointer.addLine(to: point(3.4, 5.3))
        pointer.addQuadCurve(to: point(3, 3), control: point(3, 4.2))
        pointer.closeSubpath()
        return pointer
    }
}
