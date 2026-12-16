import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// Settings > Models > API keys and the key page of the first run. The login
/// Keychain itself is never touched here: a dictionary stands in for it.
@Suite struct KeyVaultTests {
    let account = "OPENAI_API_KEY"

    func vault(_ items: [String: String] = [:], refuses: Bool = false) -> (KeyVault, MemorySecrets) {
        let secrets = MemorySecrets()
        secrets.items = items
        secrets.refuses = refuses
        return (KeyVault(store: secrets), secrets)
    }

    @Test func aPastedKeyIsSavedWithoutTheSpacesAroundIt() {
        let (keys, secrets) = vault()
        #expect(keys.save("  sk-abc123\n", account: account) == .saved)
        #expect(secrets.items[account] == "sk-abc123")
        #expect(keys.has(account: account))
    }

    /// Spaces only would otherwise replace a key that works with nothing.
    @Test func aBlankPasteNeverReplacesAKeyThatWorks() {
        let (keys, secrets) = vault([account: "sk-good"])
        #expect(keys.save("   \n\t", account: account) == .blank)
        #expect(secrets.items[account] == "sk-good")
        #expect(!keys.canSave("  \t") && !keys.canSave("") && keys.canSave(" k "))
    }

    /// The page must say the key was not kept, not pretend it was.
    /// Zero-width characters and a paste broken over lines are not text a key can be made of.
    @Test func invisibleCharactersAndBrokenPastesAreNotKeys() {
        let (keys, secrets) = vault([account: "sk-good"])
        for junk in ["\u{2060}", "\u{200B}\u{FEFF}", "sk-abc\ndef", "sk abc", "sk-a\u{07}bc"] {
            #expect(!keys.canSave(junk), "\(junk.debugDescription)")
            #expect(keys.save(junk, account: account) == .blank, "\(junk.debugDescription)")
        }
        #expect(secrets.items[account] == "sk-good")
        #expect(keys.save("\u{200B}sk-new\u{FEFF}\n", account: account) == .saved)  // around a real key they go with the spaces
        #expect(secrets.items[account] == "sk-new")
    }

    @Test func aRefusalFromTheKeychainIsReported() {
        let (keys, _) = vault(refuses: true)
        #expect(keys.save("new", account: account) == .failed)
        #expect(!keys.has(account: account))
    }

    @Test func aDeletedKeyIsGone() {
        let (keys, _) = vault([account: "k"])
        keys.delete(account: account)
        #expect(!keys.has(account: account))
    }

    @Test func theBrainGetsEachKeyItCanUseAndNothingElse() {
        let (keys, _) = vault(["OPENAI_API_KEY": "a", "ANTHROPIC_API_KEY": "c", "GEMINI_API_KEY": "  ", "SOMETHING_ELSE": "x"])
        #expect(keys.forBrain() == ["OPENAI_API_KEY": "a", "ANTHROPIC_API_KEY": "c"])
    }

    /// A key an earlier version saved with a line break after it would fail at the vendor; one broken inside is unusable.
    @Test func aStoredKeyIsHandedOverCleanOrNotAtAll() {
        let (keys, _) = vault(["OPENAI_API_KEY": " sk-x \n", "ANTHROPIC_API_KEY": "sk a"])
        #expect(keys.forBrain() == ["OPENAI_API_KEY": "sk-x"])
    }

    @Test func aProviderWithoutItsKeyIsToldToGetOne() {
        let (keys, secrets) = vault()
        #expect(keys.missing(for: "OpenAI") == "OpenAI needs a key. Paste it in Settings > Models.")
        secrets.items["OPENAI_API_KEY"] = "k"
        #expect(keys.missing(for: "OpenAI") == nil)
        #expect(keys.missing(for: "Local") == nil && keys.missing(for: "Demo") == nil)  // they need none
    }

    /// An empty key saved by an earlier version is no key: the run would fail the same way.
    @Test func aSavedKeyWithNothingInItIsMissingToo() {
        let (keys, _) = vault(["GEMINI_API_KEY": "  \n"])
        #expect(keys.missing(for: "Gemini") == "Gemini needs a key. Paste it in Settings > Models.")
    }
}
