import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// Settings > Safety and Pointer speed, from what is stored to what a session
/// and the pointer do with it. Nothing here reads or writes this Mac's preferences.
@MainActor @Suite struct TrustSettingsTests: ConfirmFixture {
    @Test func withNothingStoredItAsksWaitsTenSecondsAndUsesTheUsersModel() {
        let trust = TrustSettings(defaults: MemoryStore())
        #expect(trust.askBeforeRisky && trust.confirmSeconds == 10 && trust.riskCheck == .followModel)
        #expect(trust.speed == PointerPace.standardSpeed && trust.policy == ConfirmPolicy())
    }

    @Test func whatIsSavedIsWhatTheNextLaunchReads() {
        let store = MemoryStore()
        var trust = TrustSettings(defaults: store)
        trust.askBeforeRisky = false
        trust.confirmSeconds = 20
        trust.riskCheck = .keywordsOnly
        trust.speed = 1
        trust.save(to: store)
        #expect(TrustSettings(defaults: store) == trust)
        // Renaming a key would quietly put everyone's choice back to the default.
        #expect(Set(store.values.keys) == ["askBeforeRisky", "confirmSeconds", "riskCheck", "speed"])
    }

    @Test func aStoredValueNobodyCouldHaveChosenFallsBackToTheSafeOne() {
        let store = MemoryStore()
        store.values = ["confirmSeconds": 900.0, "askBeforeRisky": "yes please", "riskCheck": "cloud"]
        let trust = TrustSettings(defaults: store)
        #expect(trust.askBeforeRisky && trust.confirmSeconds == ConfirmPolicy.secondsRange.upperBound && trust.riskCheck == .followModel)
    }

    /// The two settings this one replaced never did anything. What they hold
    /// is not taken for a choice: "off" there must not turn confirmations off here.
    @Test func theOldSettingsThatDidNothingAreNotReadAsAChoice() {
        let store = MemoryStore()
        store.values = ["confirmRisky": false, "countdown": 3]
        #expect(TrustSettings(defaults: store).policy == ConfirmPolicy())
    }

    @Test func aChangeReachesTheOpenSessionAndThePointerAtOnce() {
        let app = App()
        var trust = TrustSettings(defaults: MemoryStore())
        trust.askBeforeRisky = false
        trust.confirmSeconds = 25
        trust.speed = 0
        trust.apply(to: app.session, pointer: app.model)
        #expect(app.session.confirmPolicy == ConfirmPolicy(askRisky: false, seconds: 25))
        #expect(app.model.pace == PointerPace.careful)
        app.session.confirm(request("risk"))
        #expect(app.answers == ["k1 yes"])  // the very next risky step runs without asking
        trust.askBeforeRisky = true
        trust.apply(to: app.session, pointer: app.model)
        app.session.confirm(request("risk", id: "k2"))
        #expect(app.answers == ["k1 yes"] && app.model.confirm?.total == 25)  // and asks again, for 25 s
        trust.apply(to: nil, pointer: app.model)  // no session open: only the pointer
    }

    /// "Keyword rules only" has to hold whoever started the brain, so the app
    /// asks for it each time a session opens.
    @Test func aNewSessionOpensWithTheSettings() throws {
        func opened(_ check: RiskCheck) throws -> (ClientSession, SessionCreate) {
            var trust = TrustSettings(defaults: MemoryStore())
            trust.riskCheck = check
            trust.confirmSeconds = 15
            var config = SessionConfig()
            config.captureEnabled = false
            trust.configure(&config)
            let session = ClientSession(config: config)
            var sent = [Envelope]()
            session.connection.onSend = { sent.append($0) }
            session.opened()
            session.close()
            let create = try #require(sent.first { $0.type == EventType.sessionCreate })
            return (session, try create.payload(SessionCreate.self))
        }
        let rules = try opened(.keywordsOnly), model = try opened(.followModel)
        #expect(rules.1.decider == "local" && model.1.decider == nil)
        #expect(rules.0.confirmPolicy.seconds == 15)
    }

    @Test(.enabled(if: !Theme.Motion.reduce)) func pointerSpeedChangesHowLongAFlightLasts() {
        func duration(speed: Double?) -> Double {
            let m = BuddyModel()
            if let speed { m.pace = PointerPace.factor(speed: speed) }
            m.fly(to: CGPoint(x: m.pose.tip.x + 600, y: m.pose.tip.y))
            return m.flight?.duration ?? 0
        }
        let standard = duration(speed: nil)
        #expect(abs(duration(speed: 0.5) - standard) < 0.001)
        #expect(abs(duration(speed: 1) - standard * PointerPace.fast) < 0.001)
        #expect(abs(duration(speed: 0) - standard * PointerPace.careful) < 0.001)
        let broken = BuddyModel()
        broken.pace = 0  // never a zero-length flight
        broken.fly(to: CGPoint(x: 900, y: 900))
        #expect((broken.flight?.duration ?? 0) > 0)
    }

    /// Settings > Follow my cursor when idle.
    @Test func thePointerFollowsTheCursorOnlyWhenToldTo() {
        func moved(following: Bool) -> Bool {
            let m = BuddyModel()
            m.followPointer = following
            let start = m.pose.tip, cursor = CGPoint(x: start.x + 400, y: start.y + 300)
            let frame = 1.0 / 60, frames = 30
            for i in 1...frames { m.advance(pointer: cursor, now: BuddyModel.now + Double(i) * frame) }
            return m.pose.tip != start
        }
        #expect(moved(following: true))
        #expect(!moved(following: false))
    }
}
