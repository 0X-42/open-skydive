import Foundation
import OpenSkydiveCore

/// One executed line and its six clocks (ms), for the popover and History.
public struct Step: Identifiable, Codable, Equatable {
    public enum Status: String, Codable { case done, active, waiting, todo, failed }
    public var id: String  // cmd_id
    public var line: String
    public var text: String  // plain words: "Typed \"Jev\""
    public var status: Status
    public var ok = true
    public var via = ""
    public var see: Double?, send: Double?, think: Double?, act: Double?, app: Double?, check: Double?
    public var waitedMs: Double?  // confirmation wait inside Act
    public var totalMs: Double { [see, send, think, act, app, check].compactMap { $0 }.reduce(0, +) }

    public init(id: String, line: String, text: String, status: Status, ok: Bool = true, via: String = "") {
        (self.id, self.line, self.text, self.status, self.ok, self.via) = (id, line, text, status, ok, via)
    }

    /// Plain words for a command line ("click 712 116" -> "Clicked").
    static func words(for line: String) -> String {
        guard let c = CommandParser.parse(line)?.command else { return line }
        switch c {
        case .type(let t): return "Typed \"\(t)\""
        case .click: return "Clicked"
        case .double: return "Double-clicked"
        case .press(let k): return "Pressed \(k.joined(separator: "+"))"
        case .scroll: return "Scrolled"
        case .drag: return "Dragged"
        case .move: return "Moved"
        case .wait(let ms): return "Waited \(ms) ms"
        case .say(let t): return "Said \"\(t)\""
        case .done(let t): return t.isEmpty ? "Done" : t
        case .inspect: return "Looked closer"
        default: return line
        }
    }
}

public struct TaskRecord: Identifiable, Codable, Equatable {
    /// 本版本写出的格式。只有旧版本重新保存会丢内容时才加 1。
    static let currentFormat = 1

    public var id: String  // 会话名/服务端编号，0.5.1 写的只有服务端编号
    public var title: String
    public var state: String  // active | queued | done | stopped
    public var started: Date
    public var ended: Date?
    public var mode: String
    public var notes: [String] = []
    public var steps: [Step] = []
    /// 保存时的格式，nil 是 0.5.1 或更早。写在每条记录里并且可以缺省，而不是包在列表外层，
    /// 这样 0.5.1 和本版本能互相读对方的文件。
    var format: Int? = TaskRecord.currentFormat
    public var duration: Double { (ended ?? Date()).timeIntervalSince(started) }
    public var landed: Bool { state == "done" }

    public init(id: String, title: String, state: String, started: Date, ended: Date? = nil, mode: String, notes: [String] = []) {
        (self.id, self.title, self.state, self.started, self.ended, self.mode, self.notes) = (id, title, state, started, ended, mode, notes)
    }
}

/// 面板和 History 的任务列表。服务端每次会话都从 1 开始给任务和步骤编号，编号只在那次会话里
/// 有意义，所以下面都要带上 `session`：每次会话一个、不会重复的名字。
extension [TaskRecord] {
    public mutating func update(_ t: TaskUpdated, session: String, mode: InputMode, now: Date = Date()) {
        let id = Self.id(t.task_id, session)
        guard let i = firstIndex(where: { $0.id == id }) else {
            insert(TaskRecord(id: id, title: t.title, state: t.state, started: now, mode: mode.rawValue, notes: t.notes ?? []), at: 0)
            return
        }
        self[i].state = t.state
        self[i].title = t.title
        if let n = t.notes { self[i].notes = n }
        if t.state == "done" || t.state == "stopped" { self[i].ended = self[i].ended ?? now }
    }

    public func record(_ taskID: String, session: String) -> TaskRecord? {
        let id = Self.id(taskID, session)
        return first { $0.id == id }
    }

    /// 步骤记到这次会话正在做的任务上；没有这样的任务就不记。
    public mutating func commandDone(_ c: WireCommand, _ out: ExecOutcome, session: String, waitedMs: Double? = nil) {
        guard let i = own(session).first(where: { self[$0].state == "active" }) else { return }
        var s = Step(id: c.cmd_id, line: c.line, text: Step.words(for: c.line), status: out.ok ? .done : .failed, ok: out.ok, via: out.via)
        s.waitedMs = waitedMs
        if let j = self[i].steps.firstIndex(where: { $0.id == c.cmd_id }) { self[i].steps[j] = s } else { self[i].steps.append(s) }
    }

    public mutating func clock(_ c: ClockReport, session: String) {
        for i in own(session) {
            guard let j = self[i].steps.firstIndex(where: { $0.id == c.cmd_id }) else { continue }
            self[i].steps[j].see = c.obs
            self[i].steps[j].send = c.net
            self[i].steps[j].think = c.inf
            self[i].steps[j].act = c.disp
            self[i].steps[j].app = c.app
            self[i].steps[j].check = c.fb
            return
        }
    }

    public mutating func stopUnfinished(_ why: String, at end: Date = Date()) {
        for i in indices where self[i].state == "active" || self[i].state == "queued" {
            self[i].state = "stopped"
            self[i].ended = end
            self[i].notes.append(why)
        }
    }

    private static func id(_ taskID: String, _ session: String) -> String { "\(session)/\(taskID)" }
    private func own(_ session: String) -> [Int] { indices.filter { self[$0].id.hasPrefix(Self.id("", session)) } }
}

/// 任务历史的文件。`load()` 没能完整读出的文件，第一次写入前先改名留着，不直接覆盖。
/// 应用开着的时候别的程序改了这个文件，则不检查，下一次写入会覆盖它。
public final class HistoryStore {
    static let limit = 200
    let url: URL
    /// 文件里已有的内容。服务端会反复发送没有变化的任务，没有新内容就不写。
    private var saved: [TaskRecord] = []
    /// 文件里有本版本写不回去的内容。没读过文件时一律当作有。
    private var keepsFile = true

    public init(url: URL = HistoryStore.standardURL) { self.url = url }

    public static var standardURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OpenSkydive/history.json")
    }

    public func load() -> [TaskRecord] {
        (saved, keepsFile) = ([], true)
        guard let data = try? Data(contentsOf: url), var tasks = try? JSONDecoder().decode([TaskRecord].self, from: data) else { return [] }
        keepsFile = false
        for i in tasks.indices where (tasks[i].format ?? 0) > TaskRecord.currentFormat {
            keepsFile = true
            tasks[i].format = TaskRecord.currentFormat
        }
        // 退出时没做完的任务已经没有人在做了，结束时间取最后一次保存的时间。
        let lastSave = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        tasks.stopUnfinished("Stopped: OpenSkydive quit.", at: lastSave ?? Date())
        saved = tasks
        return tasks
    }

    public func save(_ tasks: [TaskRecord], now: Date = Date()) {
        let newest = Array(tasks.prefix(Self.limit))
        guard newest != saved, let data = try? JSONEncoder().encode(newest) else { return }
        do {
            if keepsFile { try setAside(now) }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            // 写成功了才算数：目录进不去时也看不到文件，那不等于没有文件。
            (saved, keepsFile) = (newest, false)
        } catch {
            NSLog("OpenSkydive: the task history was not saved: %@", error.localizedDescription)
        }
    }

    private func setAside(_ now: Date) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let kept = url.deletingLastPathComponent().appendingPathComponent("history-backup-\(f.string(from: now)).json")
        try FileManager.default.moveItem(at: url, to: kept)
        NSLog("OpenSkydive: the task history could not be read in full; the old file is now %@", kept.lastPathComponent)
    }
}
