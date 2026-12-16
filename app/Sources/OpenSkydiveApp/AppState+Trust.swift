import OpenSkydiveClient
import OpenSkydiveCore

/// Settings > Safety, and what the brain reports back about risk checks,
/// failures and Live. The rules live in OpenSkydiveCore (ConfirmPolicy,
/// PointerPace, RiskCheck, ErrorCopy), where each one has a test.
extension AppState {
    func trustChanged(from old: TrustSettings) {
        trust.save(to: defaults)
        trust.apply(to: session, pointer: overlay.model)
        // The brain takes the risk check when it starts and when a session opens.
        if trust.riskCheck != old.riskCheck { brainSettingsChanged() }
    }

    /// A session we closed on purpose (reconnect, demo) reports late; only the current one counts.
    func observeTrust(_ s: ClientSession) {
        s.events.liveState = { [weak self, weak s] l in
            if let self, let s, self.session === s { self.liveChanged(l) }
        }
        s.events.error = { [weak self, weak s] e in
            if let self, let s, self.session === s { self.failed(e) }
        }
        s.events.safety = { [weak self, weak s] e, finished in
            if let self, let s, self.session === s { self.safety(e, finished: finished) }
        }
    }

    func connected(_ created: SessionCreated) {
        riskCheckInUse = created.decider
        riskCheckDegraded = false
    }

    /// Only a step that was scored says anything about the risk model.
    func safety(_ e: SafetyEvent, finished: Bool) {
        guard finished, let backend = e.backend, !backend.isEmpty else { return }
        riskCheckDegraded = e.degraded ?? false
    }

    func failed(_ e: ErrorEvent) {
        problem = ErrorCopy(code: e.code, message: e.message, limit: e.limit, model: settings.provider)
    }

    func liveChanged(_ l: LiveState) {
        liveDetail = l.on ? l.provider.map { "\($0.split(separator: ":").last ?? "") · \(Int((l.fps ?? 1).rounded())) fps" } : nil
        if !l.on && live { endLive(notify: false) }
        // Off here but on at the brain (an answer that crossed a quick off and on):
        // never let it go on watching the screen behind a switch that says off.
        if l.on && !live { session?.stopLive() }
        if let why = ErrorCopy(live: l) { problem = why }
    }

    func micFailed() {
        let why = ErrorCopy(code: "mic")
        problem = why
        overlay.model.showError(why.title)
    }
}
