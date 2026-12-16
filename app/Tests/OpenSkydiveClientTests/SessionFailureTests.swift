import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// What the user is shown when a task, a step or Live fails.
@MainActor @Suite struct SessionFailureTests: ConfirmFixture {
    @Test func aFailureShowsTheAppsOwnWordsNotTheBrains() {
        let app = App()
        var seen = [ErrorEvent]()
        app.session.events.error = { seen.append($0) }
        app.session.handle(event(EventType.error, ["code": "model_key", "message": "The model has no API key"]))
        #expect(app.model.state == .error && app.model.labelText == "The model needs an API key")
        #expect(seen.map(\.code) == ["model_key"])
        app.session.handle(event(EventType.error, ["code": "max_turns", "message": "x", "limit": 6]))
        #expect(app.model.labelText == "Stopped at the planning limit" && seen.last?.limit == 6)
    }

    @Test func aRequestStaysUpWhileTheUserTalksOrSomethingElseFails() {
        let app = App()
        var seen = [String]()
        app.session.events.error = { seen.append($0.code) }
        app.session.confirm(request("risk"))
        app.session.handle(event(EventType.liveActivity, ["who": "user", "active": true]))
        app.session.handle(event(EventType.error, ["code": "busy", "message": "x"]))
        #expect(app.model.confirm?.id == "k1" && app.model.state == .waiting && app.answers.isEmpty)
        #expect(seen == ["busy"])  // the menu-bar panel still hears of it
    }

    @Test func aBlockedStepSaysWhatKindOfRuleStoppedIt() {
        let app = App()
        let blocked: JSONValue = ["cmd_id": "c1", "outcome": "block", "reason": "dangerous shell text", "reason_code": "shell"]
        app.session.handle(event(EventType.safetyFinished, blocked))
        #expect(app.model.labelText == "Blocked a dangerous command")
        let allowed: JSONValue = ["cmd_id": "c2", "outcome": "allow", "backend": "local", "degraded": false]
        app.model.set(state: .working)
        app.session.handle(event(EventType.safetyFinished, allowed))
        #expect(app.model.state == .working)
    }

    @Test func liveGoingOffSaysWhy() {
        let app = App()
        app.session.handle(event(EventType.liveState, ["on": false, "error": "cannot start the live session", "code": "live_key"]))
        #expect(app.model.labelText == "Live needs an API key")
        // The app tidies up when Live goes off; that must not wipe the reason from the pill.
        app.session.events.liveState = { state in if !state.on { app.model.set(state: .idle) } }
        app.session.handle(event(EventType.liveState, ["on": false, "error": "live session closed", "code": "live_closed"]))
        #expect(app.model.state == .error && app.model.labelText == "Live ended")
        // Both times the model ended Live by itself: the brain is told once the app has closed its mic.
        #expect(app.sent.filter { $0.type == EventType.liveStop }.count == 2)
        app.session.handle(event(EventType.liveState, ["on": false]))  // the user turned it off
        #expect(app.model.state == .idle && app.sent.filter { $0.type == EventType.liveStop }.count == 2)
    }
}
