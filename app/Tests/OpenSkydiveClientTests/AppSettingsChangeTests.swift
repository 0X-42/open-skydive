import AppKit
import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// What a changed setting does to what is already running: the pointer, what
/// the model may see, and the session that is open. Nothing here reads or
/// writes this Mac's preferences.
@MainActor @Suite struct AppSettingsChangeTests {
    func fresh() -> AppSettings { AppSettings(defaults: MemoryStore()) }


    @Test func thePointerAndWhatTheModelSeesFollowTheSettings() {
        let overlay = OverlayController()
        var s = fresh()
        s.apply(to: overlay)
        #expect(overlay.model.visible && overlay.model.followPointer && !overlay.visibleToCapture)
        s.showBuddy = false
        s.followCursor = false
        s.letModelSeeOpenSkydive = true
        s.apply(to: overlay)
        #expect(!overlay.model.visible && !overlay.model.followPointer && overlay.visibleToCapture)
        s.letModelSeeOpenSkydive = false
        s.apply(to: overlay)
        #expect(!overlay.visibleToCapture)
    }

    /// The overlay is rebuilt whenever the displays change. A panel built after
    /// the switch was turned on must still be on the side the switch says.
    @Test func aPanelBuiltAfterTheSwitchIsOnTheSideItSays() {
        #expect(OverlayController.sharing(visibleToCapture: true) == .readOnly)
        #expect(OverlayController.sharing(visibleToCapture: false) == .none)
    }

    @Test func aSessionEndsOnlyWhenWhatItWasMadeWithChanges() {
        let base = fresh()
        func ends(_ edit: (inout AppSettings) -> Void) -> Bool {
            var s = base
            edit(&s)
            return s.needsNewSession(since: base)
        }
        #expect(ends { $0.mode = .dryRun })
        #expect(ends { $0.letModelSeeOpenSkydive = true })  // the capture filter is fixed when a session starts
        #expect(!ends { $0.showBuddy = false })
        #expect(!ends { $0.followCursor = false })
        #expect(!ends { $0.autoStartBrain = false })
        #expect(!ends { $0.driveConsent = true })  // allowing Drive changes nothing until it is picked
        // The address and the model are applied when they are submitted, not at every keystroke.
        #expect(!ends { $0.brainURL = "ws://example.com/v1/session" })
        #expect(!ends { $0.model = "other" })
        var allowed = base
        allowed.driveConsent = true
        allowed.mode = .drive
        var taken = allowed
        taken.driveConsent = false
        #expect(taken.needsNewSession(since: allowed))  // consent taken back while in Drive: the session goes
        // The brain was told "consent" when the session began and goes on believing it, in any mode.
        var consented = base
        consented.driveConsent = true
        var revoked = consented
        revoked.driveConsent = false
        #expect(revoked.needsNewSession(since: consented))
        // The scripted model never clicks, so choosing it is a mode change; another real model is not.
        #expect(ends { $0.choose(provider: "Demo") })
        #expect(!ends { $0.choose(provider: "Anthropic") })
    }

    /// The three things every change does, in one place: the app calls this and nothing else.
    @Test func aChangeIsKeptShownAndSaysWhetherTheSessionMustGo() {
        let store = MemoryStore(), overlay = OverlayController()
        // Each step starts from what the one before left, so no step is carried by an earlier change.
        var before = fresh()
        var s = before
        s.showBuddy = false
        #expect(!s.changed(from: before, store: store, overlay: overlay))
        #expect(store.values["showBuddy"] as? Bool == false && !overlay.model.visible)
        before = s
        s.letModelSeeOpenSkydive = true
        #expect(s.changed(from: before, store: store, overlay: overlay))
        #expect(store.values["seeOpenSkydive"] as? Bool == true && overlay.visibleToCapture)
        before = s
        s.mode = .dryRun
        #expect(s.changed(from: before, store: store, overlay: overlay))
        #expect(store.values["mode"] as? String == InputMode.dryRun.rawValue)
    }
}
