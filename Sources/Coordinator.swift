import AppKit
import SwiftUI

// Every packet belongs to one open window and list. Board data is snapshotted
// exactly once, on submission. Provider output is never parsed as a board edit.
struct CodexPacket: Codable, Equatable {
    let id: String
    let q: String
    var ctx: String? = nil
    var task: Int? = nil
    var fan: Int? = nil
    var ref: String? = nil

    static func parse(_ text: String) throws -> Self {
        let raw = Data(text.utf8)
        guard raw.count <= 32000,
              let dict = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              Set(dict.keys).isSubset(of: ["id","q","ctx","task","fan","ref"]),
              let p = try? JSONDecoder().decode(Self.self, from: raw),
              p.id.range(of: "^[A-Za-z0-9_-]{1,40}\\z", options: .regularExpression) != nil,
              !p.q.trimmed.isEmpty, p.q.utf8.count <= 24000, (0...2).contains(p.fan ?? 0),
              ["none","focus","task","board","today","week","all"].contains(p.ctx ?? "none"),
              (p.ctx == "task") == (p.task != nil), (p.task ?? 1) > 0 else { throw Problem("packet") }
        return p
    }
}

struct CodexFrame: Codable {
    var id: String
    var state: String
    var seq = 0
    var rev = 0
    var ack = false
    var data: String?
    var a: String?
    var ops: [String]?
    var workers: Int?
    var ms: Int?
    var error: String?
    var terminal: Bool { ["done","error","cancelled"].contains(state) }

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? String(decoding: encoder.encode(self), as: UTF8.self)) ?? "{}"
    }
}

private struct Exchange {
    let input: CodexPacket
    var frame: CodexFrame
}

// A newline-framed child process is started only by the Codex button.
// Keep pipe I/O and the Python event loop off AppKit's main queue.
final class CodexPipe {
    private let child = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let writer = DispatchQueue(label: "focus.codex.write")
    var receive: (([String:Any]) -> Void)?

    func start() throws {
        #if QA
        let source = CommandLine.arguments.contains("--codex-live") ? "Tools/coordinator.py" : "Tests/FakeCoordinator.py"
        let script = URL(fileURLWithPath: source).standardizedFileURL
        #else
        guard let script = Bundle.main.url(forResource: "coordinator", withExtension: "py") else { throw Problem("helper") }
        #endif
        child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        child.arguments = ["-I", "-B", script.path]
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        child.environment = ["HOME":home, "PATH":"\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                             "TMPDIR": NSTemporaryDirectory(), "LANG":"en_US.UTF-8"]
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try child.run()
        let reader = output.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let bytes = reader.availableData
                guard !bytes.isEmpty, buffer.count + bytes.count <= 256000 else { break }
                buffer += bytes
                while let end = buffer.firstIndex(of: 10) {
                    let line = buffer.prefix(upTo: end)
                    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String:Any] else { break }
                    buffer.removeSubrange(...end)
                    DispatchQueue.main.async { [weak self] in self?.receive?(obj) }
                }
            }
            DispatchQueue.main.async { [weak self] in self?.receive?(["state":"error", "error":"codex_exit"]) }
        }
    }

    func send(_ bytes: Data) {
        let handle = input.fileHandleForWriting
        writer.async { [weak self] in
            do { try handle.write(contentsOf: bytes + Data([10])) }
            catch { DispatchQueue.main.async { [weak self] in self?.receive?(["state":"error", "error":"pipe"]) } }
        }
    }

    func stop() {
        receive = nil
        let handle = input.fileHandleForWriting, process = child
        writer.async { try? handle.close() }
        if process.isRunning { process.terminate() }
    }
}

final class CodexSession: ObservableObject {
    weak var owner: Driver?
    private var pipe: CodexPipe?
    private var pending: Data?
    private var exchanges: [Exchange] = []
    private var active: String?
    private var seen = Set<String>()
    private var deadline: DispatchWorkItem?
    @Published private(set) var connection = "off"
    @Published private(set) var selected: CodexFrame?
    @Published var draft = ""
    @Published var issue: String?
    @Published var frozen: CodexFrame?
    @Published var context = "none"
    @Published var fan = 0
    @Published var follow = false
    private(set) var sentAt: Date?
    var busy: Bool { active != nil }
    var open: Bool { pipe != nil }
    var shown: CodexFrame? { frozen ?? selected }
    var request: CodexPacket? { exchanges.first(where: { $0.input.id == shown?.id })?.input }
    var query: String { request?.q ?? "" }
    var index: Int { exchanges.firstIndex(where: { $0.input.id == shown?.id }) ?? -1 }
    var count: Int { exchanges.count }
    var activeID: String? { active }
    var status: String {
        if let issue { return "{\"error\":\"\(issue)\"}" }
        return "{\"link\":\"\(connection)\",\"n\":\(count)}"
    }

    func begin() {
        guard pipe == nil else { return }
        issue = nil
        connection = "boot"
        let channel = CodexPipe()
        pipe = channel
        channel.receive = { [weak self, weak channel] msg in
            guard let self, channel != nil, self.pipe === channel else { return }
            self.handle(msg)
        }
        do { try channel.start(); timeout(65) }
        catch { fail("helper") }
    }

    func end() {
        deadline?.cancel()
        pipe?.stop()
        pipe = nil
        pending = nil
        active = nil
        sentAt = nil
        exchanges.removeAll()
        seen.removeAll()
        selected = nil
        frozen = nil
        draft = ""
        issue = nil
        context = "none"
        follow = false
        fan = 0
        connection = "off"
    }

    private func timeout(_ seconds: Double) {
        deadline?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.fail("timeout") }
        deadline = work
        DispatchQueue.main.asyncAfter(deadline: .now()+seconds, execute: work)
    }

    private func fail(_ code: String) {
        if active != nil { update("error", ["error":code]) }
        deadline?.cancel()
        pipe?.stop()
        pipe = nil
        pending = nil
        connection = "off"
        issue = code
    }

    private func handle(_ msg: [String:Any]) {
        guard let state = msg["state"] as? String else { fail("protocol"); return }
        if state == "ready" {
            guard connection == "boot", msg["model"] as? String == "gpt-6.2-sol",
                  msg["tier"] as? String == "ultrafast" else { fail("tier"); return }
            deadline?.cancel()
            connection = "ready"
            if let pending { self.pending = nil; pipe?.send(pending); timeout(135) }
            return
        }
        guard let id = msg["id"] as? String else { fail(msg["error"] as? String ?? "protocol"); return }
        guard active == id else { return }
        update(state, msg)
    }

    private func update(_ state: String, _ msg: [String:Any]) {
        guard let id = active, let i = exchanges.firstIndex(where: { $0.input.id == id }) else { return }
        var frame = exchanges[i].frame
        frame.state = state
        frame.seq += 1
        frame.data = msg["data"] as? String
        frame.a = msg["a"] as? String
        frame.ops = msg["ops"] as? [String]
        frame.workers = msg["workers"] as? Int
        frame.ms = msg["ms"] as? Int
        frame.error = msg["error"] as? String
        if frame.terminal {
            active = nil
            pending = nil
            if connection != "boot" { deadline?.cancel() }
        }
        exchanges[i].frame = frame
        if selected?.id == id { selected = frame }
        else { objectWillChange.send() }
    }

    @discardableResult func exchange(_ method: String, _ text: String) throws -> CodexFrame {
        guard let owner, owner.ready, !owner.privacyCover, owner.dialog == nil,
              owner.codexWindow?.isVisible == true else { throw Problem("open_codex") }
        if method != "codex-send" {
            guard let i = exchanges.firstIndex(where: { $0.input.id == text }) else { throw Problem("unknown_id") }
            switch method {
            case "codex-read": break
            case "codex-ack":
                guard exchanges[i].frame.terminal else { throw Problem("pending") }
                exchanges[i].frame.ack = true
                if selected?.id == text { selected = exchanges[i].frame }
            case "codex-cancel":
                if active == text {
                    if pending == nil {
                        pipe?.send(try JSONSerialization.data(withJSONObject: ["op":"cancel", "id":text]))
                    }
                    update("cancelled", [:])
                }
            default: throw Problem("method")
            }
            return exchanges[i].frame
        }
        let packet = try CodexPacket.parse(text)
        if let existing = exchanges.first(where: { $0.input.id == packet.id }) {
            guard packet == existing.input else { throw Problem("id_conflict") }
            return existing.frame
        }
        guard !seen.contains(packet.id) else { throw Problem("expired") }
        guard let channel = pipe else { throw Problem("offline") }
        guard !busy else { throw Problem("busy") }
        guard seen.count < 2048 else { throw Problem("restart") }
        var object: [String:Any] = ["id":packet.id, "q":packet.q, "fan":packet.fan ?? 0]
        if let ref = packet.ref {
            guard let prior = exchanges.first(where: { $0.input.id == ref }), prior.frame.state == "done" else {
                throw Problem("ref")
            }
            object["previous"] = ["q":prior.input.q, "a":prior.frame.a ?? ""]
        }
        let snapshot = try owner.codexContext(packet)
        if !snapshot.isEmpty { object["context"] = snapshot }
        let payload = try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
        guard payload.count <= 96000 else { throw Problem("oversize") }
        if exchanges.count >= 16 {
            guard let i = exchanges.firstIndex(where: { $0.frame.ack }) else { throw Problem("ack_required") }
            exchanges.remove(at: i)
        }
        seen.insert(packet.id)
        active = packet.id
        sentAt = Date()
        let frame = CodexFrame(id:packet.id, state:"accepted", rev:owner.revision)
        exchanges.append(Exchange(input:packet, frame:frame))
        follow = false
        selected = frame
        frozen = nil
        issue = nil
        if connection == "ready" { channel.send(payload); timeout(135) }
        else { pending = payload }
        return frame
    }

    func select(_ delta: Int) {
        let target = index + delta
        guard exchanges.indices.contains(target) else { return }
        frozen = nil
        follow = false
        selected = exchanges[target].frame
        issue = nil
    }

    func submit() {
        do {
            let text = draft.trimmed
            guard !text.isEmpty else { return }
            var raw = text
            if !text.hasPrefix("{") {
                guard !follow || shown?.state == "done" else { throw Problem("ref") }
                let p = CodexPacket(id:String(UUID().uuidString.prefix(8)), q:text, ctx:context, fan:fan,
                                    ref:follow ? shown?.id : nil)
                raw = String(decoding:try JSONEncoder().encode(p), as: UTF8.self)
            }
            let frame = try exchange("codex-send", raw)
            selected = frame
            frozen = nil
            draft = ""
            follow = false
            issue = nil
        } catch { issue = error.localizedDescription }
    }

    func action(_ method: String) {
        guard let id = method == "codex-cancel" ? active : shown?.id else { return }
        do { try exchange(method, id); issue = nil; frozen = nil }
        catch { issue = error.localizedDescription }
    }

    func stage() {
        guard let owner, !owner.privacyCover, owner.dialog == nil, let shown, shown.state == "done",
              let ops = shown.ops, !ops.isEmpty, !busy else { return }
        guard owner.revision == shown.rev else { issue = "stale"; return }
        guard owner.skyDraft.isEmpty else { issue = "draft"; return }
        let text = ops.joined(separator: "\n")
        guard ops.allSatisfy({ !$0.contains(where: \.isNewline) && !$0.contains(" ;; ") &&
            $0.range(of: #"^(?:[#@][1-9][0-9]*(?: |$)|[+!] |/plan [1-9][0-9]* )"#, options:.regularExpression) != nil
        }), let batch = try? SkyBatch(text), batch.lines.count == ops.count else { issue = "review_ops"; return }
        // Preview only. The standard Sky editor still requires an explicit Enter.
        owner.skyDraftChanged(text)
        owner.activateSky()
        issue = nil
    }

    func copy() {
        guard let owner, let frame = shown else { return }
        owner.clipboard.clearContents()
        owner.clipboard.setString(frame.json, forType: .string)
    }
}
