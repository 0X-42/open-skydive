import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// Who answers a confirmation request, what becomes of the answer, and
/// which picture of the screen the step is then judged by.
@MainActor @Suite struct ConfirmFlowTests: ConfirmFixture {
    // MARK: Who answers

    @Test func aRiskyStepWaitsForTheUserByDefault() {
        let app = App()
        app.session.confirm(request("risk"))
        #expect(app.model.confirm?.id == "k1")
        #expect(app.model.state == .waiting)
        #expect(app.answers.isEmpty)
    }

    @Test func withRiskConfirmationsOffARiskyStepRunsAndTheLogSaysWhy() {
        let app = App(off())
        app.session.confirm(request("risk"))
        #expect(app.model.confirm == nil)
        #expect(app.answers == ["k1 yes"])
        #expect(app.log == ["confirmation approved: risk confirmations are off"])
    }

    @Test(arguments: ["paste", "combo", "drag", "hold", "held", "something-new", nil] as [String?])
    func withRiskConfirmationsOffEveryOtherReasonStillAsks(code: String?) {
        let app = App(off())
        app.session.confirm(request(code))
        #expect(app.model.confirm?.id == "k1")
        #expect(app.answers.isEmpty)
    }

    /// ⌘ held down turns V into paste, whatever reason the brain gives for asking.
    @Test func withRiskConfirmationsOffAStepMadeWithSomethingHeldStillAsks() {
        let app = App(off())
        var step = request("risk", line: "press v")
        step.held = ["cmd"]
        app.session.confirm(step)
        #expect(app.model.confirm?.id == "k1" && app.answers.isEmpty)
    }

    @Test func settingsChangedWhileConnectedApplyToTheNextRequest() {
        let app = App()
        app.session.confirmPolicy = off()
        app.session.confirm(request("risk"))
        #expect(app.model.confirm == nil && app.answers == ["k1 yes"])
    }

    @Test func withoutAPillTheCallersPolicyAnswers() {
        let denied = App(pill: false)
        denied.session.confirm(request("risk"))
        #expect(denied.log == ["confirmation denied: --confirm policy"] && denied.answers == ["k1 no"])
        let approved = App(pill: false, unattended: true)
        approved.session.confirm(request("paste"))
        #expect(approved.log == ["confirmation approved: --confirm policy"] && approved.answers == ["k1 yes"])
    }

    @Test func theTimeToAnswerComesFromSettings() {
        var policy = ConfirmPolicy()
        policy.seconds = 20
        let app = App(policy)
        app.session.confirm(request("risk"))
        #expect(app.model.confirm?.total == 20)
        let short = App(policy)
        short.session.confirm(request("risk", wait: 8))  // the brain gives up after 8 s, so the pill must not promise more
        #expect(short.model.confirm?.total == 8)
    }

    // MARK: The answer

    @Test func theUsersAnswerReachesTheBrainOnce() {
        let app = App()
        app.session.confirm(request("risk"))
        app.model.answerConfirm(true, id: "k1")
        app.model.answerConfirm(false, id: "k1")  // the pill is gone: a second press is nothing
        #expect(app.answers == ["k1 yes"])
    }

    @Test func noAnswerInTimeIsANo() {
        let app = App()
        app.session.confirm(request("risk"))
        let start = app.model.confirm!.start
        app.model.advance(pointer: .zero, now: start + 9.9)
        #expect(app.answers.isEmpty)
        app.model.advance(pointer: .zero, now: start + 10.1)
        #expect(app.answers == ["k1 no"] && app.model.confirm == nil)
    }

    /// The brain stops waiting on its own clock. A pill that still showed Allow
    /// after that would take an answer nobody is listening for.
    @Test func restingOnThePillHoldsTheCountdownButNotPastTheBrainsWait() {
        let app = App()
        app.session.confirm(request("risk", wait: 60))
        let start = app.model.confirm!.start
        app.model.hoverConfirm(true)
        app.model.advance(pointer: .zero, now: start + 30)
        #expect(app.model.confirm != nil && app.answers.isEmpty)  // past its ten seconds, held
        app.model.advance(pointer: .zero, now: start + 60.1)
        #expect(app.answers == ["k1 no"] && app.model.confirm == nil)
    }

    @Test func aRequestThatIsReplacedGetsANoAndItsButtonsCannotAnswerTheNextOne() {
        let app = App()
        app.session.confirm(request("risk"))
        app.session.confirm(request("paste", line: "press cmd+v", id: "k2"))
        #expect(app.answers == ["k1 no"])
        app.model.answerConfirm(true, id: "k1")  // a click that was on its way to the first pill
        #expect(app.answers == ["k1 no"] && app.model.confirm?.id == "k2")
        app.session.confirm(request("paste", line: "press cmd+v", id: "k2"))  // sent again: still the same request
        #expect(app.answers == ["k1 no"])
        app.model.answerConfirm(true, id: "k2")
        #expect(app.answers == ["k1 no", "k2 yes"])
    }

    // MARK: The picture a request was asked about

    func step(_ line: String, frame: UInt32 = 17) throws -> Envelope {
        let cmd = WireCommand(cmdID: "c1", line: line, frameSeq: frame, mode: InputMode.dryRun.rawValue)
        return event(EventType.commands, try JSONValue.from(CommandsEvent(cmds: [cmd])))
    }

    /// While the user decides, the screen moves on, far past the frames the
    /// app usually remembers. The step is still judged against its own frame.
    @Test func aStepIsDroppedWhenItsTargetChangedWhileTheUserDecided() async throws {
        func outcome(changeAt rect: [Int]) async throws -> [String] {
            let app = App()
            app.session.confirm(request("risk"))
            let now = app.session.clock.now()
            for seq in 18..<400 { app.session.history.record(seq: UInt32(seq), ts: now, changedRect: seq == 30 ? rect : []) }
            app.model.answerConfirm(true, id: "k1")
            app.session.handle(try step("click 400 100"))
            land(app.model)
            try await settle { !app.results.isEmpty }
            return app.results
        }
        #expect(try await outcome(changeAt: [395, 95, 10, 10]) == ["c1 stale_target"])
        #expect(try await outcome(changeAt: [900, 400, 10, 10]) == ["c1 ok"])  // something else changed: the step goes ahead
    }

    /// The model answered so late that its frame had left the app's memory
    /// before the request arrived. Nothing can say whether the target moved.
    @Test func aStepAllowedForAPictureTheAppNoLongerHasIsNotRunBlind() async throws {
        let app = App()
        app.session.latest = App.frame
        app.session.confirm(request("risk", frame: 5))
        #expect(app.model.confirm?.copy.action == "Click at 400, 100")
        app.model.answerConfirm(true, id: "k1")
        app.session.handle(try step("click 400 100", frame: 5))
        #expect(app.results == ["c1 stale_target"])
        // A step nobody was asked about is treated as it always was: it runs on the newest picture.
        let plain = App()
        plain.session.latest = App.frame
        plain.session.handle(try step("click 400 100", frame: 5))
        land(plain.model)
        try await settle { !plain.results.isEmpty }
        #expect(plain.results == ["c1 ok"])
    }

    @Test func aRequestIsTakenDownWhenItsSessionEnds() {
        let app = App()
        app.session.confirm(request("risk"))
        app.session.close()
        #expect(app.model.confirm == nil && app.model.state == .idle)
        #expect(app.answers.isEmpty && app.session.askedFrame == nil)
    }

    @Test func theFrameIsKeptForAsLongAsItsRequestMatters() throws {
        let app = App()
        app.session.confirm(request("risk"))
        for seq in 100..<300 { app.session.remember(UInt32(seq), App.frame) }
        #expect(app.session.frames[17] != nil && app.session.frames.count <= ClientSession.frameMemory)
        app.model.answerConfirm(true, id: "k1")
        #expect(app.session.askedFrame == 17)  // allowed: its step is still to come
        app.session.handle(try step("click 400 100"))
        #expect(app.session.askedFrame == nil && app.session.history.keepFrom == nil)

        let declined = App()
        declined.session.confirm(request("risk"))
        declined.model.answerConfirm(false, id: "k1")
        #expect(declined.session.askedFrame == nil)  // a no lets go of it at once
        for seq in 100..<300 { declined.session.remember(UInt32(seq), App.frame) }
        #expect(declined.session.frames[17] == nil)
    }
}
