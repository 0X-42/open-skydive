import CoreGraphics
import Foundation

/// 指针沿向上拱起的二次贝塞尔曲线移动，到达目标时触发点击。
/// 使用 Quartz 全局坐标，Y 轴向下。
public struct Flight: Equatable, Sendable {
    public var start: CGPoint
    public var control: CGPoint
    public var end: CGPoint
    public var duration: Double
    public var startTime: Double

    public static func plan(from s: CGPoint, to t: CGPoint, at time: Double) -> Flight {
        let dx = t.x - s.x, dy = t.y - s.y
        let d = max(0.001, hypot(dx, dy))
        let mid = CGPoint(x: (s.x + t.x) / 2, y: (s.y + t.y) / 2)
        // The two unit normals of S->T; pick the one pointing up the screen (negative Y).
        var n = CGPoint(x: -dy / d, y: dx / d)
        if n.y > 0 || (n.y == 0 && n.x > 0) { n = CGPoint(x: -n.x, y: -n.y) }
        let lift = Theme.Buddy.arcLift(d)
        let c = CGPoint(x: mid.x + n.x * lift, y: mid.y + n.y * lift)
        return Flight(start: s, control: c, end: t, duration: Theme.Buddy.flightDuration(d), startTime: time)
    }

    public static func easeInOutCubic(_ u: Double) -> Double {
        u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
    }

    /// Linear progress 0...1 at `time`.
    public func progress(at time: Double) -> Double { min(max((time - startTime) / duration, 0), 1) }
    public func finished(at time: Double) -> Bool { time >= startTime + duration }

    public func point(_ e: Double) -> CGPoint {
        let a = (1 - e) * (1 - e), b = 2 * (1 - e) * e, c = e * e
        return CGPoint(x: a * start.x + b * control.x + c * end.x, y: a * start.y + b * control.y + c * end.y)
    }

    public func tangent(_ e: Double) -> CGPoint {
        CGPoint(x: 2 * (1 - e) * (control.x - start.x) + 2 * e * (end.x - control.x),
                y: 2 * (1 - e) * (control.y - start.y) + 2 * e * (end.y - control.y))
    }

    /// 指定时刻的指针位置、倾角（度）和缩放比例。
    public func pose(at time: Double) -> (point: CGPoint, tilt: Double, scale: Double) {
        let u = progress(at: time)
        let e = Self.easeInOutCubic(u)
        let tan = tangent(e)
        // 指针静止时朝向左上方（-135 度），移动时朝行进方向偏转。
        var angle = atan2(tan.y, tan.x) * 180 / .pi + 135
        while angle > 180 { angle -= 360 }
        while angle < -180 { angle += 360 }
        let w = sin(.pi * u)
        let tilt = max(-Theme.Buddy.maxTilt, min(Theme.Buddy.maxTilt, angle * w))
        return (point(e), tilt, 1 + 0.12 * w)
    }

    /// 从新到旧返回轨迹采样点的位置、直径和不透明度。
    public func trail(at time: Double) -> [(CGPoint, CGFloat, Double)] {
        guard !finished(at: time) else { return [] }
        var out: [(CGPoint, CGFloat, Double)] = []
        let n = Theme.Buddy.trailSamples
        for i in 1...n {
            let t = time - Double(i) * Theme.Buddy.trailStep
            guard t > startTime else { break }
            let k = Double(i - 1) / Double(n - 1)
            out.append((point(Self.easeInOutCubic(progress(at: t))), CGFloat(7 - 6 * k), 0.45 * (1 - k)))
        }
        return out
    }
}
