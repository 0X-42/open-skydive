import AppKit
import OpenSkydiveCore

/// Confirmations: who answers, what the pill says, where the pointer goes.
extension ClientSession {
    func confirm(_ r: ConfirmRequest) {
        switch confirmPolicy.decision(for: r, canAsk: overlay != nil, unattended: config.autoConfirm ?? false) {
        case .answer(let approved, let why):
            events.log("confirmation \(approved ? "approved" : "denied"): \(why)")
            send(EventType.confirmReply, ConfirmReply(confirmID: r.confirm_id, approved: approved))
        case .ask(let seconds):
            ask(r, seconds: seconds)
        }
    }

    /// The pill's buttons: Stop, and the answer to a request.
    func listenToPill() {
        overlay?.model.onStop = { [weak self] in self?.userStop() }
        overlay?.model.onConfirm = { [weak self] id, approved in self?.answered(id, approved) }
    }

    /// The user's answer, or a no when the time ran out or another request took its place.
    func answered(_ id: String, _ approved: Bool) {
        send(EventType.confirmReply, ConfirmReply(confirmID: id, approved: approved))
        if !approved { keepFrame(nil) }  // an allowed step still needs its frame until it has run
    }

    /// Show the request next to what it is about. The pointer flies there
    /// first, so "here" means something, and the element's own name follows
    /// as soon as its app has answered.
    func ask(_ r: ConfirmRequest, seconds: Double) {
        guard let model = overlay?.model else { return }
        let point = confirmPoint(r)
        // When the model may see OpenSkydive, a pointer and a pill arriving on the
        // target would count as the target changing, and the step would be dropped.
        let fly = point != nil && overlay?.visibleToCapture != true
        model.requestConfirm(id: r.confirm_id, copy: ConfirmCopy(request: r, pointed: fly), countdown: seconds, limit: r.countdown_s)
        keepFrame(pointsSomewhere(r) ? r.frame_seq : nil)
        guard let point else { return }
        if fly { model.fly(to: point, ripple: false) }
        let target = config.targetApp
        let bound = target != nil ? capturer?.bound : nil
        let lookup = nameLookup ?? { p in TargetName.pid(at: p, target: target, bound: bound).flatMap { TargetName.read(at: p, pid: $0) } }
        axWork.async { [weak self] in
            guard let name = lookup(point) else { return }
            DispatchQueue.main.async {
                self?.overlay?.model.nameConfirm(id: r.confirm_id, copy: ConfirmCopy(request: r, target: name, pointed: fly))
            }
        }
    }

    /// Where the step points, in screen points. Only from the frame it was
    /// written for: a newer frame may show something else at that spot.
    func confirmPoint(_ r: ConfirmRequest) -> CGPoint? {
        guard let seq = r.frame_seq, let mapping = frames[seq], let line = r.line,
              let command = CommandParser.parse(line, width: mapping.shotW, height: mapping.shotH)?.command
        else { return nil }
        return Self.globalPoint(of: command, in: mapping)
    }

    /// True for a step that clicks, drags or scrolls at a point, whether or not
    /// its frame is still known.
    func pointsSomewhere(_ r: ConfirmRequest) -> Bool {
        r.line.flatMap { CommandParser.parse($0)?.command?.point } != nil
    }

    /// Keep the frame a waiting request points at beyond the usual history, so
    /// the step runs against the picture the user answered for and is dropped
    /// if that spot changed while they decided, or if the app no longer has
    /// that picture at all. nil lets go of it.
    func keepFrame(_ seq: UInt32?) {
        askedFrame = seq
        history.keepFrom = seq
    }

    /// True when what the step points at may no longer be there. The step the
    /// user answered for is judged by the picture it was asked about; when the
    /// app no longer has that picture, nothing says the target is still there.
    func targetMayHaveChanged(_ cmd: WireCommand, _ command: Command) -> Bool {
        guard let point = command.point else { return false }
        let asked = askedFrame != nil && cmd.frame_seq == askedFrame
        if asked, !history.knows(cmd.frame_seq) { return true }
        return history.isStale(seq: cmd.frame_seq, now: clock.now(), point: point)
    }

    func remember(_ seq: UInt32, _ mapping: Mapping) {
        frames[seq] = mapping
        if frames.count > Self.frameMemory, let oldest = frames.keys.filter({ $0 != askedFrame }).min() { frames[oldest] = nil }
    }

    /// The same arithmetic `pump` uses for the step itself, so the request
    /// and the click can never point at different places.
    static func globalPoint(of command: Command, in mapping: Mapping) -> CGPoint? {
        guard let p = command.point else { return nil }
        let g = mapping.toGlobal(Double(p.x), Double(p.y))
        return CGPoint(x: g.x, y: g.y)
    }
}
