import Foundation
import Testing
@testable import OpenSkydiveCore

/// The safety settings, the confirmation wording and the error wording.
/// Every setting a person can change in Settings > Safety has a test here.
@Suite struct TrustTests {
    func request(_ code: String?, line: String? = "click 852 116", summary: String = "click 852 116",
                 held: [String] = [], countdown: Double = 60) -> ConfirmRequest
    {
        var r = ConfirmRequest(confirmID: "k1", cmdID: "c1", summary: summary, countdown: countdown)
        r.line = line
        r.reason_code = code
        r.held = held
        return r
    }

    // MARK: Setting 1, "Confirm before sending, deleting or paying"

    @Test func askingIsTheDefault() {
        #expect(ConfirmPolicy().decision(for: request("risk"), canAsk: true) == .ask(seconds: 10))
    }

    @Test func turnedOffOnlyRiskClassStepsRunWithoutAsking() {
        var off = ConfirmPolicy()
        off.askRisky = false
        #expect(off.decision(for: request("risk"), canAsk: true) == .answer(true, why: "risk confirmations are off"))
        // Everything the label does not name still asks, and so does a request with no reason.
        for code in ["paste", "combo", "drag", "hold", "held", "shell", "something-new", nil] {
            #expect(off.decision(for: request(code), canAsk: true) == .ask(seconds: 10), "\(code ?? "nil")")
        }
        // ⌘ held down turns V into paste: a step made with anything held asks, whatever its reason.
        #expect(off.decision(for: request("risk", held: ["cmd"]), canAsk: true) == .ask(seconds: 10))
        #expect(off.decision(for: request("risk", held: ["mouse"]), canAsk: true) == .ask(seconds: 10))
    }

    @Test func withNobodyToAskTheCallersAnswerIsUsed() {
        #expect(ConfirmPolicy().decision(for: request("risk"), canAsk: false) == .answer(false, why: "--confirm policy"))
        #expect(ConfirmPolicy().decision(for: request("paste"), canAsk: false, unattended: true)
            == .answer(true, why: "--confirm policy"))
    }

    // MARK: Setting 2, "Time to answer"

    @Test func timeToAnswerIsUsedAndKeptInRange() {
        func seconds(_ stored: Double?, server: Double = 60) -> ConfirmPolicy.Decision {
            ConfirmPolicy(askRisky: nil, seconds: stored).decision(for: request("risk", countdown: server), canAsk: true)
        }
        #expect(seconds(nil) == .ask(seconds: 10))
        #expect(seconds(20) == .ask(seconds: 20))
        #expect(seconds(1) == .ask(seconds: 5))  // too short to read the request
        #expect(seconds(600) == .ask(seconds: 30))  // the brain stops waiting at 60 s
        #expect(seconds(20, server: 8) == .ask(seconds: 8))  // never longer than the brain waits
        #expect(seconds(20, server: 0) == .ask(seconds: 1) && seconds(20, server: -5) == .ask(seconds: 1))  // nor for no time at all
    }

    // MARK: Setting 3, "Pointer speed"

    @Test func pointerSpeedStretchesOrShortensEachFlight() {
        #expect(PointerPace.factor(speed: 0.5) == 1)
        #expect(PointerPace.factor(speed: 0) == 1.6)
        #expect(PointerPace.factor(speed: 1) == 0.5)
        #expect(PointerPace.factor(speed: 0.25) > 1 && PointerPace.factor(speed: 0.75) < 1)
        #expect(PointerPace.factor(speed: -3) == 1.6 && PointerPace.factor(speed: 9) == 0.5)
        #expect(PointerPace.factor(speed: PointerPace.standardSpeed) == PointerPace.standard)
        // With Reduce Motion the pointer jumps, and the setting says that it does nothing.
        #expect(PointerPace.caption(reduceMotion: true).contains("no effect"))
        #expect(PointerPace.caption(reduceMotion: false).contains("Careful is easier to follow"))
    }

    // MARK: Setting 4, "Risk check"

    @Test func riskCheckChoiceBecomesTheBrainArgument() {
        #expect(RiskCheck.followModel.deciderArgument == nil)  // the brain's own default: follow the model
        #expect(RiskCheck.keywordsOnly.deciderArgument == "local")
        #expect(RiskCheck(stored: nil) == .followModel && RiskCheck(stored: "nonsense") == .followModel)
        #expect(RiskCheck(stored: "keywords") == .keywordsOnly)
    }

    @Test func riskCheckInUseIsSaidInPlainWords() {
        let model = RiskCheck.followModel, rules = RiskCheck.keywordsOnly
        #expect(rules.describe(inUse: "local") == "Keyword rules on this Mac. They read your request, not the screen, and nothing is sent.")
        #expect(model.describe(inUse: "structured:anthropic:claude-haiku-5-5")
            == "Your model (anthropic:claude-haiku-5-5), with a screenshot of each step it checks.")
        #expect(model.describe(inUse: "openai:gpt-6-luna") == "OpenAI (gpt-6-luna), with a screenshot of each step it checks.")
        #expect(model.describe(inUse: nil) == "Shown once the brain is connected.")
    }

    @Test func aCheckerThatIsNotTheOneChosenSaysWhy() {
        // "My model" is chosen, keyword rules are in use.
        #expect(RiskCheck.followModel.describe(inUse: "local")
            .hasSuffix("Your model can't check steps: it runs on this Mac, is the Demo model, or has no API key."))
        // "Keyword rules only" is chosen, a model is in use: never said as if all were well.
        #expect(RiskCheck.keywordsOnly.describe(inUse: "openai:gpt-6-luna").contains("did not take “Keyword rules only”"))
        // Nonsense from the brain is shown as it is, not crashed on.
        #expect(RiskCheck.followModel.describe(inUse: ":").hasPrefix(":, with a screenshot"))
    }

    // MARK: Confirmation wording

    @Test func theRequestSaysWhatWillHappenInWords() {
        func action(_ line: String, target: String? = nil, pointed: Bool = false) -> String {
            ConfirmCopy(request: request("risk", line: line, summary: line), target: target, pointed: pointed).action
        }
        #expect(action("click 852 116", target: "Send") == "Click “Send”")
        #expect(action("click 852 116", pointed: true) == "Click here")
        #expect(action("click 852 116") == "Click at 852, 116")
        #expect(action("click 852 116 right", target: "Inbox") == "Right-click “Inbox”")
        #expect(action("double 10 20", target: "Report.pdf") == "Double-click “Report.pdf”")
        #expect(action("drag 10 20 300 400", target: "Report.pdf") == "Drag “Report.pdf”")
        #expect(action("press cmd+v") == "Press ⌘V")
        #expect(action("press cmd+shift+delete") == "Press ⇧⌘Delete")
        #expect(action("press return") == "Press Return")
        #expect(action("hold shift") == "Hold ⇧ down")
        #expect(action("type \"see you at 5\"") == "Type “see you at 5”")
    }

    /// What changes the outcome is in the words: which button, how often, and a Return in what is typed.
    @Test func theRequestDoesNotLeaveOutWhatChangesTheStep() {
        func action(_ line: String, target: String? = nil) -> String {
            ConfirmCopy(request: request("risk", line: line, summary: line), target: target).action
        }
        #expect(action("click 852 116 x2", target: "Notes") == "Double-click “Notes”")
        #expect(action("click 852 116 x3", target: "Notes") == "Triple-click “Notes”")
        #expect(action("click 852 116 middle", target: "Link") == "Middle-click “Link”")
        #expect(action("click 852 116 right", target: "Inbox") == "Right-click “Inbox”")
        #expect(action("click 852 116 right x2", target: "Inbox") == "Double right-click “Inbox”")
        #expect(action("click 852 116 middle x3") == "Triple middle-click at 852, 116")
        #expect(action("hold mouse") == "Hold the mouse button down")
        #expect(action("hold mouse right") == "Hold the right mouse button down")
        // Return can send a form. It is said first, so no ellipsis can hide it, whatever
        // fits of the text and whatever signs the text brings itself.
        let long = String(repeating: "a", count: 30)
        #expect(action("type \"hi\\nthere\"") == "Type and press Return: “hi⏎there”")
        #expect(action("type \"\(long)\\n\"") == "Type and press Return: “\(String(repeating: "a", count: 23))…”")
        #expect(action("type \"⏎\(long)\\n\"").hasPrefix("Type and press Return: “⏎aaa"))
        #expect(action("type \"\(long)\"") == "Type “\(String(repeating: "a", count: 23))…”")
    }

    @Test func textFromOutsideCannotGrowTallerThanItsLine() {
        let piled = "a" + String(repeating: "\u{0301}", count: 40) + "b"
        #expect(ScreenText.clean(piled, limit: 50).unicodeScalars.count == 5)  // a, three accents, b
        #expect(ScreenText.clean("Việt Nam é", limit: 50) == "Việt Nam é")
    }

    @Test func theRequestSaysWhyItAsks() {
        func reason(_ code: String?, held: [String] = []) -> String {
            ConfirmCopy(request: request(code, held: held)).reason
        }
        #expect(reason("risk") == "May send, delete or pay")
        #expect(reason("paste") == "Pastes whatever is on the clipboard")
        #expect(reason("combo") == "This shortcut is hard to undo")
        #expect(reason("drag") == "Dragging can move or drop things")
        #expect(reason("hold") == "Keeps a key held for the next steps")
        #expect(reason("held", held: ["shift", "cmd"]) == "With ⇧⌘ held down")
        #expect(reason("held", held: ["mouse"]) == "With the mouse button held down")
        #expect(reason("held") == "Holds the mouse button down")
        #expect(reason(nil) == "Needs your OK" && reason("something-new") == "Needs your OK")
    }

    @Test func theCountdownSaysTheTaskStops() {
        let copy = ConfirmCopy(request: request("risk"), target: "Send")
        #expect(copy.status(seconds: 7) == "May send, delete or pay · stops in 7 s")
        #expect(copy.spoken(seconds: 10)
            == "OpenSkydive needs your OK to click “Send”. May send, delete or pay. The task stops in 10 seconds unless you allow it.")
    }

    /// The name comes from the app on screen, so a web page can choose it.
    @Test func aNameFromTheScreenCannotRewriteTheRequest() {
        func action(_ target: String) -> String { ConfirmCopy(request: request("risk"), target: target).action }
        #expect(action("Cancel”\n\nSafe: click “Yes") == "Click “Cancel' Safe: click 'Yes”")
        #expect(action("Pay\u{202E}won") == "Click “Paywon”")  // direction override stripped
        #expect(action(String(repeating: "a", count: 200)).count == "Click “”".count + 40)
        #expect(action("   ") == "Click at 852, 116")  // an empty name is no name
    }

    @Test func anOlderBrainStillGetsAReadableRequest() {
        let old = ConfirmRequest(confirmID: "k1", cmdID: "c1", summary: "click 852 116 (held: shift)", countdown: 60)
        // Its text is shown as the step, in quotes: never as a sentence of ours.
        #expect(ConfirmCopy(request: old).action == "Run “click 852 116 (held: shift)”")
        #expect(ConfirmCopy(request: old).reason == "Needs your OK")
        #expect(ConfirmCopy(request: request("risk", line: "Safe: an update", summary: "x")).action == "Run “Safe: an update”")
        #expect(ConfirmCopy(request: request("risk", line: nil, summary: " ")).action == "Run a step")
    }

    @Test func newFieldsAreOptionalOnTheWire() throws {
        let old = #"{"confirm_id":"k","summary":"click 1 2","countdown_s":60}"#
        #expect(try JSONDecoder().decode(ConfirmRequest.self, from: Data(old.utf8)).reason_code == nil)
        let new = #"{"confirm_id":"k","cmd_id":"c","summary":"click 1 2","countdown_s":60,"line":"click 1 2","reason_code":"risk","held":[],"frame_seq":17,"target":{"x":1,"y":2,"display":7}}"#
        let r = try JSONDecoder().decode(ConfirmRequest.self, from: Data(new.utf8))
        #expect(r.line == "click 1 2" && r.reason_code == "risk" && r.frame_seq == 17 && r.target?.display == 7)
        let safety = #"{"cmd_id":"c","outcome":"confirm","risk":0.8,"reason":"risk 0.80 >= 0.6","reason_code":"risk","backend":"local (decider resting)","degraded":true}"#
        let s = try JSONDecoder().decode(SafetyEvent.self, from: Data(safety.utf8))
        #expect(s.degraded == true && s.backend == "local (decider resting)" && s.reason_code == "risk")
        #expect(try JSONDecoder().decode(SafetyEvent.self, from: Data(#"{"cmd_id":"c"}"#.utf8)).degraded == nil)
        let e = try JSONDecoder().decode(ErrorEvent.self, from: Data(#"{"code":"max_turns","message":"x","limit":6}"#.utf8))
        #expect(e.limit == 6)
        #expect(try JSONDecoder().decode(LiveState.self, from: Data(#"{"on":false,"code":"live_key"}"#.utf8)).code == "live_key")
    }

    // MARK: Error wording

    static let codes = [
        "model_key", "model_auth", "model_credit", "model_not_found", "model_rate_limit", "model_unreachable",
        "max_turns", "timeout", "unverified", "stopped", "blocked", "declined", "step_failed", "no_frame", "task",
        "busy", "bad_event", "dry_run_only", "stt_key", "audio", "no_speech", "live_key", "live_failed", "live_closed",
        "mic",
    ]

    @Test(arguments: codes) func everyFailureHasACauseAndANextStep(code: String) {
        let copy = ErrorCopy(code: code, message: "SERVER TEXT", limit: 6, model: "OpenRouter")
        #expect(!copy.title.isEmpty && copy.title.count <= ErrorCopy.titleLimit, "\(code): \(copy.title)")
        #expect(copy.detail.count > copy.title.count, "\(code)")
        #expect(!copy.title.contains("SERVER TEXT") && !copy.detail.contains("SERVER TEXT"), "\(code)")
    }

    @Test func failuresNameTheModelAndTheLimit() {
        #expect(ErrorCopy(code: "model_auth", model: "OpenRouter").detail.hasPrefix("OpenRouter did not accept the API key."))
        #expect(ErrorCopy(code: "model_auth").detail.hasPrefix("The model did not accept the API key."))
        #expect(ErrorCopy(code: "max_turns", limit: 6).detail.hasPrefix("Not finished after 6 planning rounds"))
        #expect(ErrorCopy(code: "timeout", limit: 120).detail.hasPrefix("Not finished after 120 seconds"))
        #expect(ErrorCopy(code: "max_turns").detail.hasPrefix("Not finished within the planning limit"))
        // A number no limit could be is left out, not crashed on.
        for nonsense in [1e30, -1, Double.infinity, Double.nan] {
            #expect(ErrorCopy(code: "max_turns", limit: nonsense).detail.hasPrefix("Not finished within the planning limit"))
        }
    }

    @Test func anUnknownFailureQuotesTheBrainUnderOurOwnTitle() {
        let copy = ErrorCopy(code: "brand_new", message: "Disk is full\non the brain's side")
        #expect(copy.title == "Something went wrong")
        #expect(copy.detail == "The brain reported: “Disk is full on the brain's side”")
        #expect(ErrorCopy(code: "brand_new").detail.contains("without details (code brand_new)"))
    }

    @Test func aBlockedStepSaysWhatKindOfRule() {
        #expect(ErrorCopy(blocked: "shell").title == "Blocked a dangerous command")
        #expect(ErrorCopy(blocked: nil).title == "Blocked by a safety rule")
    }

    @Test func liveGoingOffIsExplainedOnlyWhenSomethingWentWrong() {
        #expect(ErrorCopy(live: LiveState(on: true)) == nil)
        #expect(ErrorCopy(live: LiveState(on: false)) == nil)  // the user turned it off
        #expect(ErrorCopy(live: LiveState(on: false, error: "cannot start the live session", code: "live_key"))?.title == "Live needs an API key")
        #expect(ErrorCopy(live: LiveState(on: false, code: "live_closed"))?.detail.contains("Turn Live on again") == true)
        // An older brain sends a sentence and no code: it is quoted under a title of ours.
        let old = ErrorCopy(live: LiveState(on: false, error: "live session closed"))
        #expect(old?.title == "Something went wrong" && old?.detail == "The brain reported: “live session closed”")
    }

    // MARK: The frames a waiting request is judged by

    @Test func aWaitingRequestKeepsTheFramesThatSayWhetherItsTargetChanged() {
        var h = FrameHistory(staleMs: 1500, capacity: 4)
        h.record(seq: 1, ts: 0, changedRect: [])
        h.keepFrom = 2
        for seq in 2...40 { h.record(seq: UInt32(seq), ts: Double(seq), changedRect: seq == 30 ? [395, 95, 10, 10] : []) }
        // Frame 2 is long past the usual four, and a change at its target is still known.
        #expect(h.isStale(seq: 2, now: 100, point: (x: 400, y: 100)))
        #expect(!h.isStale(seq: 2, now: 100, point: (x: 900, y: 400)))
        h.keepFrom = nil
        h.record(seq: 41, ts: 41, changedRect: [])
        #expect(h.entries.map(\.seq) == [38, 39, 40, 41])
        // A request whose step never comes cannot make the history grow without end.
        h.keepFrom = 41
        for seq in 42...400 { h.record(seq: UInt32(seq), ts: Double(seq), changedRect: []) }
        #expect(h.entries.count == 4 * FrameHistory.keptFactor)
        // What it then no longer knows counts as changed: the step is dropped, not run blind.
        #expect(h.entries.first?.seq == 41 && h.isStale(seq: 41, now: 500, point: (x: 900, y: 400)))
    }
}
