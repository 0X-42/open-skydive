import AppKit
import ApplicationServices
import OpenSkydiveCore

/// The name of what a step points at, read from the app on screen, so a
/// confirmation can say Click “Send” instead of coordinates. The app (often a
/// web page inside it) writes this text: it is only ever shown through
/// `ConfirmCopy`, which cleans it and keeps it inside quotes.
enum TargetName {
    /// One Accessibility call may take this long, and the whole lookup twice
    /// that: a busy app must not hold up the request.
    static let callTimeout: Float = 0.5
    static let budget: TimeInterval = 1
    static let parentsToTry = 2
    /// Roles that say what they are. A window or a group around the point
    /// says nothing about what a click there lands on.
    static let nameable = AXNode.textRoles.union(["AXStaticText", "AXImage", "AXCell"])

    struct Element: Equatable {
        var role = ""
        var title = ""
        var label = ""
        var placeholder = ""
        /// Read for static text only: never what the user typed into a field.
        var value = ""
    }

    /// `chain` is the element under the point, then its parents. A button or
    /// link names itself; text or an image inside one borrows its name.
    static func pick(_ chain: [Element]) -> String? {
        guard let hit = chain.first else { return nil }
        let pressable = chain.prefix(parentsToTry + 1).first { AXNode.pressRoles.contains($0.role) }
        if let pressable, let own = name(pressable) { return own }
        return nameable.contains(hit.role) ? name(hit) : nil
    }

    static func name(_ e: Element) -> String? {
        let visible = e.role == "AXStaticText" ? e.value : ""
        return [e.title, e.label, e.placeholder, visible].first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The app a step acts on: the session's target when it has one (the
    /// process the capture is bound to), else whoever owns the window there.
    static func pid(at point: CGPoint, target: String?, bound: ProcessIdentity?) -> pid_t? {
        if target != nil { return AXSearch.app(target: target, bound: bound)?.processIdentifier }
        return Apps.pidAt(point, excluding: [ProcessInfo.processInfo.processIdentifier])
    }

    /// Asks the app. Blocks for up to `budget`: call off the main thread.
    static func read(at point: CGPoint, pid: pid_t) -> String? {
        let deadline = Date().addingTimeInterval(budget)
        let app = AXNode.application(pid: pid)
        AXUIElementSetMessagingTimeout(app.element, callTimeout)
        // Only an element that really holds the point: an app that is not in
        // front can answer with its menu bar.
        guard let hit = app.element(at: point), bounded(hit).frame?.contains(point) == true else { return nil }
        var chain = [hit], seen = [Element]()
        while chain.count <= parentsToTry, Date() < deadline, let parent = chain.last?.parent { chain.append(bounded(parent)) }
        // Each element costs several questions, each with its own time limit: stop
        // as soon as the budget is spent, and say nothing rather than half of it.
        for node in chain {
            guard Date() < deadline else { return nil }
            seen.append(describe(node))
        }
        return Date() < deadline ? pick(seen) : nil
    }

    static func bounded(_ node: AXNode) -> AXNode {
        AXUIElementSetMessagingTimeout(node.element, callTimeout)
        return node
    }

    static func describe(_ n: AXNode) -> Element {
        let role = n.role
        return Element(role: role, title: n.title, label: n.label,
                       placeholder: AXNode.textRoles.contains(role) ? n.string("AXPlaceholderValue") ?? "" : "",
                       value: role == "AXStaticText" ? n.value ?? "" : "")
    }
}
