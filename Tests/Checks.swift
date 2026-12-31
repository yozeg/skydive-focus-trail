import Foundation

func check(_ value: @autoclosure () throws -> Bool, _ name: String, line: Int = #line) rethrows {
    if try !value() { fatalError("FAIL \(line) · \(name)") }
    print("✓ \(name)")
}
func rejected(_ input: String, _ saved: Saved) -> Bool {
    var change = Change(saved, at: Date(), source: "check")
    do { try change.apply(Command.parse(input)); return false } catch { return true }
}

@main struct Checks {
    static func main() {
        do { try exercise() }
        catch { fputs("FAILED · \(error.localizedDescription)\n", stderr); exit(1) }
    }

    static func weekTests(_ store: Store) throws -> Weekly {
        let now = Weekly.now
        let card = Weekly.Card(id: "test", title: "Sample task", status: .next, at: now,
            summary: "Private review", next: "/done 1", refs: ["Source · case"])
        var week = Weekly(through: now, coverage: "Sample week", cards: [card])
        let raw = String(decoding: try JSONEncoder().encode(week), as: UTF8.self)
        let original = store.saved
        let events = store.journal.map(\.id)
        let session = try store.sessions()
        try store.importWeek(raw)
        try store.importWeek(raw)
        let second = try store.sessions()
        check(store.week == week && original.board == store.saved.board && store.saved.revision == original.revision &&
              store.journal.map(\.id) == events && session.count == second.count, "idempotent weekly import does not create work")
        let handoff = original.board.handoff(weekly: week)
        check(handoff.contains("Private review") && !original.board.handoff(task: 1, weekly: week).contains("Private review") &&
              !Instructions.rules.contains("Private review"), "summary only in broad personal context")
        check(!week.context(original.board, now: now + Weekly.span + 1).contains("Private review"), "evidence expires")
        var candidate = Change(original, at: Date(), source: "Panel")
        try candidate.queue(card)
        check(candidate.saved.board.current == original.board.current && card.match(candidate.saved.board)?.plan == "Plan · /done 1",
              "literal weekly plan cannot run as a command or change focus")
        do { try candidate.queue(card); fatalError("duplicate weekly task") } catch {}
        try candidate.apply(.rename(2, "Renamed"))
        check(card.match(candidate.saved.board)?.id == 2, "stable card link after rename")
        var linked = card
        linked.task = 1; linked.original = "Different"
        check(linked.match(original.board) == nil, "never rebind a link to a recycled ID")
        week.cards.append(card)
        check((try? week.validate()) == nil, "duplicate keys rejected")
        week.cards.removeLast()
        week.activity = .init(checked: now, counts: [:], updates: [], anchors: [:], issues: [])
        week.paused = true
        try store.saveWeek(week)
        var late = week
        late.through -= 1; late.cards[0].at -= 1
        do { try store.saveWeek(late); fatalError("older snapshot overwrote review") } catch {}
        try store.importWeek(raw)
        check(store.week == week, "reimport preserves activity and pause")
        return week
    }

    static func meetingTests(_ store: Store) throws {
        let personal = store.saved
        let history = store.journal.map(\.id)
        for input in ["/meet Sam", "/meet Sam sam", "/meet A B C D", "/meet a +b", "=/end"] {
            check((try? MeetingCommand.parse(input)) == nil, "reject invalid meeting syntax")
        }
        let id = try store.startMeeting(["Alex", "Sam"])
        check(store.saved.board.items.isEmpty && store.journal.isEmpty && store.saved.previous == nil && store.week == nil,
              "isolated meeting board hides personal brief")
        do { try store.importWeek("{}"); fatalError("meeting write") } catch {}
        let epoch = Date()
        func edit(_ input: String) throws {
            var change = Change(store.saved, at: epoch, source: "one Mac")
            try change.apply(Command.parse(input))
            try store.commit(change)
        }
        try edit("! New topic")
        try edit("/to SAM Check design")
        try edit("/to Alex Compare deadline")
        try edit("/by Sam Need two screens")
        try edit("/join Mia")
        try edit("/assign 2 Mia")
        for input in ["/join Greg", "/to Mary Other", "/assign 2 Vic", "/by Maria Unknown", "/by Sam", "/assign 2", "/to Alex"] {
            check(rejected(input, store.saved), "reject invalid meeting edit")
        }
        try edit("#3 Current")
        try edit("/report 2 Obsolete")
        try edit("@2 Pending")
        try edit("/correct 2 Approved")
        try check(try store.meetingNotes()[2] == ["Pending", "Verified · Approved"],
                  "a correction supersedes a meeting report across an intervening note")
        try check(try store.receiveHook(event: "Stop", id: 1, turnID: "meeting", privacyCover: false) == .ignored,
                  "personal hook cannot bind the same ID in a meeting")
        var time = Change(store.saved, at: epoch.addingTimeInterval(123), source: "timer")
        time.tick(idle: 0)
        try store.commit(time)
        check(store.saved.board.current?.id == 3 && store.saved.board.items[0].phase == .lost &&
              store.saved.board.items[1].phase == .ready, "shared attention timer, assignments do not expire")
        let saved = store.saved
        let events = store.journal.map(\.id)
        try store.clearBoard()
        check(store.saved.board.members == saved.board.members && store.saved.board.items.isEmpty, "clear retains active roster only")
        try store.switchList(to: nil)
        check(store.saved.board == personal.board && store.journal.map(\.id) == history && !store.canRestoreClear,
              "personal board does not inherit meeting undo")
        let second = try store.startMeeting(["Alex", "Maria", "Lee"])
        try edit("! Another topic")
        do { try store.commit(time); fatalError("accepted stale meeting commit") } catch {}
        try store.switchList(to: nil)
        try store.switchList(to: id)
        try store.restoreClear()
        check(store.saved.board == saved.board && store.journal.map(\.id) == events, "restore in original meeting only")
        let recap = store.saved.board.meetingSummary ?? ""
        check(recap.contains("Mia\n• #2 Check design") && !recap.contains("Another topic"), "recap isolates meeting scope")
        store.stop()
        try store.start(seeds: [])
        check(store.saved.board == saved.board && store.journal.map(\.id) == events, "restart stays on the shared list")
        try store.switchList(to: nil)
        let recents = try store.recentMeetings()
        check(recents.count == 2 && Set(recents.map(\.id)) == [id, second], "recent meetings preserved")
        check(store.saved.board == personal.board && store.journal.map(\.id) == history &&
              store.saved.previous == personal.previous && rejected("/to Sam Private", store.saved),
              "personal tasks, history and undo unchanged")
    }

    static func skyAndBatchChecks() throws {
        let epoch = Date(timeIntervalSince1970: 10)
        var seed = Change(Saved(board: Board(members: ["Alex", "Sam"], meetingID: UUID())), at: epoch, source: "check")
        try seed.apply(.create("Launch", focus: true))
        let before = seed.saved
        let commands = try SkyBatch("/to Sam Compare design\r\n/to Alex Check deadline\n\n/by Sam Yes\n/wait 1 >2 Call\n=text")
        var result = Change(before, at: epoch, source: "Sky")
        try result.apply(commands)
        let b = result.saved.board
        check(commands.lines.count == 5 && b.current?.id == 2 && Set(result.events.map(\.batch)).count == 1 &&
              result.saved.previous == before.board, "Sky multiline batch is a single undoable transaction")
        var undo = Change(result.saved, at: epoch, source: "Sky")
        try undo.apply(.undo)
        check(undo.saved.board.items == before.board.items && undo.saved.board.nextID == 4 &&
              undo.events.first?.cancels == result.events.first?.batch, "single undo never recycles IDs")
        check(!b.skyContext(task: 3).contains("Call") && !b.skyContext(task: 3).contains("Compare design"), "scoped task context")
        for line in [";theme paper", "/stats", "/resume", "/context", "/summary", "/clear", "/reset", "/meet Alex Sam", "/end"] {
            for (op, rev): (String?, Int?) in [("check", nil), (nil, 0)] {
                do { try Command.validateWriteOptions(line, op: op, expectedRev: rev); fatalError("accepted write options for \(line)") }
                catch let error as Problem where error.errorDescription == "op_unsupported" {}
            }
        }
        let denied = ["/undo", "/clear", "/reset", "/end", "/meet", "/sky", "/help", "/summary", "/context", "/resume",
                      "/by Tom no", "plain text", "@99 error", "/delay 0"]
        for input in denied {
            var probe = Change(before, at: epoch, source: "Sky")
            do {
                try probe.apply(SkyBatch("! First\n\n" + input))
                fatalError("accepted \(input)")
            } catch {
                guard error.localizedDescription.contains("Line 3"), probe.events.isEmpty, probe.saved.board == before.board else {
                    throw Problem("partial batch · \(input)")
                }
            }
        }
        check((try? SkyBatch(String(repeating: "+ A\n", count: 51))) == nil &&
              (try? SkyBatch(String(repeating: "+ A\n", count: 50)))?.lines.count == 50 &&
              (try? SkyBatch("=" + String(repeating: "É", count: 25000))) == nil, "batch command and byte limits enforced")
        var hidden = Change(result.saved, at: epoch, source: "test")
        try hidden.apply(.set(3, .done, "archived entry"))
        check(!hidden.saved.board.skyContext().contains("archived entry") &&
              hidden.saved.board.skyContext(task: 3).contains("archived entry"), "archived notes stay out of broad context")

        // Legacy decode, retry window scoping, and 10-step undo bound.
        var saved = try JSONDecoder().decode(Saved.self, from: Data(#"{"board":{"items":[],"nextID":1,"delay":120}}"#.utf8))
        check(saved.undoDepth == 0 && saved.revision == nil, "legacy board decodes without migration")
        func apply(_ input: String) throws {
            var change = Change(saved, at: epoch, source: "checks")
            if input == "/undo" { try change.apply(.undo) } else { try change.apply(SkyBatch(input)) }
            saved = change.saved
        }
        try apply("! Topic ;; + Task")
        var cache = RetryWindow()
        let key = RetryWindow.Key([.note(1, "yes")], on: saved.board, needsFocus: false)
        cache.record(key, success: .init(time: 50, message: "ok", ids: [1], lastID: 1, revision: 1))
        check(cache.previous(key, at: 57.999) != nil && cache.previous(key, at: 58) == nil, "8s exact retry boundary")
        let other = RetryWindow.Key(key.actions, on: Board(members: ["Alex", "Sam"], meetingID: UUID()), needsFocus: false)
        check(other != key, "retry keys scoped to list")
        for i in 0..<12 { try apply("@1 Note \(i)") }
        check(saved.undoDepth == 10, "undo depth limited to 10")
        for _ in 0..<10 { try apply("/undo") }
        check(saved.undoDepth == 0 && rejected("/undo", saved) && saved.board.current?.note == "Note 1", "ten consecutive undos")
    }

    static func returnChecks() throws {
        var saved = Saved(), journal = [Entry]()
        func run(_ input: String) throws {
            var edit = Change(saved, at: Date(), source: "Panel")
            try edit.apply(Command.parse(input))
            saved = edit.saved
            journal += edit.events
        }
        for line in ["! A", "! B", "! C", "+ B", "/rename 2 Renamed"] { try run(line) }
        let original = saved.board
        let card = original.resumeCard(events: journal, revision: 0)
        check(card.back.map(\.id) == [2, 1] && card.back.last?.switchedToID == 2 &&
              card.back.last?.switchedToTitle == "Renamed" && original.skyContext().contains("Switched to “Renamed”") &&
              !original.skyContext(task: 1).contains("Switched to"), "duplicate titles and renames respect ID and row scope")
        try run("/back")
        check(saved.board.current?.id == 2 && saved.board.switchTrail?.map(\.fromID) == [1], "return pops without a reverse hop")
        try run("/назад")
        check(saved.board.current?.id == 1 && saved.board.switchTrail?.isEmpty == true, "second return unwinds to A")
        try run("/undo")
        try run("/undo")
        check(saved.board == original && rejected("/back 3", saved), "undo restores focus and the entire trail")
        try run("/done 2")
        try run("/back")
        check(saved.board.current?.id == 1 && saved.board.switchTrail?.isEmpty == true && rejected("/back 2", saved),
              "closed hops are skipped and removed")
        for line in ["/ask 3 /done 1", "/lesson . Keep private", "/report . Stale report", "/correct . Checked truth"] {
            try run(line)
        }
        let board = saved.board
        let resume = board.resumeCard(events: journal, revision: 1)
        let wire = String(decoding: try JSONEncoder().encode(resume), as: UTF8.self)
        let hidden = String(decoding: try JSONEncoder().encode(board.resumeCard(events: journal, revision: 1, hideNotes: true)), as: UTF8.self)
        let brief = board.skyContext(task: 1, hideNotes: true) + board.skyContext(task: 3, hideNotes: true)
        check(board.current?.id == 1 && board.current?.supersededNote == "Agent report · Stale report" &&
              resume.focus?.fact == "Verified · Checked truth" && resume.focus?.lesson == "Keep private" &&
              resume.questions.first?.question == "/done 1" && board.skyContext().contains("Verified · Checked truth") &&
              !board.skyContext().contains("Stale report") && !wire.contains("Stale report") &&
              ["Keep private", "/done 1", "Checked truth"].allSatisfy { !hidden.contains($0) && !brief.contains($0) },
              "literal questions, corrections and rules preserve focus and redact superseded or hidden text")
        var later = Change(saved, at: Date().addingTimeInterval(1), source: "Panel")
        try later.apply(SkyBatch("/report 1 Fresh report ;; @1 Follow-up"))
        let updated = later.saved.board
        let history = journal + later.events
        let changes = updated.resumeCard(events: history, revision: 2, at: later.now).changes.map(\.detail)
        let today = updated.today(history, at: later.now)
        check(changes.contains("Agent report · Fresh report") && !changes.contains("Agent report · Stale report") &&
              today.contains("Fresh report") && !today.contains("Stale report"),
              "today and resume keep reports made after a correction even after another note")
        try run("/ask 3 -")
        try run("/lesson . -")
        check(saved.board.items[2].question == nil && saved.board.current?.lesson == nil, "clears remove both pinned fields")
    }

    static func sessionChecks() throws {
        let temp = URL(fileURLWithPath: "/private/tmp/tb-sessions-\(UUID().uuidString)")
        let store = Store(home: temp)
        defer { store.stop(); try? FileManager.default.removeItem(at: temp) }
        let t = Date().addingTimeInterval(-7200)
        func at(_ seconds: Double) -> Date { t.addingTimeInterval(seconds) }
        func edit(_ seconds: Double, _ text: String, source: String = "Sky") throws {
            var change = Change(store.saved, at: at(seconds), source: source)
            try change.apply(SkyBatch(text))
            try store.commit(change)
        }
        try store.start(seeds: [])
        try edit(0, "! Write launch email ;; + Fix login")
        let beforeHook = store.saved
        let commands = store.session?.snapshot(at: t).totals
        func stopHook() throws -> Store.HookResult {
            try store.receiveHook(event: "Stop", id: 2, threadID: "thread", turnID: "turn", privacyCover: false)
        }
        try check(try store.receiveHook(event: "SessionStart", id: 2, privacyCover: false) == .readOnly &&
                  store.receiveHook(event: "Stop", id: 2, turnID: "turn", privacyCover: true) == .ignored &&
                  store.saved.revision == beforeHook.revision && stopHook() == .applied && stopHook() == .duplicate &&
                  store.saved.revision == (beforeHook.revision ?? 0) + 1 && store.saved.board.current == beforeHook.board.current &&
                  store.saved.board.items[1].hookBadge == "Codex ready" && store.journal.last?.source == "Hook" &&
                  store.saved.undoDepth == beforeHook.undoDepth && store.session?.snapshot(at: t).totals == commands,
                  "bound hook commits once without moving focus or adding work")
        try edit(10, "@1 Link to demo", source: "Panel")
        try edit(50, "#2 Check redirect")
        try edit(80, "/wait 2 >1 Add demo link")
        let live = try store.sessions(at: at(100))
        check(live.count == 1 && live.summary.seconds == 100 && live.totals.tasks[1]?.seconds == 70 &&
              live.totals.tasks[2]?.seconds == 30 && live.summary.switches == 2 && live.summary.returns == 1,
              "focus split and handoff do not double-count")
        try store.sample(at: at(111), idle: 0)
        try store.endSession(at: at(120))
        try check(try store.sessions(at: at(400)).summary.seconds == 120, "closed session does not grow")
        try edit(400, "#2", source: "API")
        try edit(450, "/pause 2 ;; #1 ;; /pause 1 ;; #2")
        try store.sample(at: at(475), idle: 0)
        try store.sample(at: at(1000), idle: 0)
        let all = try store.sessions(at: at(1200), limit: 1)
        check(all.count == 2 && all.sessions.count == 1 && all.liveID == nil && all.summary.seconds == 195,
              "sleep and gaps excluded from session totals")
        try edit(1300, "#1")
        var idle = Change(store.saved, at: at(1460), source: "Timer")
        idle.tick(idle: 125)
        try store.commit(idle)
        let paused = try store.sessions()
        check(paused.liveID == nil && paused.summary.seconds == 230, "personal break ends at last input")
        store.stop()
        try store.start(seeds: [])
        try check(try stopHook() == .duplicate && store.sessions().sessions == paused.sessions,
                  "relaunch preserves hook deduplication and never adds offline hours")
        _ = try store.startMeeting(["Alex", "Sam"])
        try edit(1600, "! Discuss release")
        try store.sample(at: at(1650), idle: 3600)
        try store.endSession(at: at(1700))
        try check(try store.sessions().summary.seconds == 100, "quiet meeting separated from personal sessions")
        try store.switchList(to: nil)
        try store.clearBoard()
        try check(try store.sessions().count == 0, "confirmed clear removes scoped statistics")
        try store.restoreClear()
        let restored = try store.sessions()
        try check(try stopHook() == .duplicate && restored.sessions == paused.sessions,
                  "undo clear restores session history and hook deduplication")
        do { try edit(2000, "#1 ;; /wait 10000"); fatalError("invalid batch") } catch {}
        try check(try store.sessions().sessions == restored.sessions, "failed commands add no statistics")
        try store.clearBoard()
        try edit(2000, "! New focus ;; + New task")
        try check(try stopHook() == .applied, "a new board accepts the same hook key after clear")

        // Live report update must not double-accumulate or leak private state on wire.
        var liveRec = WorkSession(start: t)
        var archived = WorkSession(start: t.addingTimeInterval(-240))
        archived.totals.tasks[10] = TaskTime(seconds: 30, skySeconds: 2, commands: 5)
        var report = SessionReport([liveRec, archived], liveID: liveRec.id)
        for tick in 1...5 {
            liveRec.through = t.addingTimeInterval(Double(tick))
            liveRec.totals.tasks[10] = TaskTime(seconds: Double(tick), skySeconds: Double(tick), switches: 1, commands: 1)
            report = report.updating(liveRec)
            var expected = archived.totals
            expected.add(liveRec.totals)
            guard report.totals == expected && report.summary == expected.total else {
                throw Problem("Live session accumulated more than once")
            }
        }
        let wire = try JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as! [String: Any]
        check(Set(wire.keys) == ["sessions", "totals", "count", "liveID", "summary"], "no private state in statistics API")
    }

    static func dailyChecks() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        let start = calendar.startOfDay(for: now)
        var board = Board(nextID: 3)
        board.items = [Item(id: 1, title: "Work", phase: .focus, since: start),
                       Item(id: 2, title: "Done", phase: .done, since: start)]
        func entry(_ text: String, date: Date? = nil, task: Int = 1, action: String = "Note", cancels: UUID? = nil) -> Entry {
            Entry(id: UUID(), batch: UUID(), time: date ?? now, item: task, title: "Old name",
                  action: action, detail: text, source: "Panel", cancels: cancels)
        }
        let gone = entry("Cancelled")
        let history = [entry("Yesterday", date: start.addingTimeInterval(-1)),
                       entry("Midnight", date: start), gone, entry("Undo", cancels: gone.batch),
                       entry("Closed", task: 2), entry("Window", action: "Window linked"),
                       entry("Future", date: now.addingTimeInterval(20)), entry("Current")]
        let text = board.today(history, at: now, calendar: calendar)
        check(text.contains("00:00") && text.contains("Midnight") && text.contains("Current") &&
              ["Yesterday", "Cancelled", "Closed", "Window", "Old name", "Future"].allSatisfy { !text.contains($0) },
              "daily context isolates local-day open non-cancelled activity")
        check(board.handoff(task: 1, weekly: nil, journal: history) == board.skyContext(task: 1),
              "single-task handoff excludes daily activity")
        board.members = ["Alex", "Sam"]
        board.meetingID = UUID()
        check(board.today(history, at: now, calendar: calendar).isEmpty, "no personal timeline in meetings")
        var shared = Change(Saved(board: board), at: now, source: "Panel")
        try shared.apply(.note(1, "Shared"))
        let card = shared.saved.board.resumeCard(events: shared.events + history, revision: 1, at: now)
        check(card.scope == "meeting" && card.changes.map(\.detail) == ["Shared"],
              "meeting resume excludes personal history with the same ID")
    }

    static func exercise() throws {
        let oldStyle = Data("""
        {"language":"fr","background":"#101B2B","text":"#F0F7FF","accent":"#7DD3FC","alert":"#FFA185",
         "width":512,"size":105,"opacity":88,"radius":9,"allIcons":true,"showNotes":false,"hints":false}
        """.utf8)
        let style = try JSONDecoder().decode(Appearance.self, from: oldStyle)
        check(style.language == .fr && style.theme == .ocean && style.width == 512 && style.size == 105 &&
              style.opacity == 88 && style.radius == 9 && style.allIcons && !style.showNotes && !style.hints &&
              !style.shield && !style.notch && !style.voice && !style.skyWatch && style.skyIdleStop == 0,
              "v1.10 appearance preserves preferences without enabling observation, automation or speech")
        let oldSession = Data("""
        {"id":"F5716444-9047-4184-AE10-45B037AF994B","start":0,"through":42,
         "totals":{"tasks":{"3":{"seconds":42,"skySeconds":30,"switches":1,"returns":0,"commands":2,"skyCommands":1}},
                   "skyCommands":1,"panelCommands":1,"apiCommands":0}}
        """.utf8)
        let legacy = try JSONDecoder().decode(WorkSession.self, from: oldSession)
        check(legacy.totals.tasks[3]?.skySeconds == 30 && legacy.totals.total.seconds == 42 &&
              legacy.totals.skydiveActive == 0 && legacy.totals.skydiveIdle == 0,
              "v1.10 Sky editor time stays intact and never becomes observed Skydive time")
        try dailyChecks()
        try returnChecks()
        try skyAndBatchChecks()
        var saved = Saved()
        let epoch = Date(timeIntervalSince1970: 1000)
        func run(_ line: String, _ t: Double) throws {
            var change = Change(saved, at: epoch.addingTimeInterval(t), source: "check")
            try change.apply(Command.parse(line))
            saved = change.saved
        }
        func tick(_ t: Double, _ idle: Double = 0) {
            var change = Change(saved, at: epoch.addingTimeInterval(t), source: "clock")
            change.tick(idle: idle)
            saved = change.saved
        }
        try run("! First", 0)
        try run("+ Second", 5)
        try run("#2 and a note", 10)
        tick(129)
        check(saved.board.ordered.first?.id == 2, "grace interval")
        tick(130)
        check(saved.board.ordered.first?.phase == .lost && saved.board.items[0].switchedTo == "Second", "lost item pinned with destination")
        try run("/wait 2", 135)
        try run("#1", 140)
        tick(280, 134)
        check(saved.board.current?.idleFrom != nil && saved.board.items[1].phase == .waiting, "silence alone never marks lost")
        try run("#2", 281)
        check(saved.board.items[0].phase == .lost, "switch after idle flags old task")
        try run("/undo", 282)
        check(saved.board.current?.id == 1 && saved.board.items[1].phase == .waiting, "undo restores both sides")
        check(rejected("#77", saved) && rejected("/dne 2", saved) && rejected("/delay -1", saved) && rejected("!   ", saved), "reject invalid commands")
        try run("! Third", 1000)
        try run("/undo", 1001)
        try run("! Fourth", 1002)
        check(saved.board.current?.id == 4, "identifiers are never recycled")
        try run("/wait 4 >2 Writing a reply", 1005)
        tick(1300)
        check(saved.board.current?.id == 2 && saved.board.items.last?.phase == .waiting && saved.board.current?.note == "Writing a reply",
              "single-step handoff preserves intentional wait")
        check(rejected("/pause 1 >4", saved) && rejected("/pause >2", saved), "reject stale or circular handoff")
        try run("/undo", 1301)
        check(saved.board.current?.id == 4 && saved.board.items[1].phase == .waiting, "handoff is one undo unit")

        // PostgreSQL persistence, exclusive lock, SQL parameter binding, rollback and clear/restore.
        try sessionChecks()
        let temp = URL(fileURLWithPath: "/private/tmp/threadbar test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = Store(home: temp)
        defer { store.stop() }
        try store.start(seeds: [Seed(title: "First", phase: .focus, note: "", snapshot: nil)])
        var edit = Change(store.saved, at: Date(), source: "check")
        let body = "#1 Sample '); DROP TABLE panel; -- 🪂\nline"
        let rev = store.saved.revision ?? 0
        func prepare(_ db: Store, _ text: String, op: String = "check:1") throws -> Store.WriteDecision {
            try db.prepareWrite(method: "run", text: text, op: op, expectedRev: rev)
        }
        guard case .apply(let key?) = try prepare(store, body) else { throw Problem("operation refused") }
        try edit.apply(Command.parse(body))
        let receipt = StoredReceipt(op: key.id, revision: rev + 1, applied: 1, changedIDs: [1], lastID: 1, receipt: "Recorded")
        try store.commit(edit, op: (key.id, key.bodyHash, receipt))
        let personalWeek = try weekTests(store)
        try meetingTests(store)
        let other = Store(home: temp)
        var locked = false
        do { try other.start(seeds: []) } catch { locked = true }
        check(locked, "exclusive ownership lock")
        store.stop()
        let runtime = ProcessInfo.processInfo.environment["FOCUS_TEST_PG_BIN"].map { URL(fileURLWithPath: $0) }
        let again = Store(home: temp, tools: runtime ?? Store.postgresBin)
        defer { again.stop() }
        try again.start(seeds: [])
        guard case .duplicate(let cached) = try prepare(again, body),
              case .revisionConflict(let current) = try prepare(again, body, op: "fresh") else {
            throw Problem("retry or stale revision accepted")
        }
        do { _ = try prepare(again, body + "!"); fatalError("accepted changed operation") }
        catch let error as Problem where error.errorDescription == "op_conflict" {}
        var collision = Change(again.saved, at: Date(), source: "check")
        try collision.apply(.note(1, "must roll back"))
        do { try again.commit(collision, op: (key.id, key.bodyHash, receipt)); fatalError("overwrote receipt") }
        catch let error as Problem where error.errorDescription == "op_conflict" {}
        try check(try again.scopedHistory(1).count == 3 && cached == receipt && current == rev + 1,
                  "replay precedes revision check and duplicate receipt rolls back the event")
        check(again.week == personalWeek && again.saved.board == edit.saved.board && again.journal.count == 3,
              "PostgreSQL restart, UTF-8, personal week and bound SQL parameters")
        var bad = Change(again.saved, at: Date(), source: "check")
        try bad.apply(.note(1, "broken\0input"))
        var failed = false
        do { try again.commit(bad) } catch { failed = true }
        check(failed && again.saved.board == edit.saved.board && again.journal.count == 3, "failed transaction not published")
        let original = again.saved
        let ids = again.journal.map(\.id)
        let seeds = [Seed(title: "Do not reload", phase: .ready, note: "", snapshot: nil)]
        check(Command.requestsClear(" /CLEAR ") && rejected("/clear", original) && !Command.requestsClear("=/clear"),
              "reset requires separate confirmation")
        var many = Change(original, at: Date(), source: "test")
        for n in 1...5010 { many.emit(nil, "Event", String(n)) }
        try again.commit(many)
        let recent = again.journal.map(\.id)
        let audit = Process()
        audit.executableURL = ["/opt/homebrew", "/usr/local"].map {
            URL(fileURLWithPath: $0 + "/opt/postgresql@16/bin/psql")
        }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
        audit.arguments = ["-XAt", "-p", "56573", "-h", temp.path, "-d", "postgres", "-c", "SELECT count(*) FROM events"]
        try again.clearBoard()
        try check(try again.lookupReceipt(op: key.id, bodyHash: key.bodyHash) == nil &&
              again.week == nil && again.saved.board == Board(epoch: 1) && again.saved.previous == nil &&
              again.journal.isEmpty && again.canRestoreClear, "clear empties board, history and weekly data")
        var invalid = Change(again.saved, at: Date(), source: "test")
        try invalid.apply(.create("bad\0task", focus: true))
        do { try again.commit(invalid); fatalError("bad transaction committed") } catch {}
        check(again.canRestoreClear, "failed edit preserves clear undo")
        guard case .apply(let undo?) = try again.prepareWrite(method: "run", text: "/undo", op: "restore", expectedRev: nil)
        else { throw Problem("restore operation refused") }
        try again.restoreClear(op: undo)
        try check(try again.lookupReceipt(op: undo.id, bodyHash: undo.bodyHash) ==
                  StoredReceipt(op: undo.id, revision: again.saved.revision ?? 0, applied: 1, changedIDs: [], lastID: nil, receipt: "Restored"),
                  "undo clear records one applied operation at the restored revision")
        try check(try again.lookupReceipt(op: key.id, bodyHash: key.bodyHash) == receipt &&
              again.week == personalWeek && again.saved.board == original.board &&
              again.saved.previous == original.previous && again.journal.map(\.id) == recent && !again.canRestoreClear,
              "undo clear restores full state, weekly data and journal order")
        let pipe = Pipe()
        audit.standardOutput = pipe
        try audit.run()
        audit.waitUntilExit()
        check(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmed == String(ids.count + 5010),
              "restore includes events outside the in-memory limit")
        try again.clearBoard()
        var fresh = Change(again.saved, at: Date(), source: "test")
        try fresh.apply(.create("After reset", focus: true))
        try again.commit(fresh)
        check(again.saved.board.current?.id == 1 && !again.canRestoreClear, "first new task is 1 and expires clear undo")
        try again.clearBoard()
        again.stop()
        let clean = Store(home: temp)
        try clean.start(seeds: seeds)
        check(clean.saved.board == Board(epoch: 2) && clean.journal.isEmpty && !clean.canRestoreClear,
              "cleared state persists across restart without re-seeding")
        clean.stop()
    }
}
