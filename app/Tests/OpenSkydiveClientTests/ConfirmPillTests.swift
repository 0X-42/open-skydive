import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// The confirmation pill: its words, where the pointer goes, where it is put
/// on the screen, and what the step points at.
@MainActor @Suite struct ConfirmPillTests: ConfirmFixture {
    // MARK: What the pill says and where the pointer goes

    @Test func thePointerGoesToTheTargetWithoutPretendingToClick() {
        let app = App()
        app.session.confirm(request("risk"))
        #expect(destination(app.model) == App.target)
        #expect(app.model.landingRipple == false)
        #expect(app.model.landing.isEmpty)  // nothing runs when it lands
        #expect(app.model.confirm?.copy.action == "Click here")
        #expect(app.model.confirm?.copy.reason == "May send, delete or pay")
    }

    /// A pointer and a pill landing on the target would be seen as the target
    /// changing, and the step the user allowed would be dropped as out of date.
    @Test func whenTheModelMaySeeOpenSkydiveThePointerStaysOffTheTarget() async throws {
        let app = App(seen: true)
        let start = app.model.pose.tip
        app.session.nameLookup = { _ in "Send" }
        app.session.confirm(request("risk"))
        #expect(destination(app.model) == start)
        #expect(app.model.confirm?.copy.action == "Click at 400, 100")
        try await settle { app.model.confirm?.copy.action != "Click at 400, 100" }
        #expect(app.model.confirm?.copy.action == "Click “Send”")  // it is still named
    }

    @Test func withoutTheFrameThePointerStaysAndTheWordsGiveThePoint() {
        for frame in [nil, 99] as [UInt32?] {
            let app = App()
            let start = app.model.pose.tip
            app.session.latest = App.frame  // never guessed from the newest frame
            app.session.confirm(request("risk", frame: frame))
            #expect(destination(app.model) == start)
            #expect(app.model.confirm?.copy.action == "Click at 400, 100")
        }
    }

    @Test func aStepWithoutAPointSaysWhatItPresses() {
        let app = App()
        let start = app.model.pose.tip
        app.session.confirm(request("combo", line: "press cmd+shift+delete"))
        #expect(destination(app.model) == start)
        #expect(app.model.confirm?.copy.action == "Press ⇧⌘Delete")
        #expect(app.model.confirm?.copy.reason == "This shortcut is hard to undo")
    }

    @Test func theNameOfTheTargetReplacesHereOnceTheAppAnswers() async throws {
        let app = App()
        var asked = [CGPoint]()
        app.session.nameLookup = { asked.append($0); return "Send\u{202E} now\n\"x\"" }
        app.session.confirm(request("risk"))
        try await settle { app.model.confirm?.copy.action != "Click here" }
        #expect(app.model.confirm?.copy.action == "Click “Send now 'x'”")  // cleaned, on one line, cannot close its quotes
        #expect(asked == [App.target])
    }

    @Test func aNameThatArrivesAfterTheAnswerIsDropped() {
        let app = App()
        app.session.confirm(request("risk"))
        app.model.answerConfirm(false)
        app.model.nameConfirm(id: "k1", copy: ConfirmCopy(action: "Click “Send”", reason: "x"))
        #expect(app.model.confirm == nil)
        app.session.confirm(request("paste", line: "press cmd+v"))
        app.model.nameConfirm(id: "other", copy: ConfirmCopy(action: "Click “Send”", reason: "x"))
        #expect(app.model.confirm?.copy.action == "Press ⌘V")
    }

    // MARK: The pill itself

    static let longest = ConfirmCopy(action: String(repeating: "W", count: 80), reason: String(repeating: "W", count: 80))

    /// Whatever the step and its target are called, both buttons stay in the
    /// pill and the pill stays inside the box it is laid out in.
    @Test func theLongestRequestStillFitsItsBoxWithBothButtons() {
        let pill = NSHostingView(rootView: ConfirmPill(copy: Self.longest, remaining: 30, total: 30, onApprove: {}, onCancel: {}))
        let size = pill.fittingSize
        #expect(size.width > ConfirmPill.textWidth && size.width <= PillPlacement.box.width)
        #expect(size.height > 0 && size.height <= PillPlacement.box.height)
    }

    @Test func aRequestIsNeverShownForNoTimeAtAll() {
        let m = BuddyModel()
        m.requestConfirm(id: "a", copy: Self.longest, countdown: 0, limit: 0)
        let asked = m.confirm
        #expect(asked?.total == ConfirmPolicy.shortestSeconds)
        #expect(asked.map { $0.remaining(at: $0.start) } == ConfirmPolicy.shortestSeconds)
    }

    /// The pointer flying to what a request is about has clicked nothing,
    /// so it must not draw the ring a click draws.
    @Test(.enabled(if: !Theme.Motion.reduce)) func onlyAClickDrawsAClickRing() {
        func ring(ripple: Bool) -> Bool {
            let m = BuddyModel()
            m.pace = PointerPace.fast
            m.fly(to: CGPoint(x: m.pose.tip.x + 40, y: m.pose.tip.y), ripple: ripple)
            guard let flight = m.flight else { return false }
            m.advance(pointer: .zero, now: flight.startTime + flight.duration + 0.01)
            return m.ripple != nil
        }
        #expect(ring(ripple: true))
        #expect(!ring(ripple: false))
    }

    // MARK: The pill stays where it can be answered

    @Test func thePillStaysOnTheScreen() {
        let screen = CGSize(width: 1440, height: 900), pill = CGSize(width: 420, height: 44)
        let middle = PillPlacement.center(body: CGPoint(x: 700, y: 400), pill: pill, screen: screen)
        #expect(middle.x == 700 && middle.y == 400 + Theme.Buddy.pillGap + 22)  // centred, just under the pointer
        let right = PillPlacement.center(body: CGPoint(x: 1430, y: 400), pill: pill, screen: screen)
        #expect(right.x + pill.width / 2 <= screen.width - PillPlacement.margin)
        let left = PillPlacement.center(body: CGPoint(x: 5, y: 400), pill: pill, screen: screen)
        #expect(left.x - pill.width / 2 >= PillPlacement.margin)
        let bottom = PillPlacement.center(body: CGPoint(x: 700, y: 890), pill: pill, screen: screen)
        #expect(bottom.y + pill.height / 2 < 890)  // above the pointer when there is no room below
        let narrow = PillPlacement.center(body: CGPoint(x: 10, y: 10), pill: pill, screen: CGSize(width: 300, height: 900))
        #expect(narrow.x == 150)
    }

    /// Settings > Show the on-screen pointer, turned off.
    @Test func aRequestIsShownEvenWhenThePointerIsHidden() {
        #expect(PillPlacement.shows(pointerVisible: false, asking: true))
        #expect(!PillPlacement.shows(pointerVisible: false, asking: false))  // the status pill goes with the pointer
        #expect(PillPlacement.shows(pointerVisible: true, asking: false))
    }

    // MARK: What a step points at

    typealias El = TargetName.Element

    @Test func aTargetIsNamedByItsButtonOrLink() {
        #expect(TargetName.pick([El(role: "AXButton", title: "Send")]) == "Send")
        #expect(TargetName.pick([El(role: "AXButton", label: "Close tab")]) == "Close tab")  // an icon button
        // Text or an image inside a button borrows the button's name.
        #expect(TargetName.pick([El(role: "AXStaticText", value: "Pay"), El(role: "AXLink", title: "Pay now")]) == "Pay now")
        #expect(TargetName.pick([El(role: "AXImage"), El(role: "AXGroup"), El(role: "AXButton", label: "Delete")]) == "Delete")
        #expect(TargetName.pick([El(role: "AXStaticText", value: "report.pdf"), El(role: "AXCell")]) == "report.pdf")
        #expect(TargetName.pick([El(role: "AXTextField", placeholder: "Search")]) == "Search")
    }

    @Test func aTargetIsNeverNamedByWhatTheUserTypedOrByItsSurroundings() {
        #expect(TargetName.pick([El(role: "AXTextField", value: "my secret draft")]) == nil)
        #expect(TargetName.pick([El(role: "AXTextArea", title: "  ", value: "dear all")]) == nil)
        // A window or a group around the point says nothing about what the click lands on.
        #expect(TargetName.pick([El(role: "AXGroup", title: "Toolbar")]) == nil)
        #expect(TargetName.pick([El(role: "AXWindow", title: "Inbox")]) == nil)
        #expect(TargetName.pick([El(role: "AXStaticText"), El(role: "AXGroup"), El(role: "AXGroup"), El(role: "AXButton", title: "Far away")]) == nil)
        #expect(TargetName.pick([]) == nil)
    }
}
