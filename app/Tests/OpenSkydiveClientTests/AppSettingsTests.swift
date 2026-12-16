import AppKit
import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// Settings > General, Models and Privacy, and Allow Drive mode: what is kept
/// between launches, and what each one changes in a session, the brain and the
/// pointer. Nothing here reads or writes this Mac's preferences.
@MainActor @Suite struct AppSettingsTests {
    func fresh() -> AppSettings { AppSettings(defaults: MemoryStore()) }
    static let sentinel = URL(string: "ws://sentinel.example/v1/session")!

    // MARK: What is kept

    @Test func withNothingStoredTheAppRunsInTheBackgroundWithItsPointerOn() {
        let s = fresh()
        #expect(s.mode == .background && !s.driveConsent)
        #expect(s.showBuddy && s.followCursor && !s.letModelSeeOpenSkydive)
        #expect(s.brainURL == OpenSkydive.defaultBrainURL && s.autoStartBrain)
        #expect(s.provider == "OpenAI" && s.model == BrainLaunch.provider(named: "OpenAI").defaultModel)
    }

    /// What an earlier version wrote. Nobody has to choose again after an update.
    @Test func whatEarlierVersionsSavedIsStillRead() {
        let store = MemoryStore()
        store.values = ["mode": "dry-run", "driveConsent": true, "showBuddy": false, "followCursor": false, "seeOpenSkydive": true,
                        "brainURL": "ws://localhost:9000/v1/session", "provider": "Gemini", "model": "gemini-3.1-pro",
                        "autoStartBrain": false]
        let s = AppSettings(defaults: store)
        #expect(s.mode == .dryRun && s.driveConsent)
        #expect(!s.showBuddy && !s.followCursor && s.letModelSeeOpenSkydive)
        #expect(s.brainURL == "ws://localhost:9000/v1/session" && !s.autoStartBrain)
        #expect(s.provider == "Gemini" && s.model == "gemini-3.1-pro")
    }

    @Test func whatIsSavedIsWhatTheNextLaunchReads() {
        let store = MemoryStore()
        var s = fresh()
        s.driveConsent = true
        s.mode = .drive
        s.showBuddy = false
        s.followCursor = false
        s.letModelSeeOpenSkydive = true
        s.autoStartBrain = false
        s.brainURL = "ws://127.0.0.1:9000/v1/session"
        s.choose(provider: "Anthropic")
        s.model = "claude-sonnet-5-5"
        s.save(to: store)
        #expect(AppSettings(defaults: store) == s)
        // Renaming a key would quietly put everyone's choice back to the default.
        #expect(Set(store.values.keys) == ["mode", "driveConsent", "showBuddy", "followCursor", "seeOpenSkydive",
                                           "brainURL", "provider", "model", "autoStartBrain"])
    }

    /// Each switch has a name of its own. Two swapped would both still work, on each other's setting.
    @Test func eachSwitchIsKeptUnderItsOwnNameAndNoOther() {
        let switches: [(key: String, field: WritableKeyPath<AppSettings, Bool>, usually: Bool)] = [
            ("driveConsent", \.driveConsent, false), ("showBuddy", \.showBuddy, true), ("followCursor", \.followCursor, true),
            ("seeOpenSkydive", \.letModelSeeOpenSkydive, false), ("autoStartBrain", \.autoStartBrain, true),
        ]
        func kept(_ s: AppSettings) -> [String: String] {
            let store = MemoryStore()
            s.save(to: store)
            return store.values.mapValues { "\($0)" }
        }
        let usual = kept(fresh())
        for sw in switches {
            var flipped = fresh()
            flipped[keyPath: sw.field] = !sw.usually
            let changed = kept(flipped).filter { usual[$0.key] != $0.value }.keys
            #expect(Set(changed) == [sw.key], "saving \(sw.key)")
            let store = MemoryStore()
            store.values[sw.key] = !sw.usually
            #expect(AppSettings(defaults: store) == flipped, "reading \(sw.key)")
        }
    }

    @Test func aStoredValueNobodyCouldHaveChosenFallsBackToTheDefault() {
        let store = MemoryStore()
        store.values = ["mode": "banana", "showBuddy": "yes", "followCursor": "no", "seeOpenSkydive": "true",
                        "autoStartBrain": "off", "driveConsent": "1", "brainURL": "   ", "provider": "Nope", "model": "its-model"]
        let s = AppSettings(defaults: store)
        #expect(s.mode == .background && !s.driveConsent)
        #expect(s.showBuddy && s.followCursor && !s.letModelSeeOpenSkydive && s.autoStartBrain)
        #expect(s.brainURL == OpenSkydive.defaultBrainURL)
        // The model of a provider that is not offered goes with it.
        #expect(s.provider == "OpenAI" && s.model == BrainLaunch.provider(named: "OpenAI").defaultModel)
    }

    /// Someone who changed only the model never picked a provider: the model is
    /// theirs, and saving must not lose it.
    @Test func aModelStoredWithoutAProviderBelongsToTheDefaultProvider() {
        let store = MemoryStore()
        store.values = ["model": "gpt-custom"]
        let s = AppSettings(defaults: store)
        #expect(s.provider == "OpenAI" && s.model == "gpt-custom")
        s.save(to: store)
        #expect(AppSettings(defaults: store).model == "gpt-custom")
    }

    @Test func aProviderStoredInAnotherCaseIsTheSameProvider() {
        let store = MemoryStore()
        store.values = ["provider": "anthropic", "model": "claude-sonnet-5-5"]
        let s = AppSettings(defaults: store)
        #expect(s.provider == "Anthropic" && s.model == "claude-sonnet-5-5")
        store.values["model"] = "  "  // a model left blank is the provider's own
        #expect(AppSettings(defaults: store).model == BrainLaunch.provider(named: "Anthropic").defaultModel)
    }

    // MARK: Allow Drive mode

    @Test func driveIsNeverTheModeWithoutConsent() {
        let store = MemoryStore()
        store.values = ["mode": "drive"]
        #expect(AppSettings(defaults: store).mode == .background)
        store.values["driveConsent"] = true
        var s = AppSettings(defaults: store)
        #expect(s.mode == .drive)
        s.driveConsent = false
        #expect(s.mode == .background)  // taking consent back ends Drive at once
        s.driveConsent = true
        #expect(s.mode == .background)  // and giving it again does not bring it back
        var other = fresh()
        other.mode = .dryRun
        other.driveConsent = true
        other.driveConsent = false
        #expect(other.mode == .dryRun)  // another mode is left alone
        var direct = fresh()
        direct.mode = .drive  // asked for straight, without consent
        #expect(direct.mode == .background)
        direct.driveConsent = true
        direct.mode = .drive
        #expect(direct.mode == .drive)
    }

    @Test func theModeASessionGetsIsWhatWasPickedUnlessSomethingForbidsIt() {
        var s = fresh()
        s.mode = .dryRun
        #expect(s.effectiveMode() == .dryRun)
        s.driveConsent = true
        s.mode = .drive
        #expect(s.effectiveMode() == .drive)
        #expect(s.effectiveMode(forced: .dryRun) == .dryRun)  // the first-run dry run
        s.choose(provider: "Demo")
        #expect(s.effectiveMode() == .dryRun)  // the scripted model never gets to click
    }

    // MARK: A new session

    @Test func aNewSessionIsOpenedWithTheSettings() {
        var s = fresh()
        s.driveConsent = true
        s.mode = .drive
        s.letModelSeeOpenSkydive = true
        s.brainURL = "ws://example.com:9000/v1/session"
        var config = SessionConfig()
        s.configure(&config)
        #expect(config.mode == .drive && config.driveConsent)
        #expect(config.brainURL.absoluteString == "ws://example.com:9000/v1/session")
        // What the model may see is decided where the session starts capturing.
        #expect(ClientSession(config: config).configCapture().includeOwnWindows)
        s.letModelSeeOpenSkydive = false
        s.configure(&config)
        #expect(!ClientSession(config: config).configCapture().includeOwnWindows)
    }

    @Test func aBlankBrainAddressMeansTheDefaultOne() {
        var s = fresh()
        for blank in ["", "   ", "\n"] {
            s.brainURL = blank
            var config = SessionConfig()
            config.brainURL = Self.sentinel
            s.configure(&config)
            #expect(s.brainAddress == OpenSkydive.defaultBrainURL && config.brainURL.absoluteString == OpenSkydive.defaultBrainURL)
        }
        s.brainURL = "  ws://example.com/v1/session \n"
        #expect(s.brainAddress == "ws://example.com/v1/session")
    }

    /// What Foundation raises for any other scheme ends the app, so such an
    /// address is named to the user and never handed to a session.
    @Test func anAddressThatCannotBeUsedIsNamedAndNeverReachesASession() {
        var s = fresh()
        #expect(s.brainAddressProblem == nil)
        for typed in ["localhost:8765", "127.0.0.1:8765/v1/session", "http://127.0.0.1:8765/v1/session",
                      "WS://127.0.0.1:8765/v1/session", "ws:///v1/session", "not a url", "ws://127.0.0.1:99999/v1/session"] {
            s.brainURL = typed
            var config = SessionConfig()
            config.brainURL = Self.sentinel
            s.configure(&config)
            #expect(s.brainAddressProblem == BrainConnection.badAddress, "\(typed)")
            #expect(config.brainURL == Self.sentinel, "\(typed)")  // left as it was, not what was typed
        }
        for usable in ["wss://brain.example.com/v1/session", "ws://[::1]:8765/v1/session", "   "] {  // blank is the default
            s.brainURL = usable
            #expect(s.brainAddressProblem == nil, "\(usable)")
        }
    }

    /// The brain may take a few seconds to start, and the field can change meanwhile.
    @Test func aSessionConnectsToTheAddressThatWasCheckedNotTheOneBeingTyped() {
        var s = fresh()
        s.brainURL = "ws://being-typed.example/v1/session"
        var config = SessionConfig()
        s.configure(&config, address: "ws://checked.example/v1/session")
        #expect(config.brainURL.absoluteString == "ws://checked.example/v1/session")
        var refused = SessionConfig()
        refused.brainURL = Self.sentinel
        s.configure(&refused, address: "localhost:8765")  // a checked address is still checked
        #expect(refused.brainURL == Self.sentinel)
    }

    @Test func theAppStartsItsOwnBrainOnlyWhenAllowedAndTheAddressIsThisMac() {
        let here = "ws://127.0.0.1:8765/v1/session", elsewhere = "wss://brain.example.com/v1/session"
        let cases: [(allowed: Bool, address: String, starts: Bool)] = [
            (true, here, true), (true, "ws://localhost:9000/v1/session", true), (true, elsewhere, false),
            (true, "   ", true),  // blank is the default address, which is on this Mac
            (false, here, false), (false, elsewhere, false), (false, "   ", false),
        ]
        for c in cases {
            var s = fresh()
            s.autoStartBrain = c.allowed
            s.brainURL = c.address
            #expect(s.startsOwnBrain == c.starts, "auto-start \(c.allowed), address \(c.address)")
        }
    }

    // MARK: Models

    @Test func choosingAProviderBringsItsOwnModel() {
        var s = fresh()
        s.choose(provider: "gemini")
        #expect(s.provider == "Gemini" && s.model == BrainLaunch.provider(named: "Gemini").defaultModel)
        s.model = "gemini-custom"
        s.choose(provider: "Demo")
        #expect(s.provider == "Demo" && s.model == "demo")
        s.choose(provider: "No such provider")
        #expect(s.provider == "Demo" && s.model == "demo")  // not offered, so not taken
    }

    @Test func theBrainIsStartedWithTheChosenModelOrTheProvidersOwn() {
        var s = fresh()
        s.choose(provider: "OpenRouter")
        s.model = " google/gemini-3.1-pro "
        #expect(s.providerSpec == "openrouter:google/gemini-3.1-pro")
        s.model = ""
        #expect(s.providerSpec == "openrouter:" + BrainLaunch.provider(named: "OpenRouter").defaultModel)
    }
}
