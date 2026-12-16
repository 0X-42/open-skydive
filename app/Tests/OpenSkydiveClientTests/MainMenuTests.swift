import AppKit
import Testing
@testable import OpenSkydiveClient

@MainActor @Suite struct MainMenuTests {
    /// A menu-bar app shows no menu, but text fields still take their
    /// shortcuts from it: without one, an API key cannot be pasted.
    @Test func theMainMenuCarriesTheShortcutsTextFieldsNeed() {
        let settings = Selector(("showSettings:"))
        let menu = MainMenu.build(appName: "OpenSkydive", settings: settings)
        let items = menu.items.flatMap { $0.submenu?.items ?? [] }
        func action(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> Selector? {
            items.first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }?.action
        }
        #expect(action("v") == #selector(NSText.paste(_:)))
        #expect(action("c") == #selector(NSText.copy(_:)))
        #expect(action("x") == #selector(NSText.cut(_:)))
        #expect(action("a") == #selector(NSText.selectAll(_:)))
        #expect(action("z") == Selector(("undo:")))
        #expect(action("z", [.command, .shift]) == Selector(("redo:")))
        #expect(action(",") == settings)
        #expect(action("w") == #selector(NSWindow.performClose(_:)))
        #expect(action("q") == #selector(NSApplication.terminate(_:)))
        #expect(items.first { $0.action == settings }?.title == "Settings…")
        #expect(items.contains { $0.title == "Quit OpenSkydive" } && items.contains { $0.title == "About OpenSkydive" })
    }
}
