import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// A session with a pill to ask on, the frame the request was written for,
/// its log, and everything it tells the brain. Offline: no brain, no windows,
/// no Accessibility calls.
final class ConfirmApp {
    static let frame = Mapping(shotW: 1000, shotH: 500, display: DisplayGeometry(id: 1, x: 0, y: 0, widthPt: 2000, heightPt: 1000, scale: 2))
    /// Frame px (400, 100) on that mapping: the centre of that pixel, in screen points.
    static let target = CGPoint(x: 801, y: 201)

    let session: ClientSession
    var log = [String]()
    var sent = [Envelope]()
    var model: BuddyModel { session.overlay!.model }

    /// `seen`: the user lets the model see OpenSkydive's own pointer and pill.
    init(_ policy: ConfirmPolicy = ConfirmPolicy(), pill: Bool = true, unattended: Bool? = nil, seen: Bool = false) {
        var config = SessionConfig()
        config.confirmPolicy = policy
        config.autoConfirm = unattended
        session = ClientSession(config: config, overlay: pill ? OverlayController() : nil)
        session.frames[17] = ConfirmApp.frame
        session.history.record(seq: 17, ts: session.clock.now() - 10, changedRect: [])  // sent ten seconds ago
        session.nameLookup = { _ in nil }
        // Weak: a step still running when its test ends keeps the session alive a little longer.
        session.events.log = { [weak self] in self?.log.append($0) }
        session.connection.onSend = { [weak self] in self?.sent.append($0) }
        session.listenToPill()
        session.overlay?.setVisibleToCapture(seen)
    }

    func payloads<T: Decodable>(_ type: String, as payload: T.Type) -> [T] {
        sent.filter { $0.type == type }.compactMap { try? $0.payload(payload) }
    }

    /// The answers given to the brain, as "id yes" or "id no". A request still being asked has none.
    var answers: [String] {
        payloads(EventType.confirmReply, as: ConfirmReply.self).map { "\($0.confirm_id) \($0.approved ? "yes" : "no")" }
    }

    /// What became of each step, as "id ok" or "id" and why not.
    var results: [String] {
        payloads(EventType.commandResults, as: CommandResults.self).flatMap(\.results).map { "\($0.cmd_id) \($0.error ?? "ok")" }
    }
}

/// What the suites about confirmations and failures share.
@MainActor protocol ConfirmFixture {}

extension ConfirmFixture {
    typealias App = ConfirmApp

    func request(_ code: String?, line: String = "click 400 100", id: String = "k1", frame: UInt32? = 17, wait: Double = 60) -> ConfirmRequest {
        var r = ConfirmRequest(confirmID: id, cmdID: "c1", summary: line, countdown: wait)
        r.line = line
        r.reason_code = code
        r.frame_seq = frame
        return r
    }

    func off() -> ConfirmPolicy {
        var p = ConfirmPolicy()
        p.askRisky = false
        return p
    }

    /// Where the pointer is heading (with Reduce Motion it is already there).
    func destination(_ m: BuddyModel) -> CGPoint { m.flight?.end ?? m.pose.tip }

    /// Let the pointer arrive, so the step it was flying to runs.
    func land(_ m: BuddyModel) { m.advance(pointer: .zero, now: BuddyModel.now + longerThanAnyFlight) }
    var longerThanAnyFlight: Double { 30 }

    func settle(until done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(nanoseconds: 5_000_000) }
    }

    func event(_ type: String, _ data: JSONValue) -> Envelope { Envelope(type: type, ts: 0, data: data) }
}
