import Foundation
import OpenSkydiveCore

/// Where API keys are kept: the login Keychain in the app, a dictionary in tests.
public protocol SecretStore: AnyObject {
    /// The key itself, to hand to the brain process and to tell a real key from an empty one; never shown in the UI.
    func read(account: String) -> String?
    func has(account: String) -> Bool
    func save(_ value: String, account: String) -> Bool
    @discardableResult func delete(account: String) -> Bool
}

/// What Settings > Models and the first-run page do with API keys. The keys
/// stay in the store; the UI only learns whether one is saved.
public struct KeyVault {
    public enum Saved: Equatable { case saved, blank, failed }

    let store: SecretStore

    public init(store: SecretStore) { self.store = store }

    /// Spaces, line breaks, control and zero-width characters: none of them is part of a key.
    static let notInAKey = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)

    static func trimmed(_ pasted: String) -> String { pasted.trimmingCharacters(in: notInAKey) }

    /// What is left of a paste once the edges are cleaned must be something: no gap or line break inside.
    public func canSave(_ pasted: String) -> Bool {
        let key = Self.trimmed(pasted)
        return !key.isEmpty && key.rangeOfCharacter(from: Self.notInAKey) == nil
    }

    /// Spaces, line breaks and zero-width characters around a pasted key are dropped.
    /// Nothing but those, or a paste broken inside, is not a key and never replaces one that is saved.
    public func save(_ pasted: String, account: String) -> Saved {
        guard canSave(pasted) else { return .blank }
        return store.save(Self.trimmed(pasted), account: account) ? .saved : .failed
    }

    public func has(account: String) -> Bool { store.has(account: account) }

    public func delete(account: String) { store.delete(account: account) }

    /// The keys handed to the brain the app starts, as environment variables of that process only.
    public func forBrain() -> [String: String] {
        var keys = [String: String]()
        for account in BrainLaunch.keyAccounts {
            if let key = store.read(account: account), canSave(key) { keys[account] = Self.trimmed(key) }
        }
        return keys
    }

    /// Plain-words check before a real run: does the picked provider have a key it can use?
    public func missing(for provider: String) -> String? {
        let p = BrainLaunch.provider(named: provider)
        guard let account = p.keyAccount else { return nil }
        if let key = store.read(account: account), canSave(key) { return nil }
        return "\(p.name) needs a key. Paste it in Settings > Models."
    }
}
