import Foundation
import OpenSkydiveCore

/// Where settings are kept: UserDefaults in the app, a dictionary in tests,
/// so that testing a setting never writes to this Mac's preferences.
public protocol SettingsStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: SettingsStore {}

/// Settings > Safety and Pointer speed: how the app keeps them between
/// launches and what they change. Here, and not in the app target (which has
/// no tests), so the keys, the fallbacks and the wiring are all tested.
public struct TrustSettings: Equatable {
    enum Key {
        static let ask = "askBeforeRisky", seconds = "confirmSeconds", riskCheck = "riskCheck", speed = "speed"
    }

    public var askBeforeRisky: Bool
    public var confirmSeconds: Double
    public var riskCheck: RiskCheck
    /// 0 (careful) through 0.5 (standard) to 1 (fast), see PointerPace.
    public var speed: Double

    /// What is stored. A value that is missing or that nobody could have
    /// chosen falls back to the safe one: ask, ten seconds, the user's model.
    public init(defaults d: SettingsStore) {
        let policy = ConfirmPolicy(askRisky: d.object(forKey: Key.ask) as? Bool, seconds: d.object(forKey: Key.seconds) as? Double)
        askBeforeRisky = policy.askRisky
        confirmSeconds = policy.seconds
        riskCheck = RiskCheck(stored: d.object(forKey: Key.riskCheck) as? String)
        speed = d.object(forKey: Key.speed) as? Double ?? PointerPace.standardSpeed
    }

    public func save(to d: SettingsStore) {
        d.set(askBeforeRisky, forKey: Key.ask)
        d.set(confirmSeconds, forKey: Key.seconds)
        d.set(riskCheck.rawValue, forKey: Key.riskCheck)
        d.set(speed, forKey: Key.speed)
    }

    public var policy: ConfirmPolicy { ConfirmPolicy(askRisky: askBeforeRisky, seconds: confirmSeconds) }

    /// For a session about to open: its confirmations, and keyword rules only
    /// when the user chose them, whoever started the brain.
    public func configure(_ config: inout SessionConfig) {
        config.confirmPolicy = policy
        config.decider = riskCheck.deciderArgument
    }

    /// For what is already running: the on-screen pointer and the open session.
    public func apply(to session: ClientSession?, pointer: BuddyModel) {
        pointer.pace = PointerPace.factor(speed: speed)
        session?.confirmPolicy = policy
    }
}
