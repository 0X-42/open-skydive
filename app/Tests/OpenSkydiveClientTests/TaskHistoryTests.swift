import Foundation
import Testing
@testable import OpenSkydiveClient
@testable import OpenSkydiveCore

/// 面板和 History 的任务列表。服务端每次会话都从 1 开始编号，"1" 和 "c_000000000001" 每次都会再出现。
@Suite struct TaskHistoryTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let ok = ExecOutcome(ok: true, via: "ax-press")

    func task(_ id: String, _ state: String, _ title: String, notes: [String]? = nil) -> TaskUpdated {
        TaskUpdated(taskID: id, state: state, title: title, notes: notes)
    }

    func command(_ n: Int, _ line: String) -> WireCommand { WireCommand(cmdID: "c_00000000000\(n)", line: line) }

    func clock(_ n: Int, _ ms: Double) -> ClockReport {
        ClockReport(cmd_id: "c_00000000000\(n)", obs: ms, net: ms + 1, inf: ms + 2, line: nil, disp: ms + 3, app: ms + 4, fb: ms + 5)
    }

    @Test func aNewSessionsTaskGetsARecordOfItsOwn() throws {
        var tasks = [TaskRecord]()
        tasks.update(task("1", "active", "Find the report"), session: "a", mode: .background, now: start)
        tasks.commandDone(command(1, "click 1 2"), ok, session: "a")
        tasks.update(task("1", "done", "Find the report", notes: ["Found it."]), session: "a", mode: .background, now: start + 5)
        let first = tasks[0]

        tasks.update(task("1", "active", "Rename the slides"), session: "b", mode: .dryRun, now: start + 60)
        try #require(tasks.count == 2)
        #expect(tasks[1] == first)
        #expect(tasks[0].title == "Rename the slides" && tasks[0].state == "active" && tasks[0].mode == "dry-run")
        #expect(tasks[0].started == start + 60 && tasks[0].ended == nil && tasks[0].steps.isEmpty && tasks[0].notes.isEmpty)
        #expect(tasks[0].id != tasks[1].id)  // History 靠它区分选中的是哪条

        tasks.commandDone(command(1, "press cmd+s"), ok, session: "b")
        tasks.clock(clock(1, 100), session: "b")
        #expect(tasks[1] == first)
        #expect(tasks[0].steps.map(\.line) == ["press cmd+s"] && tasks[0].steps[0].think == 102)
        #expect(tasks.record("1", session: "b")?.title == "Rename the slides")
        #expect(tasks.record("1", session: "a") == first && tasks.record("1", session: "c") == nil)
    }

    /// 新会话还没有自己的任务时就来了步骤和计时，而列表里有别的会话留下的 "active" 记录。
    @Test func aStepOrATimingNeverLandsInAnotherSessionsRecord() {
        var old = TaskRecord(id: "1", title: "Find the report", state: "active", started: start, mode: "background")
        old.steps = [Step(id: "c_000000000001", line: "click 1 2", text: "Clicked", status: .done)]
        old.steps[0].think = 610
        var tasks = [old]
        tasks.commandDone(command(1, "press cmd+s"), ok, session: "b")
        tasks.commandDone(command(2, "press cmd+w"), ok, session: "b")
        tasks.clock(clock(1, 100), session: "b")
        #expect(tasks == [old])
    }

    @Test func theUpdatesOfOneTaskShareARecord() throws {
        var tasks = [TaskRecord]()
        tasks.update(task("1", "active", "Find"), session: "a", mode: .background, now: start)
        tasks.update(task("2", "queued", "Then rename"), session: "a", mode: .background, now: start + 1)
        tasks.commandDone(command(1, "click 1 2"), ExecOutcome(ok: false, error: "x", via: "none"), session: "a")
        tasks.commandDone(command(1, "click 1 2"), ok, session: "a", waitedMs: 3000)  // 同一步再报一次
        tasks.commandDone(command(2, "type \"hi\""), ok, session: "a")
        tasks.clock(clock(2, 10), session: "a")
        tasks.clock(clock(3, 99), session: "a")  // 没有这一步
        for seconds in [5.0, 9.0] {  // 服务端每次都把会话里的所有任务重发一遍
            tasks.update(task("1", "done", "Find the report", notes: ["Found it."]), session: "a", mode: .dryRun, now: start + seconds)
        }

        try #require(tasks.map(\.title) == ["Then rename", "Find the report"])
        let t = tasks[1]
        #expect(t.state == "done" && t.started == start && t.ended == start + 5 && t.mode == "background" && t.notes == ["Found it."])
        #expect(t.steps.map(\.text) == ["Clicked", "Typed \"hi\""] && t.steps.allSatisfy { $0.ok && $0.status == .done })
        #expect(t.steps.map(\.waitedMs) == [3000, nil])
        let s = t.steps[1]
        #expect([s.see, s.send, s.think, s.act, s.app, s.check] == [10, 11, 12, 13, 14, 15])
    }

    @Test func whatNobodyWillFinishIsStopped() {
        var tasks = ["active", "queued", "done", "stopped"].map { TaskRecord(id: $0, title: $0, state: $0, started: start, mode: "background") }
        let finished = Array(tasks[2...])
        tasks.stopUnfinished("Stopped: a setting changed.", at: start + 7)
        tasks.stopUnfinished("again")
        #expect(tasks[..<2].allSatisfy { $0.state == "stopped" && $0.ended == start + 7 && $0.notes == ["Stopped: a setting changed."] })
        #expect(Array(tasks[2...]) == finished)
    }
}

/// 历史文件。每个测试用自己的临时目录，不碰这台 Mac 上真实的历史。
@Suite final class HistoryStoreTests {
    /// 用 0.5.1 的记录定义编码出来的（只给键排了序）。记录格式要是读不了它，所有人升级后历史都会变空。
    static let from051 = #"""
    [{"id":"2","mode":"dry-run","notes":[],"started":800000100,"state":"active","steps":[],"title":"Rename the slides"},{"ended":800000012.5,"id":"1","mode":"background","notes":["Found it."],"started":800000000,"state":"done","steps":[{"act":60,"app":210,"check":130,"id":"c_000000000001","line":"click 712 116","ok":true,"see":90,"send":40.5,"status":"done","text":"Clicked","think":610,"via":"ax-press","waitedMs":3000},{"id":"c_000000000002","line":"type \"周报\"","ok":false,"status":"failed","text":"Typed \"周报\"","via":""}],"title":"Find the \"weekly\" report 周报"}]
    """#

    let folder: URL
    let store: HistoryStore
    let now = Date(timeIntervalSinceReferenceDate: 800_000_200)

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("openskydive-history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = HistoryStore(url: folder.appendingPathComponent("history.json"))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func write(_ s: String) throws { try Data(s.utf8).write(to: store.url) }
    func text(_ u: URL) throws -> String { String(decoding: try Data(contentsOf: u), as: UTF8.self) }
    func others() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent != "history.json" }
    }
    let fresh = TaskRecord(id: "s/1", title: "New", state: "done", started: Date(timeIntervalSinceReferenceDate: 800_000_150),
                           ended: Date(timeIntervalSinceReferenceDate: 800_000_160), mode: "background")
    var second: TaskRecord { var t = fresh; (t.id, t.title) = ("s/2", "Newer"); return t }

    @Test func aHistoryFrom051IsReadInFull() throws {
        try write(Self.from051)
        let tasks = store.load()
        try #require(tasks.map(\.id) == ["2", "1"])
        let t = tasks[1]
        #expect(t.title == "Find the \"weekly\" report 周报" && t.state == "done" && t.mode == "background" && t.notes == ["Found it."])
        #expect(t.started == Date(timeIntervalSinceReferenceDate: 800_000_000) && t.duration == 12.5)
        try #require(t.steps.count == 2)
        let s = t.steps[0]
        #expect([s.see, s.send, s.think, s.act, s.app, s.check, s.waitedMs] == [90, 40.5, 610, 60, 210, 130, 3000] && s.via == "ax-press")
        #expect(t.steps[1].text == "Typed \"周报\"" && !t.steps[1].ok && t.steps[1].status == .failed)

        store.save([fresh] + tasks, now: now)
        #expect(store.load().map(\.id) == ["s/1", "2", "1"] && store.load()[2] == t)
        #expect(try others().isEmpty)  // 没有丢东西，就不留备份
    }

    /// 退回 0.5.1 也不能丢历史：按它的定义（原样照抄）读出来，再由它保存一遍，内容不变。
    @Test func version051CanReadWhatIsSaved() throws {
        struct Step051: Codable {
            enum Status: String, Codable { case done, active, waiting, todo, failed }
            var id, line, text: String; var status: Status; var ok: Bool; var via: String
            var see, send, think, act, app, check, waitedMs: Double?
        }
        struct Task051: Codable { var id, title, state: String; var started: Date; var ended: Date?; var mode: String; var notes: [String]; var steps: [Step051] }
        var s = Step(id: "c_000000000001", line: "click 1 2", text: "Clicked", status: .failed, ok: false, via: "ax-press")
        (s.see, s.send, s.think, s.act, s.app, s.check, s.waitedMs) = (90, 40.5, 610, 60, 210, 130, 3000)
        var t = fresh
        (t.notes, t.steps) = (["Found it."], [s])
        store.save([t])
        let read = try JSONDecoder().decode([Task051].self, from: Data(contentsOf: store.url))
        try JSONEncoder().encode(read).write(to: store.url)
        t.format = nil
        #expect(store.load() == [t])
    }

    /// 加了字段这里就会失败：旧版本不认识它，重新保存会丢掉，所以 `currentFormat` 要加 1，再更新这张表。
    @Test func theFieldsOfTheCurrentFormat() {
        func fields(_ v: Any) -> [String] { Mirror(reflecting: v).children.compactMap(\.label) }
        #expect(TaskRecord.currentFormat == 1)
        #expect(fields(fresh) == ["id", "title", "state", "started", "ended", "mode", "notes", "steps", "format"])
        #expect(fields(Step(id: "", line: "", text: "", status: .done))
            == ["id", "line", "text", "status", "ok", "via", "see", "send", "think", "act", "app", "check", "waitedMs"])
    }

    @Test func noFileIsAnEmptyHistory() throws {
        #expect(store.load().isEmpty)
        store.save([fresh], now: now)
        #expect(store.load() == [fresh])
        #expect(try others().isEmpty)
    }

    /// 目录可能还没有，也可能在运行中被删掉。
    @Test func theFolderIsMadeWhenNeeded() throws {
        try FileManager.default.removeItem(at: folder)
        #expect(store.load().isEmpty)
        store.save([fresh], now: now)
        #expect(store.load() == [fresh])
        try FileManager.default.removeItem(at: folder)
        store.save([second, fresh], now: now)
        #expect(store.load() == [second, fresh])
    }

    @Test(arguments: ["{ not json", "", #"[{"id":"1"}]"#, #"{"version":2,"tasks":[]}"#])
    func aFileThatCannotBeReadIsNeverWrittenOver(saved: String) throws {
        try write(saved)
        #expect(store.load().isEmpty)
        #expect(try text(store.url) == saved && others().isEmpty)  // 只是读，没有动它
        store.save([], now: now)
        #expect(try text(store.url) == saved && others().isEmpty)  // 没有新内容，也不动它

        store.save([fresh], now: now)
        store.save([second, fresh], now: now + 60)
        #expect(store.load() == [second, fresh])
        let kept = try others()
        try #require(kept.count == 1)
        #expect(try text(kept[0]) == saved)
        #expect(kept[0].lastPathComponent.hasPrefix("history-backup-") && kept[0].pathExtension == "json")
    }

    /// 更新的版本多存了本版本不认识的内容：能读的照常显示，原文件整个留着，因为重新保存会丢掉那部分。
    @Test func aFileFromANewerVersionIsKept() throws {
        let newer = Self.from051.replacingOccurrences(of: #""id":"1","#, with: #""id":"1","format":99,"cost":0.12,"#)
        try write(newer)
        let tasks = store.load()
        #expect(tasks.map(\.id) == ["2", "1"])
        #expect(try text(store.url) == newer && others().isEmpty)
        store.save(tasks, now: now)
        #expect(try text(store.url) == newer && others().isEmpty)  // 没有新内容，不动它
        store.save([fresh] + tasks, now: now)
        let kept = try others()
        try #require(kept.count == 1)
        #expect(try text(kept[0]) == newer)

        // 之后就是本版本自己的文件了，不再留备份。
        let next = HistoryStore(url: store.url)
        next.save([second] + next.load(), now: now + 60)
        #expect(next.load().map(\.id) == ["s/2", "s/1", "2", "1"])
        #expect(try others().count == 1)
    }

    @Test func aFileThatCannotBeMovedAsideIsLeftAlone() throws {
        try write("{ not json")
        _ = store.load()
        store.save([fresh], now: now)
        let name = try #require(try others().first?.lastPathComponent)

        // 同一秒又来一个读不出的文件，备份名已经被占用。
        let again = HistoryStore(url: store.url)
        try write("also not json")
        _ = again.load()
        again.save([fresh], now: now)
        #expect(try text(store.url) == "also not json")
        #expect(try others().map(\.lastPathComponent) == [name] && text(others()[0]) == "{ not json")
        again.save([fresh], now: now + 1)
        #expect(again.load() == [fresh])
        #expect(try others().count == 2)
    }

    /// 目录一时进不去，文件就既读不出也看不到。能进去之后，它仍然是没读过的文件。
    @Test func aFileThatWasOutOfReachIsNotWrittenOverLater() throws {
        func allow(_ mode: Int) throws { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.path) }
        try write(Self.from051)
        try allow(0o000)
        defer { try? allow(0o700) }
        #expect(store.load().isEmpty)
        store.save([fresh], now: now)
        try allow(0o700)
        #expect(try text(store.url) == Self.from051 && others().isEmpty)

        store.save([fresh], now: now)
        #expect(store.load() == [fresh])
        let kept = try others()
        try #require(kept.count == 1)
        #expect(try text(kept[0]) == Self.from051)
    }

    /// 任务做到一半退出，文件里会留下 "active"。已经没有人在做了，再打开时不能显示成正在进行、还在计时。
    @Test func whatWasRunningWhenTheAppQuitIsStopped() throws {
        try write(Self.from051)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: store.url.path)
        let tasks = store.load()
        try #require(tasks.count == 2)
        #expect(tasks[0].state == "stopped" && tasks[0].ended == now && tasks[0].notes == ["Stopped: OpenSkydive quit."])
        #expect(tasks[1].state == "done" && tasks[1].notes == ["Found it."])
    }

    /// 服务端每次重发会话里的所有任务，没有变化的不该每条都写一次盘。
    @Test func nothingNewIsNotWritten() throws {
        func touched() throws -> Date? { try FileManager.default.attributesOfItem(atPath: store.url.path)[.modificationDate] as? Date }
        store.save([fresh])
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: store.url.path)
        store.save([fresh])
        store.save(store.load())
        #expect(try touched() == now)
        store.save([second, fresh])
        #expect(try touched() != now)
        #expect(store.load() == [second, fresh])

        var changed = second  // 条数没变，只是其中一步多了计时
        changed.steps = [Step(id: "c_000000000001", line: "click 1 2", text: "Clicked", status: .done)]
        store.save([changed, fresh])
        changed.steps[0].think = 610
        store.save([changed, fresh])
        #expect(store.load() == [changed, fresh])
    }

    @Test func theNewest200AreSaved() {
        store.save((0..<205).map { TaskRecord(id: "\($0)", title: "t", state: "done", started: now, mode: "background") })
        #expect(store.load().map(\.id) == (0..<200).map(String.init))
    }
}
