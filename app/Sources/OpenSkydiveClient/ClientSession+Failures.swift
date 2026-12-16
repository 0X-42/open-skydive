import OpenSkydiveCore

/// What the pill and the app are told when a task fails or Live goes off.
/// The words come from ErrorCopy: the brain sends a code, never a sentence to show.
extension ClientSession {
    func failed(_ e: ErrorEvent) {
        // Not over a request that waits for its answer (asking for something else
        // meanwhile says "busy"); the menu-bar panel shows the failure either way.
        if overlay?.model.confirm == nil {
            overlay?.model.showError(ErrorCopy(code: e.code, message: e.message, limit: e.limit).title)
        }
        events.error(e)
    }

    func liveChanged(_ l: LiveState) {
        if !l.on { voice.flush() }
        overlay?.model.set(state: l.on ? .listening : .idle)
        events.liveState(l)
        // Last, so the app's own tidying up cannot wipe the reason from the pill.
        if let why = ErrorCopy(live: l) { overlay?.model.showError(why.title) }
        // The model ended Live itself. The app has closed its mic by now: tell the
        // brain, which until then drops what the mic still sent.
        if !l.on, l.code != nil { send(EventType.liveStop, [String: String]()) }
    }
}
