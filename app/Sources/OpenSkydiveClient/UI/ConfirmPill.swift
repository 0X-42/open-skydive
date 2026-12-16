import OpenSkydiveCore
import SwiftUI

/// The request for an OK: countdown ring, what will happen, why it asks, and
/// the two answers. Replaces the label pill. No answer in time means no, and a
/// no stops the task, so the buttons and the second line say exactly that.
public struct ConfirmPill: View {
    public let copy: ConfirmCopy
    public let remaining: Double
    public let total: Double
    public var hovering = false
    public var onApprove: () -> Void
    public var onCancel: () -> Void

    public init(copy: ConfirmCopy, remaining: Double, total: Double, hovering: Bool = false,
                onApprove: @escaping () -> Void, onCancel: @escaping () -> Void)
    {
        self.copy = copy
        self.remaining = remaining
        self.total = total
        self.hovering = hovering
        self.onApprove = onApprove
        self.onCancel = onCancel
    }

    public var body: some View {
        let secs = Int(remaining.rounded(.up))
        HStack(spacing: 9) {
            ZStack {
                Circle().stroke(hovering ? Theme.Palette.hold.opacity(0.2) : Theme.Palette.ink.opacity(0.12), lineWidth: 2.2)
                Circle().trim(from: 0, to: total > 0 ? remaining / total : 0)
                    .stroke(Theme.Palette.hold, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(secs)").font(Theme.Typography.monoStrong).foregroundStyle(Theme.Palette.ink)
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(copy.action).font(Theme.Typography.label).foregroundStyle(Theme.Palette.ink)
                Text(copy.status(seconds: secs)).font(Theme.Typography.caption.monospacedDigit()).foregroundStyle(Theme.Palette.ink2)
            }
            .lineLimit(1)
            .frame(maxWidth: Self.textWidth, alignment: .leading)
            Rectangle().fill(Theme.Palette.hairlineStrong).frame(width: 0.5, height: 22)
            Button("Stop task", action: onCancel)
                .buttonStyle(PillTextButton(color: Theme.Palette.ink, filled: true))
                .keyboardShortcut(.cancelAction)
            Button("Allow", action: onApprove)
                .buttonStyle(PillTextButton(color: Theme.Palette.canopy, filled: false))
                .keyboardShortcut(.defaultAction)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: Self.height)
        .floatingSurface(Capsule(), material: .ultraThinMaterial)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(copy.spoken(seconds: secs))
        .accessibilityAction(named: "Stop task", onCancel)
        .accessibilityAction(named: "Allow", onApprove)
    }

    static let height: CGFloat = 44
    /// Longer text is cut with an ellipsis, so the buttons are always in the
    /// pill and the pill always fits its box (PillPlacement.box).
    static let textWidth: CGFloat = 340
}

struct PillTextButton: ButtonStyle {
    let color: Color
    let filled: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typography.label)
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Capsule().fill(filled ? Theme.Palette.ink.opacity(configuration.isPressed ? 0.14 : 0.07) : .clear))
            .contentShape(Capsule())
    }
}
