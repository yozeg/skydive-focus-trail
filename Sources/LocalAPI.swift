import Foundation
import Darwin

struct Request: Decodable {
    let method: String
    let text: String?
    let id: Int?
    let limit: Int?
    let op: String?
    let expectedRev: Int?
    let since: Int?
    let event: String?
    let threadID: String?
    let turnID: String?
    let subagentID: String?
    // codex-send accepts profile here or in the packet. For codex-steer,
    // text is the string packet ID and steer is the new input.
    let profile: String?
    let steer: String?

    init(method: String, text: String? = nil, id: Int? = nil, limit: Int? = nil,
         op: String? = nil, expectedRev: Int? = nil, since: Int? = nil, event: String? = nil,
         threadID: String? = nil, turnID: String? = nil, subagentID: String? = nil,
         profile: String? = nil, steer: String? = nil) {
        self.method = method
        self.text = text
        self.id = id
        self.limit = limit
        self.op = op
        self.expectedRev = expectedRev
        self.since = since
        self.event = event
        self.threadID = threadID
        self.turnID = turnID
        self.subagentID = subagentID
        self.profile = profile
        self.steer = steer
    }

    var commandMethod: String {
        guard method == "apply" || method == "run" else { return method }
        let input = text ?? ""
        if input.trimmed.hasPrefix(";") { return "run" }
        return SkyBatch.isInline(input) || (method == "apply" && input.trimmed.contains(where: \.isNewline)) ? "batch" : "run"
    }
}

struct Reply: Encodable {
    var ok = true
    var codex: CodexFrame?
    var error: String?
    var current: Int?
    var delay: Int?
    var items: [Item]?
    var events: [Entry]?
    var hotkey: String?
    var visible: Bool?
    var lastID: Int?
    var editing: Bool?
    var instructions: String?
    var summary: String?
    var meetingID: UUID?
    var members: [String]?
    var meetingHotkey: String?
    var skyHotkey: String?
    var skyMode: Bool?
    var context: String?
    var applied: Int?
    var changedIDs: [Int]?
    var receipt: String?
    var hasDraft: Bool?
    var guideVisible: Bool?
    var guideHotkey: String?
    var duplicate: Bool?
    var receiptRevision: Int?
    var language: String?
    var appearance: Appearance?
    var styleCommand: String?
    var revision: Int?
    var undoDepth: Int?
    var compact: Bool?
    var canRestoreClear: Bool?
    var stats: SessionReport?
    var week: Weekly?
    var weekThrough: Int?
    var cardCount: Int?
    var refreshing: Bool?
    var refreshError: String?
    var resume: ResumePayload?
    var op: String?
    var conflictRev: Int?
    var hookApplied: Bool?
}

// One JSON line per private, same-user connection. No web listener or URL scheme.
final class LocalAPI {
    private var listener: DispatchSourceRead?
    private let queue = DispatchQueue(label: "threadbar.local")
    private let url: URL
    init(home: URL = DataHome.url) { url = home.appendingPathComponent("control.sock") }

    func start(_ handler: @escaping (Request) throws -> Reply) throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Problem(tr("Couldn’t create the local socket.")) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let size = MemoryLayout<sockaddr_un>.size
        address.sun_len = UInt8(size)
        let path = url.path.utf8CString
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            close(fd)
            throw Problem(tr("Socket path is too long."))
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.map { UInt8(bitPattern: $0) }) }
        unlink(url.path)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(size)) }
        }
        guard result == 0, chmod(url.path, 0o600) == 0, listen(fd, 8) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            close(fd)
            throw Problem(tr("Couldn’t open the local API."))
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler {
            let peer = accept(fd, nil, nil)
            guard peer >= 0 else { return }
            defer { close(peer) }
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(peer, &uid, &gid) == 0, uid == geteuid() else { return }
            _ = fcntl(peer, F_SETFL, 0)
            _ = fcntl(peer, F_SETFD, FD_CLOEXEC)
            var flag: Int32 = 1
            var timeout = timeval(tv_sec: 3, tv_usec: 0)
            setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &flag, 4)
            setsockopt(peer, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(peer, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var reply: Reply
            do {
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while true {
                    let count = read(peer, &buffer, buffer.count)
                    if count <= 0 { return }
                    guard data.count + count <= 65536 else { throw Problem(tr("Request is too large.")) }
                    let chunk = buffer.prefix(count)
                    if let newline = chunk.firstIndex(of: 10) {
                        data.append(contentsOf: chunk[..<newline])
                        break
                    }
                    data.append(contentsOf: chunk)
                }
                let req = try JSONDecoder().decode(Request.self, from: data)
                reply = try DispatchQueue.main.sync { try handler(req) }
            } catch {
                reply = Reply(ok: false, error: error.localizedDescription)
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard var data = try? encoder.encode(reply) else { return }
            data.append(10)
            data.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let n = write(peer, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                    if n <= 0 { break }
                    offset += n
                }
            }
        }
        source.setCancelHandler { close(fd) }
        listener = source
        source.resume()
    }

    func stop() {
        if listener != nil { listener?.cancel(); listener = nil; unlink(url.path) }
    }
    deinit { stop() }
}
