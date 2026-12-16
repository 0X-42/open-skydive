import Foundation

/// What Settings > Safety can change, and what each choice does. The app
/// stores the values; the meaning lives here so each setting has a test.
public struct ConfirmPolicy: Equatable, Sendable {
    public static let secondsRange: ClosedRange<Double> = 5...30
    public static let defaultSeconds: Double = 10
    /// A request is never shown for less than this, whatever the brain says.
    public static let shortestSeconds: Double = 1
    /// The one reason "Confirm before sending, deleting or paying" covers.
    public static let riskCode = "risk"

    /// Off = steps the risk check flags run without asking. Requests for any
    /// other reason (paste, drag, delete and quit shortcuts, held keys),
    /// requests with no reason, and any step made while a key or button is
    /// held down still ask.
    public var askRisky = true
    /// How long a request waits. Unanswered means no, and the task stops.
    public var seconds = defaultSeconds

    public enum Decision: Equatable {
        case ask(seconds: Double)
        case answer(Bool, why: String)
    }

    public init() {}

    /// From stored values; nil or out of range falls back to something safe.
    public init(askRisky: Bool?, seconds: Double?) {
        self.askRisky = askRisky ?? true
        self.seconds = Self.clamp(seconds ?? Self.defaultSeconds)
    }

    public static func clamp(_ seconds: Double) -> Double {
        min(max(seconds, secondsRange.lowerBound), secondsRange.upperBound)
    }

    /// `canAsk` is false when there is no pill to show (openskydive-client);
    /// `unattended` is then the answer to every request.
    public func decision(for request: ConfirmRequest, canAsk: Bool, unattended: Bool = false) -> Decision {
        // Held input changes what a step does (⌘ down turns V into paste), so
        // such a step is never waved through, whatever reason the brain gives.
        let plainRisk = request.reason_code == Self.riskCode && (request.held ?? []).isEmpty
        if !askRisky, plainRisk { return .answer(true, why: "risk confirmations are off") }
        guard canAsk else { return .answer(unattended, why: "--confirm policy") }
        return .ask(seconds: max(Self.shortestSeconds, min(Self.clamp(seconds), request.countdown_s)))
    }
}

/// "Pointer speed": how long each flight of the on-screen pointer lasts,
/// compared with the standard one. A step runs when the pointer lands.
public enum PointerPace {
    public static let careful = 1.6, standard = 1.0, fast = 0.5
    /// The slider's middle, and where it starts.
    public static let standardSpeed = 0.5

    /// What Settings says under the slider. With Reduce Motion the pointer
    /// jumps to its target, so the slider changes nothing and says so.
    public static func caption(reduceMotion: Bool) -> String {
        reduceMotion
            ? "Reduce Motion is on in System Settings, so the pointer jumps to each target and this setting has no effect."
            : "How fast the on-screen pointer flies to each target. A step runs when it lands, so Careful is easier to follow."
    }

    /// `speed` runs from 0 (careful) through 0.5 (standard) to 1 (fast).
    public static func factor(speed: Double) -> Double {
        let s = min(max(speed, 0), 1)
        let half = standardSpeed
        return s <= half ? careful + (standard - careful) * (s / half) : standard + (fast - standard) * ((s - half) / half)
    }
}

/// "Risk check": who decides whether a step needs a confirmation.
public enum RiskCheck: String, CaseIterable, Sendable {
    /// The model the user picked for tasks (the brain's default).
    case followModel = "model"
    /// Keyword rules on this Mac: nothing is sent, no extra model calls.
    case keywordsOnly = "keywords"

    public init(stored: String?) { self = stored.flatMap(RiskCheck.init(rawValue:)) ?? .followModel }

    /// `--decider` for the brain; nil leaves the brain's default in place.
    public var deciderArgument: String? { self == .keywordsOnly ? "local" : nil }

    static let specLimit = 80
    static let offlineKinds: Set<String> = ["local", "heuristic", "none"]
    static let openAIKinds: Set<String> = ["openai", "openai-decisions", "decisions"]

    /// Plain words for the checker the brain says it uses (`session.created`),
    /// and why, when that is not what this choice asks for.
    public func describe(inUse decider: String?) -> String {
        guard let spec = decider.map({ ScreenText.clean($0, limit: Self.specLimit) }), !spec.isEmpty else {
            return "Shown once the brain is connected."
        }
        let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts.first ?? ""
        if Self.offlineKinds.contains(kind) {
            let rules = "Keyword rules on this Mac. They read your request, not the screen, and nothing is sent."
            let why = "Your model can't check steps: it runs on this Mac, is the Demo model, or has no API key."
            return self == .followModel ? "\(rules) \(why)" : rules
        }
        let model = parts.count > 1 ? parts[1] : "default"
        let who = kind == "structured" ? "Your model (\(model))" : Self.openAIKinds.contains(kind) ? "OpenAI (\(model))" : spec
        let sees = "\(who), with a screenshot of each step it checks."
        return self == .keywordsOnly ? "\(sees) This brain did not take “Keyword rules only”: update it, or start it with --decider local." : sees
    }
}
