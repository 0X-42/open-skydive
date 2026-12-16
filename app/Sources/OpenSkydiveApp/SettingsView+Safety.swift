import OpenSkydiveClient
import OpenSkydiveCore
import SwiftUI

/// Settings > Safety. Each control changes what `ConfirmPolicy`, `RiskCheck`
/// or the input mode decide; the captions say what stays on when it is off.
extension SettingsView {
    static let alwaysAsks = "Pasting, dragging, held keys, and delete or quit shortcuts always ask. "
        + "Commands OpenSkydive recognises as able to erase the disk, such as sudo or rm -rf, are always blocked."

    var safetySection: some View {
        Section(header: FormHeader("Safety")) {
            Toggle(isOn: askFirst) {
                caption("Ask before steps that may send, delete or pay",
                        state.trust.askBeforeRisky ? Self.alwaysAsks : "Off: these steps run without asking. \(Self.alwaysAsks)")
            }
            .alert("Run risky steps without asking?", isPresented: $confirmingOff) {
                Button("Turn Off", role: .destructive) { state.trust.askBeforeRisky = false }
                Button("Keep Asking", role: .cancel) {}
            } message: {
                Text("OpenSkydive will stop asking before steps that may send, delete or pay. \(Self.alwaysAsks)")
            }
            Stepper(value: $state.trust.confirmSeconds, in: ConfirmPolicy.secondsRange, step: 5) {
                HStack(alignment: .firstTextBaseline) {
                    caption("Time to answer", "Without an answer in time, the step is not run and the task stops.")
                    Spacer()
                    Text("\(Int(state.trust.confirmSeconds)) s").font(T.mono.monospacedDigit()).foregroundStyle(P.ink2)
                }
            }
            Picker(selection: $state.trust.riskCheck) {
                Text("My model").tag(RiskCheck.followModel)
                Text("Keyword rules only").tag(RiskCheck.keywordsOnly)
            } label: {
                caption("Risk check", "In use: \(state.trust.riskCheck.describe(inUse: state.riskCheckInUse))")
            }
            Toggle(isOn: $state.settings.driveConsent) {
                caption("Allow Drive mode", "Drive uses your real mouse and keyboard. Press Esc twice to stop.")
            }
            LabeledContent("Stop everything") { Text("Press Esc twice. Needs Input Monitoring.").foregroundStyle(P.ink2) }
        }
    }

    /// On goes straight through; off asks first.
    var askFirst: Binding<Bool> {
        Binding(get: { state.trust.askBeforeRisky }, set: { on in
            if on { state.trust.askBeforeRisky = true } else { confirmingOff = true }
        })
    }

    func caption(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(text).font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
