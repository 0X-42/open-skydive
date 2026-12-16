import AppKit

/// The main menu of a menu-bar app. macOS shows no menu bar for it, but text
/// fields still take ⌘V ⌘C ⌘X ⌘A ⌘Z from this menu, and windows take ⌘W and
/// ⌘, from it: without one, an API key cannot be pasted into Settings.
public enum MainMenu {
    /// `settings` is sent up the responder chain, where the app delegate answers it.
    public static func build(appName: String, settings: Selector) -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appName, [
            ("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", .command),
            nil,
            ("Settings…", settings, ",", .command),
            nil,
            ("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q", .command),
        ]))
        main.addItem(submenu("Edit", [
            ("Undo", Selector(("undo:")), "z", .command),
            ("Redo", Selector(("redo:")), "z", [.command, .shift]),
            nil,
            ("Cut", #selector(NSText.cut(_:)), "x", .command),
            ("Copy", #selector(NSText.copy(_:)), "c", .command),
            ("Paste", #selector(NSText.paste(_:)), "v", .command),
            ("Select All", #selector(NSText.selectAll(_:)), "a", .command),
        ]))
        main.addItem(submenu("Window", [
            ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", .command),
            ("Close", #selector(NSWindow.performClose(_:)), "w", .command),
        ]))
        return main
    }

    typealias Entry = (title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags)

    /// nil is a separator. Actions have no target: they go to whatever has the focus.
    static func submenu(_ title: String, _ entries: [Entry?]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        for entry in entries {
            guard let entry else { menu.addItem(.separator()); continue }
            let item = menu.addItem(withTitle: entry.title, action: entry.action, keyEquivalent: entry.key)
            item.keyEquivalentModifierMask = entry.modifiers
        }
        let holder = NSMenuItem()
        holder.submenu = menu
        return holder
    }
}
