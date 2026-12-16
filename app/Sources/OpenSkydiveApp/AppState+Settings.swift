import Foundation
import OpenSkydiveClient
import OpenSkydiveCore

/// Settings > General, Models, Privacy and Allow Drive mode. The rules live in
/// OpenSkydiveClient (AppSettings, KeyVault), where each one has a test.
extension AppState {
    func settingsChanged(from old: AppSettings) {
        guard settings.changed(from: old, store: defaults, overlay: overlay) else { return }
        // The next request opens a session with the new settings.
        endSession("Stopped: a setting changed.")
    }

    /// The open session goes, and with it whatever it was in the middle of. Live and talking end too.
    /// A request still waiting for a session (the brain may be starting) was typed under the old
    /// settings, so it goes as well.
    func endSession(_ why: String) {
        failPending(why)
        guard session != nil else { return }
        dropSession(why)
        status = .off
        endLive(notify: false)
        if listening {
            mic.stop()
            listening = false
        }
        overlay.model.set(state: .idle)
    }

    /// Closes the session; what it was doing is over, and no step of a new one belongs to it.
    func dropSession(_ why: String) {
        session?.close()
        session = nil
        sessionOver(why)
    }

    /// A session is over, closed by us or lost: its tasks stop, and the icon and pointer rest
    /// (unless the mic is open, which the pointer shows).
    func sessionOver(_ why: String) {
        stopUnfinishedTasks(why)
        label = .idle
        if !live && !listening { overlay.model.set(state: .idle) }
    }

    /// Nobody is left to finish them: they are stopped, not running.
    func stopUnfinishedTasks(_ why: String) {
        var stopped = false
        for i in tasks.indices where tasks[i].state == "active" || tasks[i].state == "queued" {
            tasks[i].state = "stopped"
            tasks[i].ended = Date()
            tasks[i].notes.append(why)
            stopped = true
        }
        if stopped { HistoryStore.save(tasks) }
    }
}
