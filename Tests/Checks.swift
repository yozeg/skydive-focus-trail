import Foundation

func check(_ value: @autoclosure () -> Bool, _ name: String, line: Int = #line) {
    if !value() { fatalError("FAIL \(line) · \(name)") }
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
        var sample = Board()
        for (index, phase) in [Phase.queue, .focus, .done, .paused].enumerated() {
            sample.items.append(Item(id: index + 1, title: "Linked \(index)", phase: phase, since: Date()))
        }
        let labels = ["Unlinked", "Linked 3", "Linked 0", "Linked 2", "Changed", "Linked 1"]
        let examples = labels.enumerated().map { index, title -> Weekly.Card in
            var copy = card
            copy.id = "example-\(index)"
            copy.title = title
            return copy
        }
        var brief = Weekly(through: now - 10, coverage: "Test week", cards: examples)
        brief.activity = Weekly.Activity(checked: now, counts: [:], updates: [
            Weekly.Signal(key: "example-4", at: now, source: "Test", ref: "Sample", kind: .question)
        ], anchors: [:], issues: [])
        let ranked = brief.context(sample, now: now)
        let headings = ranked.components(separatedBy: "\n").filter { line in labels.contains { line.contains($0) } }
        check(headings.count == 5 && zip(headings, [5,1,2,4,0]).allSatisfy { $0.0.contains(labels[$0.1]) },
              "weekly ranks focus, stable matches, recent signals and suggestions without completed work")
        check(brief.context(sample, now: now + Weekly.span + 1).components(separatedBy: "\n")
            .allSatisfy { line in !labels.contains { line.contains($0) } }, "stale weekly matches and signals expire together")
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
        check(!week.due(at: now + 1799) && week.due(at: now + 1800), "thirty minute schedule")
        week.paused = true
        check(!week.due(at: now + 3600), "paused checks stay paused")
        try store.saveWeek(week)
        var late = week
        late.through -= 1; late.cards[0].at -= 1
        do { try store.saveWeek(late); fatalError("older snapshot overwrote review") } catch {}
        try store.importWeek(raw)
        check(store.week == week, "reimport preserves activity and pause")
        return week
    }

    static func meetingTests(_ store: Store, _ home: URL) throws {
        let personal = store.saved
        let history = store.journal.map(\.id)
        let parsed = try MeetingCommand.parse("/meet Alex, Sam")
        check(parsed == .start(["Alex", "Sam"]) && (try? MeetingCommand.parse("=/end")) == nil, "explicit meeting syntax")
        for input in ["/meet Sam", "/meet Sam sam", "/meet A B C D", "/meet a +b"] {
            check((try? MeetingCommand.parse(input)) == nil, "reject invalid participants")
        }
        let id = try store.startMeeting(["Alex","Sam"])
        check(store.saved.board.items.isEmpty && store.journal.isEmpty && store.saved.previous == nil, "isolated meeting board")
        check(store.week == nil, "personal brief hidden in meeting")
        do { try store.importWeek("{}"); fatalError("meeting write") } catch {}
        let epoch = Date()
        func edit(_ input: String) throws {
            var change = Change(store.saved, at: epoch, source: "one Mac")
            try change.apply(Command.parse(input))
            try store.commit(change)
        }
        try edit("! New topic")
        let focus = store.saved.board.current
        try edit("/to SAM Check design")
        try edit("/to Alex Compare deadline")
        check(store.saved.board.current == focus && store.saved.board.items[1].owner == "Sam" &&
              store.saved.board.items[2].owner == "Alex", "two owners, one unchanged focus")
        try edit("/by Sam Need two screens")
        check(store.saved.board.current?.note == "Sam · Need two screens", "explicit speaker note")
        try edit("/join Mia")
        try edit("/assign 2 Mia")
        check(store.saved.board.items[1].owner == "Mia" && store.saved.board.current?.id == 1, "third participant and reassignment")
        for input in ["/join Greg", "/to Mary Other", "/assign 2 Vic", "/by Maria Unknown", "/by Sam", "/assign 2", "/to Alex"] {
            check(rejected(input, store.saved), "reject unknown or ambiguous meeting edit")
        }
        try edit("/undo")
        check(store.saved.board.items[1].owner == "Sam", "undo owner only")
        try edit("/assign 2 -")
        check(store.saved.board.items[1].owner == nil, "return task to group")
        try edit("/assign 2 Mia")
        try edit("#3 Current")
        var time = Change(store.saved, at: epoch.addingTimeInterval(123), source:"timer")
        time.tick(idle: 0)
        try store.commit(time)
        check(store.saved.board.current?.id == 3 && store.saved.board.items[0].phase == .lost &&
              store.saved.board.items[1].phase == .ready, "shared attention timer, assignments do not expire")
        let saved = store.saved
        let events = store.journal.map(\.id)
        try store.clearBoard()
        check(store.saved.board.members == saved.board.members && store.saved.board.items.isEmpty, "clear retains only the active roster")
        try store.switchList(to: nil)
        check(store.saved.board == personal.board && store.journal.map(\.id) == history && !store.canRestoreClear, "personal board does not inherit meeting undo")
        let second = try store.startMeeting(["Alex","Maria","Lee"])
        try edit("! Another topic")
        do { try store.commit(time); fatalError("accepted stale meeting commit") } catch {}
        try store.switchList(to: nil)
        try store.switchList(to: id)
        try store.restoreClear()
        check(store.saved.board == saved.board && store.journal.map(\.id) == events, "restore in original meeting only")
        let recap = store.saved.board.meetingSummary ?? ""
        check(recap.contains("Mia\n• #2 Check design") && recap.contains("Sam · Need two screens") && !recap.contains("Another topic"), "recap by participant, no unrelated tasks")
        store.stop()
        try store.start(seeds: [])
        check(store.saved.board == saved.board && store.journal.map(\.id) == events, "restart stays on the shared list")
        try store.switchList(to: nil)
        let recents = try store.recentMeetings()
        check(recents.count == 2 && Set(recents.map(\.id)) == [id, second] && recents.first?.count == 3, "meeting picker and counts")
        check(store.saved.board == personal.board && store.journal.map(\.id) == history &&
              store.saved.previous == personal.previous && rejected("/to Sam Private",store.saved), "personal tasks, history and undo unchanged")
    }
    static func skyChecks() throws {
        let epoch = Date(timeIntervalSince1970: 10)
        var seed = Change(Saved(board: Board(members: ["Alex","Sam"], meetingID: UUID())), at: epoch, source: "check")
        try seed.apply(.create("Launch", focus: true))
        let before = seed.saved
        let commands = try SkyBatch("/to Sam Compare design\r\n/to Alex Check deadline\n\n/by Sam Yes\n/wait 1 >2 Call\n=text")
        var result = Change(before, at: epoch, source: "Sky")
        try result.apply(commands)
        let b = result.saved.board
        check(commands.lines.count == 5 && b.current?.id == 2 && b.items[0].note == "Sam · Yes" && b.items[1].owner == "Sam" && b.items[2].owner == "Alex", "Sky ordered multiline input, CRLF and team")
        check(Set(result.events.map(\.batch)).count == 1 && result.saved.previous == before.board, "single batch and snapshot")
        var undo = Change(result.saved, at: epoch, source: "Sky")
        try undo.apply(.undo)
        check(undo.saved.board.items == before.board.items && undo.saved.board.nextID == 4 && undo.events.first?.cancels == result.events.first?.batch, "single undo, identifiers never reused")
        let context = b.skyContext()
        check(context.contains("Focus #2") && context.contains("Sam · Compare") && context.contains("Alex · Check"), "active list context")
        check(!b.skyContext(task: 3).contains("Call") && !b.skyContext(task: 3).contains("Compare design"), "scoped context")
        let denied = ["/undo","/clear","/reset","/undo","/end","/meet","/sky","/help","/summary","/context","/by Tom no","plain text","@99 error","/delay 0"]
        for input in denied {
            var probe = Change(before, at: epoch, source: "Sky")
            do {
                try probe.apply(SkyBatch("! First\n\n"+input))
                fatalError("accepted \(input)")
            } catch {
                guard error.localizedDescription.contains("Line 3"), probe.events.isEmpty, probe.saved.board == before.board else {
                    throw Problem("partial batch · \(input)")
                }
            }
        }
        check((try? SkyBatch(String(repeating: "+ A\n", count: 51))) == nil &&
              (try? SkyBatch(String(repeating: "+ A\n", count: 50)))?.lines.count == 50 &&
              (try? SkyBatch("="+String(repeating:"É",count:25000))) == nil, "limits, forbidden actions, line errors and no partial changes")
        var hidden = Change(result.saved, at: epoch, source: "test")
        try hidden.apply(.set(3, .done, "archived entry"))
        check(!hidden.saved.board.skyContext().contains("archived entry"), "no archived notes in context")
    }
    static func releaseChecks() throws {
        let at = Date()
        var saved = Saved()
        func apply(_ input: String) throws {
            var change = Change(saved, at: at, source: "checks")
            if input == "/undo" { try change.apply(.undo) }
            else { try change.apply(SkyBatch(input)) }
            saved = change.saved
        }
        let legacy = Data(#"{"board":{"items":[],"nextID":1,"delay":120}}"#.utf8)
        saved = try JSONDecoder().decode(Saved.self, from: legacy)
        check(saved.undoDepth == 0 && saved.revision == nil, "old board decodes without migration")
        try apply("! Topic ;; + Task ;; /plan . Check ;; /fact 1 Exists ;; =Detail")
        check(saved.board.current?.plan == "Plan · Check" && saved.board.current?.fact == "Verified · Exists" &&
              saved.board.current?.note == "Detail" && saved.undoDepth == 1, "plan and fact pinned across later notes")
        let first = try SkyBatch("=text ;; #2")
        let explicit = try SkyBatch("#1 ;; =reply")
        check(first.lines.count == 1 && first.needsOriginalFocus && !explicit.needsOriginalFocus, "literal separator and focus binding")
        let mixed = "  /pause 1 ;; #2 🧑🏽‍💻\r\n=see ;; #3\n\n@2 text"
        let rows = SkyBatch.rows(mixed)
        let batch = try SkyBatch(mixed)
        check(rows.map(String.init) == ["  /pause 1", "#2 🧑🏽‍💻", "=see ;; #3", "", "@2 text"] &&
              batch.lines.map(\.number) == [1,2,3,5] && batch.lines[2].action == .note(nil, "see ;; #3"),
              "inline and multiline batches preserve ranges, literal notes and error positions")
        check(!SkyBatch.isInline("note ;; #3") && !SkyBatch.isInline("=note ;; #3") &&
              !SkyBatch.isInline("#1;;#2") && SkyBatch.isInline("  №1 ;; #2"), "explicit inline commands only")
        check(rejected("/wait 1 #2 error", saved), "reject missing transfer arrow")
        for arrow in ["→","->","»",">"] {
            let cmd = try Command.parse("/wait 1 " + arrow + "2 text")
            check(cmd == .handoff(1,.waiting,2,"text"),"arrow " + arrow)
        }
        var cache = RetryWindow()
        let key = RetryWindow.Key([.note(1, "yes")], on:saved.board, needsFocus:false)
        cache.record(key, success:.init(time:50,message:"ok",ids:[1],lastID:1,revision:1))
        check(cache.previous(key,at:57.999) != nil && cache.previous(key,at:58) == nil, "8s exact retry boundary")
        for i in 0..<12 { try apply("@1 Note \(i)") }
        check(saved.undoDepth == 10, "undo depth limited to 10")
        for _ in 0..<10 { try apply("/undo") }
        check(saved.undoDepth == 0 && rejected("/undo",saved) && saved.board.current?.note == "Note 1", "ten consecutive undos")
        // Regression fixtures for inflected names and command aliases in Russian.
        saved = Saved(board:Board(members:["Александр","Александра","Сергей"],meetingID:UUID()))
        try apply("! Встреча ;; /to Сергею Тест ;; /to Александре Неясно ;; /to ? Уточнить ;; /by Сергея Ответ")
        check(saved.board.items[1].owner == "Сергей" && saved.board.items[2].needsOwner == true &&
              saved.board.items[3].owner == nil && saved.board.current?.note == "Сергей · Ответ","cases and ambiguous owners")
        try apply("/assign 3 Александр ;; /assign 4 -")
        check(saved.board.items[2].owner == "Александр" && saved.board.items[3].ownerLabel == "Shared", "resolve or remove unknown")
        check(Command.requestsClear("/очистить") && Command.isUndo("/отмена") && Command.requestsGuide("/СПРАВКА"), "Russian aliases")
        let other = RetryWindow.Key(key.actions, on:saved.board, needsFocus:false)
        check(other != key, "retry keys scoped to list")
    }

    static func appearanceChecks() throws {
        let defaults = UserDefaults(suiteName: "test.threadbar.\(UUID().uuidString)")!
        check(Appearance.load(defaults) == Appearance() && L10n.language == .en, "English and graphite by default")
        let original = Appearance()
        let changed = try original.applying(";language es; theme ocean; accent #7dd3fc; size 110; width 460; radius 4; opacity 70; icons all; hints off; notes hide")
        try changed.save(defaults)
        let restored = Appearance.load(defaults)
        check(restored == changed && (try? original.applying(changed.command)) == changed, "appearance round trip")
        check(changed.language == .es && changed.width == 460 && changed.theme == .ocean && !changed.hints && changed.allIcons && !changed.showNotes, "style batch")
        var reset = original
        reset.language = .es
        check((try? changed.applying(";reset")) == reset, "reset only appearance")
        for theme in Appearance.Theme.allCases { try original.applying(";theme " + theme.rawValue).validate() }
        let invalid = [";size 111; width 722", ";bg #000000; text #010101", ";color #111111", ";notes yes",
                       ";width 500; /clear", ";lang xy", ";radius 31", ";opacity 34", ";text #fff", ";size 100\n! work"]
        check(invalid.allSatisfy { (try? changed.applying($0)) == nil } && Appearance.load(defaults) == changed, "reject invalid batches before saving")
        let literal = "Task {1} · 𐐷"
        let message = HistoryMessage.renamed(literal)
        for lang in Language.allCases {
            L10n.language = lang
            check(lang == .en || (L10n.catalogs[lang]?.count ?? 0) > 430, "catalog \(lang)")
            check(Instructions.rules.contains(";language " + lang.rawValue) && Instructions.rules.contains("[/Threadbar]") &&
                  Instructions.reference().contains("/wait 3 >7") && Instructions.reference().contains(";reset") &&
                  message.render(lang).contains(literal) && tr("{0}/{1}", literal, 7) == literal + "/7", "localized instructions preserve placeholders and user text")
        }
        L10n.language = .en
        check(Russian.history("В фокусе 2 мин → Заметка {1}", action:"Switched tasks") == "In focus 2 min → Заметка {1}" &&
              Russian.history("Было «task»", action:"Note") == nil, "legacy event labels preserve titles and notes")
        check(L10n.note("План · " + literal) == "Plan · " + literal, "legacy note prefix")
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
        try edit(10, "@1 Link to demo", source: "Panel")
        try edit(50, "#2 Check redirect")
        try edit(80, "/wait 2 >1 Add demo link")
        let live = try store.sessions(at: at(100))
        check(live.count == 1 && live.sessions.first?.id == live.liveID && live.summary.seconds == 100 &&
              live.totals.tasks[1]?.seconds == 70 && live.totals.tasks[2]?.seconds == 30,
              "focus split and handoff use the destination only once")
        check(live.summary.switches == 2 && live.summary.returns == 1 && live.totals.skyCommands == 4 &&
              live.totals.panelCommands == 1 && live.summary.skySeconds == 100, "commands, switches and return to interrupted focus")
        try store.sample(at: at(111), idle: 0)
        try store.endSession(at: at(120))
        let finished = try store.sessions(at: at(400))
        check(finished.liveID == nil && finished.summary.seconds == 120, "checkpoint and report do not extend a closed session")
        try edit(400, "#2", source: "API")
        try edit(450, "/pause 2 ;; #1 ;; /pause 1 ;; #2")
        try store.sample(at: at(475), idle: 0)
        try store.sample(at: at(1000), idle: 0)
        let all = try store.sessions(at: at(1200), limit: 1)
        check(all.count == 2 && all.sessions.count == 1 && all.liveID == nil && all.summary.seconds == 195 &&
              all.summary.skySeconds == 145 && all.totals.apiCommands == 1 && all.summary.switches == 5,
              "all sessions include intra-batch switches and exclude sleep and the gap between sessions")
        try edit(1300, "#1")
        var idle = Change(store.saved, at: at(1460), source: "Timer")
        idle.tick(idle: 125)
        try store.commit(idle)
        let paused = try store.sessions()
        check(paused.liveID == nil && paused.summary.seconds == 230, "personal break ends at last input")
        store.stop()
        try store.start(seeds: [])
        let old = try store.sessions()
        check(old.sessions == paused.sessions && old.liveID == nil, "relaunch never adds offline hours")
        _ = try store.startMeeting(["Alex", "Sam"])
        try edit(1600, "! Discuss release")
        try store.sample(at: at(1650), idle: 3600)
        try store.endSession(at: at(1700))
        let room = try store.sessions()
        check(room.count == 1 && room.summary.seconds == 100, "quiet meeting separated from personal sessions")
        try store.switchList(to: nil)
        try store.clearBoard()
        let empty = try store.sessions()
        check(empty.count == 0 && empty.summary.seconds == 0, "confirmed clear removes scoped statistics")
        try store.restoreClear()
        let restored = try store.sessions()
        check(restored.sessions == paused.sessions, "undo clear restores session history exactly")
        do { try edit(2000, "#1 ;; /wait 10000"); fatalError("invalid batch") } catch {}
        let unchanged = try store.sessions()
        check(unchanged.sessions == restored.sessions, "failed commands add no statistics")
    }

    static func performanceChecks() throws {
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        var b = Board()
        let phases: [Phase] = [.lost, .focus, .away, .ready, .waiting, .queue, .paused, .deferred, .done]
        for (offset, phase) in phases.reversed().enumerated() {
            b.items.append(Item(id:offset+1, title:"Task \(offset+1)", phase:phase, since:start))
        }
        check(b.ordered.map(\.phase) == phases && b.orderedOpen == b.ordered.filter { $0.phase != .done },
              "stable rank and open-only ordering")
        b.items.append(Item(id:10, title:"Task 4", phase:.ready, since:start.addingTimeInterval(1)))
        b.items.append(Item(id:11, title:"Task 4", phase:.ready, since:start))
        check(b.orderedOpen.filter { $0.phase == .ready }.map(\.id) == [10,6,11], "ties keep IDs and duplicate names")
        b.items[8].switchedTo = "Task 4"
        b.items[6].switchedTo = "Task 1"
        check(b.skyContext().contains("Switched to “Task 4”") && !b.skyContext().contains("Task 1\n") &&
              !b.skyContext().contains("Switched to “Task 1”") && !b.skyContext(task:9).contains("Task 4") &&
              b.skyContext(task:1).contains("Task 1"), "return titles stay in scope, archived task by ID only")
        var live = WorkSession(start:start)
        var archived = WorkSession(start:start.addingTimeInterval(-240))
        archived.totals.tasks[10] = TaskTime(seconds:30, skySeconds:2, commands:5)
        archived.totals.panelCommands = 5
        var report = SessionReport([live,archived], liveID:live.id)
        for tick in 1...60 {
            live.through = start.addingTimeInterval(Double(tick))
            live.totals.tasks[10] = TaskTime(seconds:Double(tick), skySeconds:Double(tick), switches:1, commands:1)
            live.totals.tasks[11] = TaskTime(seconds:3, commands:2)
            live.totals.skyCommands = 1
            report = report.updating(live)
            var expected = archived.totals
            expected.add(live.totals)
            guard report.totals == expected && report.summary == expected.total &&
                  report.sessions == [live,archived] else { throw Problem("Live session accumulated more than once") }
        }
        check(report.updating(archived).sessions == report.sessions, "foreign and repeated live samples leave history intact")
        let wire = try JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as! [String:Any]
        check(Set(wire.keys) == ["sessions","totals","count","liveID","summary"], "no private aggregation state in statistics API")
        let limited = SessionReport([live,archived], liveID:live.id, limit:0)
        check(limited.sessions.isEmpty && limited.count == 2 && limited.totals == report.totals &&
              limited.updating(live).sessions.isEmpty, "zero-row totals include all sessions")
    }

    static func dailyChecks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        let start = calendar.startOfDay(for: now)
        var board = Board()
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
              text.components(separatedBy: "\n").count == 3, "daily activity starts at local midnight")
        check(["Yesterday","Cancelled","Closed","Window","Old name","Future"].allSatisfy { !text.contains($0) },
              "daily context omits old titles, links, closed work, future and undone events")
        let many = (1...12).map { entry("Row \($0)") }
        let lines = board.today(many, at: now, calendar: calendar).components(separatedBy: "\n")
        check(lines.count == 9 && lines[1].contains("Row 12") && lines.last!.contains("Row 5"), "eight most recent events")
        check(board.handoff(task: 1, weekly: nil, journal: history) == board.skyContext(task: 1),
              "single-task handoff excludes daily activity")
        board.members = ["Alex","Sam"]
        board.meetingID = UUID()
        check(board.today(history, at: now, calendar: calendar).isEmpty, "no personal timeline in meetings")
    }

    static func exercise() throws {
        dailyChecks()
        try performanceChecks()
        try sessionChecks()
        try appearanceChecks()
        try releaseChecks()
        try skyChecks()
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
        try run("Check 2 options", 8)
        check(saved.board.current?.id == 1 && saved.board.current?.note == "Check 2 options", "capture preserves focus")
        try run("@2 text #1", 9)
        check(saved.board.current?.id == 1 && saved.board.items[1].note == "text #1", "targeted note does not switch")
        try run("#2 and a note", 10)
        check(saved.board.current?.note == "and a note" && saved.board.items[0].phase == .away, "switch and annotate in a single operation")
        tick(129)
        check(saved.board.ordered.first?.id == 2, "grace interval")
        tick(130)
        check(saved.board.ordered.first?.phase == .lost && saved.board.items[0].switchedTo == "Second", "lost item pinned with destination")
        try run("/wait 2", 135)
        try run("#1", 140)
        tick(280, 134)
        check(saved.board.current?.idleFrom != nil && saved.board.items[1].phase == .waiting, "silence alone never marks lost")
        try run("#2", 281)
        check(saved.board.items[0].phase == .lost, "switch after idle immediately flags old task")
        try run("/undo", 282)
        check(saved.board.current?.id == 1 && saved.board.items[1].phase == .waiting, "undo restores both sides")
        try run("Still here", 283)
        try run("#2", 284)
        check(saved.board.items[0].phase == .away, "new note confirms attention")
        try run("#1", 285)
        tick(500)
        check(saved.board.items[0].phase == .focus && saved.board.items[1].phase == .lost, "quick return cancels first deadline")
        for label in ["pause","queue","defer","done","ready","wait"] {
            try run("/\(label) 1", 505)
            tick(999, 200)
            check(saved.board.items[0].phase == Command.states[label], "\(label) never lost")
        }
        check(rejected("#77", saved) && rejected("/dne 2", saved) && rejected("/delay -1", saved) && rejected("!   ", saved), "reject invalid commands")
        check(["/help","/guide","/HELP"," /guide "].allSatisfy(Command.requestsGuide)
              && !Command.requestsGuide("=/help") && !Command.requestsGuide("/help 3"), "guide aliases only match explicit commands")
        try run("! Third", 1000)
        try run("/undo", 1001)
        try run("! Fourth", 1002)
        check(saved.board.current?.id == 4, "identifiers are never recycled")
        try run("=/done", 1004)
        check(saved.board.current?.note == "/done", "escaped literal text")
        try run("/wait 4 >2 Writing a reply", 1005)
        tick(1300)
        check(saved.board.current?.id == 2 && saved.board.items.last?.phase == .waiting && saved.board.current?.note == "Writing a reply", "single-step handoff, preserving intentional wait")
        check(rejected("/pause 1 >4", saved) && rejected("/pause >2", saved), "reject stale or circular handoff")
        try run("/undo", 1301)
        check(saved.board.current?.id == 4 && saved.board.items[1].phase == .lost, "handoff is one undo unit")
        try run("/report 2 Under review", 1302)
        check(saved.board.current?.id == 4 && saved.board.items[1].note == "Agent report · Under review", "agent note separated from verification")
        let temp = URL(fileURLWithPath: "/private/tmp/threadbar test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = Store(home: temp)
        defer { store.stop() }
        try store.start(seeds: [Seed(title: "First", phase: .focus, note: "", snapshot: nil)])
        var edit = Change(store.saved, at: Date(), source: "check")
        try edit.apply(Command.parse("#1 Sample '); DROP TABLE panel; -- 🪂\nline"))
        try store.commit(edit)
        let personalWeek = try weekTests(store)
        try meetingTests(store, temp)
        let other = Store(home: temp)
        var locked = false
        do { try other.start(seeds: []) } catch { locked = true }
        check(locked, "exclusive ownership")
        store.stop()
        // Reopen a real Homebrew 16 fixture with the packaged server on release builds.
        let runtime = ProcessInfo.processInfo.environment["FOCUS_TEST_PG_BIN"].map { URL(fileURLWithPath: $0) }
        let again = Store(home: temp, tools: runtime ?? Store.postgresBin)
        defer { again.stop() }
        try again.start(seeds: [])
        check(again.week == personalWeek, "personal week survives meetings and restart")
        check(again.saved.board == edit.saved.board && again.journal.count == 3, "PostgreSQL restart, UTF-8 and bound SQL parameters")
        var bad = Change(again.saved, at: Date(), source: "check")
        try bad.apply(.note(1, "broken\0input"))
        var failed = false
        do { try again.commit(bad) } catch { failed = true }
        check(failed && again.saved.board == edit.saved.board && again.journal.count == 3, "failed transaction not published")
        let original = again.saved
        let ids = again.journal.map(\.id)
        let seeds = [Seed(title: "Do not reload", phase: .ready, note: "", snapshot: nil)]
        check(Command.requestsClear(" /CLEAR ") && rejected("/clear", original) && !Command.requestsClear("=/clear"), "reset requires separate confirmation")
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
        check(again.week == nil, "clear removes weekly data")
        check(again.saved.board == Board() && again.saved.previous == nil && again.journal.isEmpty && again.canRestoreClear, "empty board, empty history, no stale undo")
        var invalid = Change(again.saved, at: Date(), source: "test")
        try invalid.apply(.create("bad\0task", focus: true))
        do { try again.commit(invalid); fatalError("bad transaction committed") } catch {}
        check(again.canRestoreClear, "failed edit preserves clear undo")
        try again.restoreClear()
        check(again.week == personalWeek, "undo restores weekly data")
        check(again.saved.board == original.board && again.saved.previous == original.previous &&
              again.journal.map(\.id) == recent && !again.canRestoreClear, "undo restores full state and journal order")
        let pipe = Pipe()
        audit.standardOutput = pipe
        try audit.run()
        audit.waitUntilExit()
        check(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmed == String(ids.count+5010),
              "restore includes events outside the in-memory limit")
        try again.clearBoard()
        var fresh = Change(again.saved, at: Date(), source: "test")
        try fresh.apply(.create("After reset", focus: true))
        try again.commit(fresh)
        check(again.saved.board.current?.id == 1 && !again.canRestoreClear, "first new task is 1 and expires the old undo")
        try again.clearBoard()
        again.stop()
        let clean = Store(home: temp)
        try clean.start(seeds: seeds)
        check(clean.saved.board == Board() && clean.journal.isEmpty && !clean.canRestoreClear, "cleared on restart, no initial import or recovery leaks")
        clean.stop()
    }
}
