import Foundation
@testable import OpenSkydiveClient

/// Preferences in a dictionary: testing a setting never touches this Mac's real ones.
final class MemoryStore: SettingsStore {
    var values = [String: Any]()
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

/// The Keychain in a dictionary. `refuses` is the Keychain saying no.
final class MemorySecrets: SecretStore {
    var items = [String: String]()
    var refuses = false
    func read(account: String) -> String? { items[account] }
    func has(account: String) -> Bool { items[account] != nil }
    func save(_ value: String, account: String) -> Bool {
        if refuses { return false }
        items[account] = value
        return true
    }
    @discardableResult func delete(account: String) -> Bool { items.removeValue(forKey: account) != nil }
}
