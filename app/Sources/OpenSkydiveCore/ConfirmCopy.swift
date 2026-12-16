import Foundation

/// Text from outside OpenSkydive (an app's accessibility tree, a model, the
/// brain) made safe to show on one line of our own interface.
public enum ScreenText {
    static let doubleQuotes: Set<Unicode.Scalar> = ["\"", "\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}", "\u{FF02}"]
    /// Accents stacked on one letter. Real writing needs two or three; more
    /// only makes a line taller than the place it is shown in.
    static let stackedMarks = 3

    /// One line of at most `limit` characters. Control characters and line
    /// breaks become spaces, invisible direction marks are dropped, piles of
    /// accents are cut, and double quotes become single ones so the text
    /// cannot close the quotes it is shown in.
    public static func clean(_ text: String, limit: Int) -> String {
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        var marks = 0
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .format, .privateUse, .surrogate, .unassigned:
                continue
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator:
                pendingSpace = !out.isEmpty
            case .nonspacingMark, .enclosingMark:
                marks += 1
                if marks <= stackedMarks, !out.isEmpty, !pendingSpace { out.append(scalar) }
            default:
                if pendingSpace { out.append(" ") }
                pendingSpace = false
                marks = 0
                out.append(doubleQuotes.contains(scalar) ? "'" : scalar)
            }
        }
        let line = String(out)
        return line.count <= limit ? line : line.prefix(max(0, limit - 1)) + "…"
    }
}

/// Key names as a Mac shows them: ["cmd", "shift", "delete"] -> "⇧⌘Delete".
public enum KeyNames {
    static let modifiers: [(name: String, symbol: String)] = [("control", "⌃"), ("option", "⌥"), ("shift", "⇧"), ("cmd", "⌘")]
    static let named: [String: String] = [
        "return": "Return", "delete": "Delete", "forwarddelete": "Forward Delete", "escape": "Esc", "tab": "Tab",
        "space": "Space", "up": "↑", "down": "↓", "left": "←", "right": "→", "pageup": "Page Up", "pagedown": "Page Down",
        "home": "Home", "end": "End", "fn": "fn", "capslock": "Caps Lock",
    ]
    static let nameLimit = 14

    public static func chord(_ keys: [String]) -> String {
        let normal = keys.map { key -> String in
            let k = Keys.normalize(key) ?? key.lowercased()
            return k.hasPrefix("right") && k != "right" ? String(k.dropFirst("right".count)) : k
        }
        let symbols = modifiers.filter { normal.contains($0.name) }.map(\.symbol).joined()
        let rest = normal.filter { k in !modifiers.contains { $0.name == k } }
            .map { named[$0] ?? ScreenText.clean($0.uppercased(), limit: nameLimit) }
        return symbols + rest.joined(separator: "+")
    }
}

/// The words on the confirmation pill. They are all written here: the brain
/// sends a command line and a reason code, never a sentence, so neither a
/// model nor a web page can put its own words in front of the user's answer.
public struct ConfirmCopy: Equatable, Sendable {
    public static let nameLimit = 40
    public static let typedLimit = 24
    public static let fallbackLimit = 60

    /// What will happen: "Click “Send”".
    public var action: String
    /// Why OpenSkydive asks: "May send, delete or pay".
    public var reason: String

    public init(action: String, reason: String) {
        self.action = action
        self.reason = reason
    }

    /// `target` is the name of the element under the command's point, as the
    /// app on screen reports it. `pointed` says the on-screen pointer is
    /// already there, so "here" means something.
    public init(request: ConfirmRequest, target: String? = nil, pointed: Bool = false) {
        let name = target.map { ScreenText.clean($0, limit: Self.nameLimit) }.flatMap { $0.isEmpty ? nil : $0 }
        let command = request.line.flatMap { CommandParser.parse($0)?.command }
        action = command.flatMap { Self.words($0, name: name, pointed: pointed) } ?? Self.unread(request)
        reason = Self.reason(code: request.reason_code, held: request.held ?? [])
    }

    /// A step this app cannot put in words (an older brain, or a verb newer
    /// than this app): its text as sent, in quotes, so it reads as the step
    /// and never as advice from OpenSkydive.
    static func unread(_ request: ConfirmRequest) -> String {
        let raw = ScreenText.clean(request.line ?? request.summary, limit: fallbackLimit)
        return raw.isEmpty ? "Run a step" : "Run “\(raw)”"
    }

    static func words(_ command: Command, name: String?, pointed: Bool) -> String? {
        pointing(command, name: name, pointed: pointed) ?? keys(command)
    }

    static func pointing(_ command: Command, name: String?, pointed: Bool) -> String? {
        func place(_ x: Int, _ y: Int) -> String { name.map { "“\($0)”" } ?? (pointed ? "here" : "at \(x), \(y)") }
        switch command {
        case .click(let x, let y, let button, let count): return click(button, count, place(x, y))
        case .double(let x, let y): return "Double-click \(place(x, y))"
        case .drag(let x, let y, _, _): return name.map { "Drag “\($0)”" } ?? "Drag from \(pointed ? "here" : "\(x), \(y)")"
        case .scroll(let x, let y, _, _): return "Scroll \(place(x, y))"
        case .move(let x, let y): return name.map { "Point at “\($0)”" } ?? "Move the pointer \(pointed ? "here" : "to \(x), \(y)")"
        default: return nil
        }
    }

    static func keys(_ command: Command) -> String? {
        switch command {
        case .type(let text): return typed(text)
        case .press(let keys): return "Press \(KeyNames.chord(keys))"
        case .hold(let key): return "Hold \(KeyNames.chord([key])) down"
        case .holdMouse(let button): return "Hold the \(button == .left ? "" : "\(button.rawValue) ")mouse button down"
        default: return nil
        }
    }

    static let clickCounts = [2: "Double", 3: "Triple"]

    /// Which button and how often, said before the name so a long name cannot
    /// push it out of sight: "Right-click “Send”", "Double right-click “Inbox”".
    static func click(_ button: MouseButton, _ count: Int, _ place: String) -> String {
        let click = button == .left ? "click" : "\(button.rawValue)-click"
        guard let times = clickCounts[count] else { return "\(click.prefix(1).uppercased())\(click.dropFirst()) \(place)" }
        return button == .left ? "\(times)-click \(place)" : "\(times) \(click) \(place)"
    }

    static let returnSign = "⏎"

    /// Return is a key: typed, it can send a form. It is said before the
    /// text, where no ellipsis can hide it, and shown where it falls.
    static func typed(_ text: String) -> String {
        let marked = String(text.map { $0.isNewline ? Character(returnSign) : $0 })
        let shown = ScreenText.clean(marked, limit: typedLimit)
        return text.contains(where: \.isNewline) ? "Type and press Return: “\(shown)”" : "Type “\(shown)”"
    }

    static func reason(code: String?, held: [String]) -> String {
        switch code {
        case "risk": return "May send, delete or pay"
        case "paste": return "Pastes whatever is on the clipboard"
        case "combo": return "This shortcut is hard to undo"
        case "drag": return "Dragging can move or drop things"
        case "hold": return "Keeps a key held for the next steps"
        case "held":
            let keys = held.filter { $0 != "mouse" }
            if !keys.isEmpty { return "With \(KeyNames.chord(keys)) held down" }
            return held.isEmpty ? "Holds the mouse button down" : "With the mouse button held down"
        default: return "Needs your OK"
        }
    }

    /// Second line of the pill. Running out of time is a no, and a no stops the task.
    public func status(seconds: Int) -> String { "\(reason) · stops in \(seconds) s" }

    /// For VoiceOver.
    public func spoken(seconds: Int) -> String {
        let doing = action.prefix(1).lowercased() + action.dropFirst()
        return "OpenSkydive needs your OK to \(doing). \(reason). The task stops in \(seconds) seconds unless you allow it."
    }
}
