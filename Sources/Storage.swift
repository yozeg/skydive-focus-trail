import Foundation
import Darwin

enum DataHome {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Threadbar", isDirectory: true)

    static func prepare(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(folder.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == geteuid(),
              chmod(folder.path, 0o700) == 0 else { throw Problem(tr("Threadbar needs a private data folder.")) }
    }
}

final class Store {
    private let home: URL
    private let tools: URL
    static let postgresBin: URL = {
        if Bundle.main.bundleIdentifier == "local.zn.threadbar",
           let root = Bundle.main.resourceURL?.appendingPathComponent("pgsql"),
           FileManager.default.fileExists(atPath: root.path) {
            return root.appendingPathComponent("bin")
        }
        let candidates = ["/opt/homebrew/opt/postgresql@16/bin", "/usr/local/opt/postgresql@16/bin"]
        let path = candidates.first { FileManager.default.isExecutableFile(atPath:$0 + "/postgres") }
        return URL(fileURLWithPath:path ?? candidates[0])
    }()
    private var pg: OpaquePointer?
    private var lockFD: Int32 = -1
    private var manages = false
    private var cluster: URL { home.appendingPathComponent("pg16") }
    private let port = "56573"
    private(set) var saved = Saved()
    private(set) var journal = [Entry]()
    private var personalWeek: Weekly?
    private var clearedWeek: Weekly?
    var week: Weekly? { meetingID == nil ? personalWeek : nil }
    private var beforeClear: [String: (Saved, [Entry])] = [:]
    private var meetingID: UUID? { saved.board.meetingID }
    private var scope: String { meetingID?.uuidString ?? "personal" }
    private(set) var session: SessionClock?
    private var lastSample: Date?
    private var clearedTable: String {
        meetingID.map { "threadbar_cleared_" + $0.uuidString.replacingOccurrences(of: "-", with: "") } ?? "threadbar_cleared"
    }
    var canRestoreClear: Bool { beforeClear[clearedTable] != nil }
    private var eventSource: String {
        meetingID.map { "meeting_events WHERE meeting_id = '\($0.uuidString)'" } ?? "events"
    }
    private var eventInsert: String {
        meetingID.map { "INSERT INTO meeting_events(meeting_id, payload) SELECT '\($0.uuidString)', value" } ?? "INSERT INTO events(payload) SELECT value"
    }
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(home: URL = DataHome.url, tools: URL = Store.postgresBin) {
        self.home = home
        self.tools = tools
    }

    private func tool(_ name: String, _ arguments: [String], allowFailure: Bool = false) throws -> Bool {
        let job = Process()
        job.executableURL = tools.appendingPathComponent(name)
        job.arguments = arguments
        job.currentDirectoryURL = home
        job.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C", "HOME": NSHomeDirectory()]
        let output = Pipe()
        job.standardOutput = output
        job.standardError = output
        job.standardInput = FileHandle.nullDevice
        try job.run()
        let message = output.fileHandleForReading.readDataToEndOfFile()
        job.waitUntilExit()
        if job.terminationStatus != 0 && !allowFailure {
            throw Problem("\(name) · \(String(decoding: message.suffix(600), as: UTF8.self))")
        }
        return job.terminationStatus == 0
    }

    func start(seeds: [Seed]) throws {
        try DataHome.prepare(home)
        lockFD = Darwin.open(home.appendingPathComponent("owner.lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { throw Problem(tr("Threadbar is already running.")) }
        guard home.path.utf8.count <= 83 else { throw Problem(tr("Local socket path too long.")) }
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: tools.appendingPathComponent("postgres").path) else {
            throw Problem(tr("Homebrew postgresql@16 is missing."))
        }
        if !fm.fileExists(atPath: cluster.appendingPathComponent("PG_VERSION").path) {
            let staging = home.appendingPathComponent("init-\(UUID().uuidString)")
            _ = try tool("initdb", ["-D", staging.path, "--locale=C", "-E", "UTF8", "--auth-local=peer", "--auth-host=reject",
                                    "-c", "listen_addresses=", "-c", "port=\(port)", "-c", "unix_socket_permissions=0700",
                                    "-c", "unix_socket_directories=\(home.path)", "-c", "shared_buffers=16MB", "-c", "max_connections=10"])
            try fm.moveItem(at: staging, to: cluster)
        }
        if try !tool("pg_ctl", ["-D", cluster.path, "status"], allowFailure: true) {
            _ = try tool("pg_ctl", ["-D", cluster.path, "-l", home.appendingPathComponent("postgres.log").path, "-w", "-t", "12", "start"])
        }
        manages = true
        let escape = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") }
        pg = PQconnectdb("host='\(escape(home.path))' port=\(port) dbname=postgres user='\(escape(NSUserName()))' connect_timeout=3 application_name=Threadbar")
        guard let pg, PQstatus(pg) == CONNECTION_OK else { throw Problem(tr("Couldn’t connect to local PostgreSQL. {0}", pgError)) }
        try sql("""
        SET client_min_messages TO warning;
        SET statement_timeout = 3000;
        CREATE TABLE IF NOT EXISTS weekly_context (id int PRIMARY KEY CHECK(id=1), payload jsonb NOT NULL);
        CREATE TABLE IF NOT EXISTS panel (id int PRIMARY KEY CHECK(id=1), payload jsonb NOT NULL);
        CREATE TABLE IF NOT EXISTS events (seq bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, payload jsonb NOT NULL);
        CREATE TABLE IF NOT EXISTS meetings (
            id uuid PRIMARY KEY, payload jsonb NOT NULL, active boolean NOT NULL,
            created_at timestamptz NOT NULL DEFAULT now(), touched_at timestamptz NOT NULL DEFAULT now()
        );
        CREATE UNIQUE INDEX IF NOT EXISTS one_active_meeting ON meetings(active) WHERE active;
        CREATE TABLE IF NOT EXISTS meeting_events (
            seq bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, meeting_id uuid NOT NULL REFERENCES meetings(id), payload jsonb NOT NULL
        );
        CREATE INDEX IF NOT EXISTS meeting_event_order ON meeting_events(meeting_id, seq DESC);
        CREATE TABLE IF NOT EXISTS focus_sessions (
            id uuid PRIMARY KEY, scope text NOT NULL, seq bigint GENERATED ALWAYS AS IDENTITY, payload jsonb NOT NULL
        );
        CREATE INDEX IF NOT EXISTS session_order ON focus_sessions(scope, seq DESC);
        """)
        if let raw = try sql("SELECT payload::text FROM weekly_context WHERE id=1").first {
            // A malformed optional import must never lock the user out of the live board.
            if let value = try? decoder.decode(Weekly.self, from: raw), (try? value.validate()) != nil {
                personalWeek = value
            }
        }
        if let data = try sql("SELECT id::text FROM meetings WHERE active").first {
            guard let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { throw Problem(tr("Check the meeting ID.")) }
            (saved, journal) = try readList(id)
        } else if try !sql("SELECT id FROM panel WHERE id = 1").isEmpty {
            (saved, journal) = try readList(nil)
        } else {
            var change = Change(saved, at: Date(), source: "Startup")
            try change.initialize(seeds)
            try commit(change)
        }
    }

    private func writeWeek(_ value: Weekly) throws {
        try sql("INSERT INTO weekly_context(id,payload) VALUES(1,$1::jsonb) ON CONFLICT(id) DO UPDATE SET payload=EXCLUDED.payload", encoder.encode(value))
    }

    func saveWeek(_ value: Weekly) throws {
        guard meetingID == nil, !canRestoreClear, value.through >= (week?.through ?? 0) else { throw Weekly.invalid }
        try value.validate()
        guard week != value else { return }
        try writeWeek(value)
        personalWeek = value
    }

    func importWeek(_ text: String) throws {
        var value = try Weekly.decode(text)
        if let old = week {
            value.paused = old.paused
            if value.through == old.through && value.cards == old.cards { value.activity = old.activity }
        }
        try saveWeek(value)
    }

    private var pgError: String { pg.map { String(cString: PQerrorMessage($0)) } ?? tr("Not connected.") }

    @discardableResult
    private func sql(_ query: String, _ value: Data? = nil) throws -> [Data] {
        guard let pg else { throw Problem(tr("Storage is closed.")) }
        let output: OpaquePointer?
        if let value {
            output = String(decoding: value, as: UTF8.self).withCString { cstr in
                var ptr: UnsafePointer<CChar>? = cstr
                return PQexecParams(pg, query, 1, nil, &ptr, nil, nil, 0)
            }
        } else {
            output = PQexec(pg, query)
        }
        guard let output else { throw Problem(pgError) }
        defer { PQclear(output) }
        guard [PGRES_COMMAND_OK, PGRES_TUPLES_OK].contains(PQresultStatus(output)) else { throw Problem(pgError) }
        return (0..<PQntuples(output)).map { row in
            Data(bytes: PQgetvalue(output, row, 0), count: Int(PQgetlength(output, row, 0)))
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try sql("BEGIN")
        do {
            try body()
            try sql("COMMIT")
        } catch {
            _ = try? sql("ROLLBACK")
            throw error
        }
    }

    // Meeting rows and events live separately from the legacy personal list.
    // Only internal UUID values are interpolated, user-entered fields use parameters.
    private func readList(_ id: UUID?) throws -> (Saved, [Entry]) {
        let source = id.map { "meetings WHERE id = '\($0.uuidString)'" } ?? "panel WHERE id = 1"
        let events = id.map { "meeting_events WHERE meeting_id = '\($0.uuidString)'" } ?? "events"
        guard let raw = try sql("SELECT payload::text FROM \(source)").first else { throw Problem(tr("List not found.")) }
        let next = try decoder.decode(Saved.self, from: raw)
        guard next.board.meetingID == id, next.previous == nil || next.previous?.meetingID == id,
              (next.older ?? []).allSatisfy({ $0.board.meetingID == id }) else {
            throw Problem(tr("Invalid task list. No data changed."))
        }
        try next.board.validate()
        let history = try sql("SELECT payload::text FROM \(events) ORDER BY seq DESC LIMIT 5000").map {
            try decoder.decode(Entry.self, from: $0)
        }
        return (next, history.reversed())
    }

    func scopedHistory(_ id: Int, limit: Int = 5000) throws -> [Entry] {
        let condition = meetingID == nil ? "WHERE" : "AND"
        return try sql("SELECT payload::text FROM \(eventSource) \(condition) payload->>'item' = '\(id)' ORDER BY seq DESC LIMIT \(min(5000, max(1, limit)))")
            .map { try decoder.decode(Entry.self, from: $0) }
    }

    // Fetch the complete active meeting on demand, including cancellations beyond the UI window.
    func meetingNotes() throws -> [Int: [String]] {
        guard let meetingID else { return [:] }
        let rows = try sql("""
        SELECT payload::text FROM meeting_events WHERE meeting_id = '\(meetingID.uuidString)'
          AND (payload->>'action' IN ('Note', '\(Russian.noteAction)') OR payload->>'cancels' IS NOT NULL) ORDER BY seq
        """).map { try decoder.decode(Entry.self, from: $0) }
        let cancelled = Set(rows.compactMap(\.cancels))
        var notes = [Int: [String]]()
        for row in rows where !cancelled.contains(row.batch) {
            if let id = row.item, !row.detail.isEmpty { notes[id, default: []].append(row.detail) }
        }
        return notes
    }

    func recentMeetings() throws -> [MeetingInfo] {
        try sql("""
            SELECT jsonb_build_object('id', id, 'members', payload->'board'->'members',
                'created', EXTRACT(EPOCH FROM created_at),
                'count', jsonb_array_length(payload->'board'->'items'),
                'topic', COALESCE((SELECT item->>'title' FROM jsonb_array_elements(payload->'board'->'items') item
                                     WHERE item->>'phase'='focus' LIMIT 1), payload->'board'->'items'->0->>'title'))::text
            FROM meetings WHERE NOT active ORDER BY touched_at DESC
            """).map { try decoder.decode(MeetingInfo.self, from: $0) }
    }

    // Session rows contain task numbers, durations and counts only. Scope is
    // an internal UUID or the personal list. No titles, notes or window names.
    private func writeSession(_ record: WorkSession) throws {
        try sql("""
            INSERT INTO focus_sessions (id, scope, payload) VALUES ('\(record.id.uuidString)', '\(scope)', $1::jsonb)
            ON CONFLICT (id) DO UPDATE SET payload = excluded.payload
            """, encoder.encode(record))
    }

    func sessions(at date: Date = Date(), limit: Int? = nil) throws -> SessionReport {
        var rows = try sql("SELECT payload::text FROM focus_sessions WHERE scope = '\(scope)' ORDER BY seq DESC")
            .map { try decoder.decode(WorkSession.self, from: $0) }
        if let session, rows.first?.id == session.id { rows[0] = session.snapshot(at: date) }
        return SessionReport(rows, liveID: session?.id, limit: limit)
    }

    // Cross-list totals are available only in the personal dashboard. Never
    // combine equal numeric IDs from different lists into a single task.
    func meetingRollups() throws -> [SessionGroup] {
        guard meetingID == nil else { return [] }
        let rows = try sql("""
            SELECT jsonb_build_object('key', scope, 'record', payload)::text
            FROM focus_sessions WHERE scope <> 'personal' ORDER BY seq DESC
            """)
        struct Row: Decodable { let key: String; let record: WorkSession }
        var groups = [String: SessionGroup]()
        for item in rows {
            let row = try decoder.decode(Row.self, from: item)
            groups[row.key, default: SessionGroup(id: row.key, date: row.record.start)].add(row.record)
        }
        return groups.values.sorted { $0.date > $1.date }
    }

    func endSession(at date: Date = Date()) throws {
        guard let session else { return }
        try writeSession(session.snapshot(at: date))
        self.session = nil
        lastSample = nil
    }

    // A stalled timer can indicate sleep. Never charge a suspended process
    // for the gap. During a quiet meeting the shared focus remains active.
    func sample(at date: Date, idle: TimeInterval) throws {
        guard var current = session else { return }
        if let lastSample, date.timeIntervalSince(lastSample) > 75 {
            try endSession(at: lastSample)
        } else if !saved.board.isMeeting && min(idle, date.timeIntervalSince(current.lastAction)) >= Double(saved.board.delay) {
            try endSession(at: date.addingTimeInterval(-idle))
        } else {
            lastSample = date
            if date.timeIntervalSince(current.checkpoint) >= 30 {
                try writeSession(current.snapshot(at: date))
                current.markCheckpoint(date)
                session = current
            }
        }
    }

    @discardableResult
    func startMeeting(_ names: [String]) throws -> UUID {
        guard meetingID == nil else { throw Problem(tr("A meeting is active. End it first.")) }
        let id = UUID()
        let members = try MeetingCommand.validate(names)
        let next = Saved(board: Board(delay: saved.board.delay, members: members, meetingID: id))
        try next.board.validate()
        try endSession()
        try sql("INSERT INTO meetings(id, payload, active) VALUES ('\(id.uuidString)', $1::jsonb, true)", encoder.encode(next))
        saved = next
        journal = []
        return id
    }

    func switchList(to id: UUID?) throws {
        guard (meetingID == nil) != (id == nil) else { throw Problem(tr("End the current meeting first.")) }
        let next = try readList(id)
        let target = id ?? meetingID!
        try endSession()
        try sql("UPDATE meetings SET active = \(id == nil ? "false" : "true"), touched_at = now() WHERE id = '\(target.uuidString)'")
        (saved, journal) = next
    }

    private func writePanel(_ state: Saved) throws {
        guard state.board.meetingID == meetingID, state.previous == nil || state.previous?.meetingID == meetingID else {
            throw Problem(tr("List changed. Check the meeting."))
        }
        let query = meetingID.map { "UPDATE meetings SET payload = $1::jsonb WHERE id = '\($0.uuidString)' AND active" }
            ?? "INSERT INTO panel(id,payload) VALUES (1,$1::jsonb) ON CONFLICT (id) DO UPDATE SET payload=excluded.payload"
        try sql(query, encoder.encode(state))
    }

    // Each list has its own temporary undo table, including older entries.
    func clearBoard() throws {
        guard !canRestoreClear else { throw Problem(tr("List already cleared.")) }
        let empty = Saved(board: Board(members: saved.board.members, meetingID: meetingID))
        try transaction {
            if let session { try writeSession(session.snapshot(at: Date())) }
            try sql("""
                CREATE TEMP TABLE \(clearedTable)_stats ON COMMIT PRESERVE ROWS AS
                    SELECT * FROM focus_sessions WHERE scope = '\(scope)';
                DELETE FROM focus_sessions WHERE scope = '\(scope)';
                """)
            try sql("CREATE TEMP TABLE \(clearedTable) ON COMMIT PRESERVE ROWS AS SELECT * FROM \(eventSource)")
            try sql("DELETE FROM \(eventSource)")
            if meetingID == nil { try sql("DELETE FROM weekly_context WHERE id=1") }
            try writePanel(empty)
        }
        session = nil
        lastSample = nil
        if meetingID == nil { clearedWeek = personalWeek; personalWeek = nil }
        beforeClear[clearedTable] = (saved, journal)
        saved = empty
        journal = []
    }

    func restoreClear() throws {
        guard let (original, previousJournal) = beforeClear[clearedTable] else { throw Problem(tr("No clear operation to undo.")) }
        try transaction {
            if meetingID == nil, let clearedWeek { try writeWeek(clearedWeek) }
            try writePanel(original)
            let table = meetingID == nil ? "events" : "meeting_events"
            try sql("""
            INSERT INTO \(table) OVERRIDING SYSTEM VALUE SELECT * FROM pg_temp.\(clearedTable) ORDER BY seq;
            INSERT INTO focus_sessions OVERRIDING SYSTEM VALUE SELECT * FROM pg_temp.\(clearedTable)_stats;
            DROP TABLE pg_temp.\(clearedTable), pg_temp.\(clearedTable)_stats;
            """)
        }
        if meetingID == nil { personalWeek = clearedWeek; clearedWeek = nil }
        saved = original
        journal = previousJournal
        beforeClear[clearedTable] = nil
    }

    func commit(_ change: Change) throws {
        try change.saved.board.validate()
        var updated = change.saved
        updated.revision = (saved.revision ?? 0) + 1
        var tracking = session
        if !change.work.isEmpty {
            if tracking == nil { tracking = SessionClock(at: change.now, previous: saved.board.current?.id) }
            tracking?.record(change)
        }
        let breakAt = change.events.contains { $0.action == "Break" && $0.source == "Timer" }
            ? updated.board.current?.idleFrom : nil
        try transaction {
            try writePanel(updated)
            if !change.events.isEmpty {
                try sql("\(eventInsert) FROM jsonb_array_elements($1::jsonb)", encoder.encode(change.events))
            }
            if let tracking, !change.work.isEmpty || breakAt != nil {
                try writeSession(tracking.snapshot(at: breakAt ?? change.now))
            }
            if canRestoreClear { try sql("DROP TABLE pg_temp.\(clearedTable), pg_temp.\(clearedTable)_stats") }
        }
        session = breakAt == nil ? tracking : nil
        if !change.work.isEmpty { lastSample = change.now }
        beforeClear[clearedTable] = nil
        if meetingID == nil { clearedWeek = nil }
        saved = updated
        journal.append(contentsOf: change.events)
        if journal.count > 5000 { journal.removeFirst(journal.count - 5000) }
    }

    func stop() {
        if let session {
            let now = Date()
            let end = lastSample.flatMap { now.timeIntervalSince($0) > 75 ? $0 : nil } ?? now
            try? writeSession(session.snapshot(at: end))
        }
        session = nil
        lastSample = nil
        beforeClear.removeAll()
        if let pg { PQfinish(pg); self.pg = nil }
        if manages {
            _ = try? tool("pg_ctl", ["-D", cluster.path, "-m", "fast", "-t", "8", "-w", "stop"])
            manages = false
        }
        if lockFD >= 0 { Darwin.close(lockFD); lockFD = -1 }
    }

    deinit { stop() }
}
