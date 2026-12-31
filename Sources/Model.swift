import Foundation

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Phase: String, Codable, CaseIterable {
    case lost, focus, away, ready, waiting, queue, paused, deferred, done

    // Presentation order is independent of persisted phase names.
    fileprivate var order: Int {
        switch self {
        case .lost: return 0
        case .focus: return 1
        case .away: return 2
        case .ready: return 3
        case .waiting: return 4
        case .queue: return 5
        case .paused: return 6
        case .deferred: return 7
        case .done: return 8
        }
    }

    var label: String { tr(key) }
    var key: String {
        switch self {
        case .lost: return "Return"
        case .focus: return "In focus"
        case .away: return "Break"
        case .ready: return "Ready"
        case .waiting: return "Waiting"
        case .queue: return "Queued"
        case .paused: return "Pause"
        case .deferred: return "Deferred"
        case .done: return "Done"
        }
    }

    var icon: String {
        switch self {
        case .lost: return "arrow.uturn.backward.circle.fill"
        case .focus: return "scope"
        case .away: return "timer"
        case .ready: return "play.circle.fill"
        case .waiting: return "hourglass"
        case .queue: return "text.line.first.and.arrowtriangle.forward"
        case .paused: return "pause.fill"
        case .deferred: return "moon.fill"
        case .done: return "checkmark.circle"
        }
    }
}

struct SwitchHop: Codable, Equatable {
    let seq: Int
    let fromID: Int
    let toID: Int
    let at: Date
    let plan: String?
    let fallbackTitle: String?
}

struct Item: Identifiable, Codable, Equatable {
    let id: Int
    var title: String
    var phase: Phase
    var since: Date
    var note = ""
    var snapshot: String? = nil
    var left: Date? = nil
    var deadline: Date? = nil
    var switchedTo: String? = nil
    var switchedToID: Int? = nil
    var idleFrom: Date? = nil
    var acknowledged: Date? = nil
    var window: WindowLink? = nil
    var owner: String? = nil
    var needsOwner: Bool? = nil
    var weeklyKey: String? = nil
    var plan: String? = nil
    var fact: String? = nil
    var question: String? = nil
    var lesson: String? = nil
    var supersededNote: String? = nil
    var correctedAt: Date? = nil
    var hookBadge: String? = nil
    var hookUpdatedAt: Date? = nil
    var ownerLabel: String { needsOwner == true ? tr("Confirm") : owner ?? tr("Shared") }

    func supersedes(_ entry: Entry) -> Bool {
        guard entry.detail.hasPrefix("Agent report · "), entry.detail != note, entry.actionKey == "Note" else { return false }
        if let correctedAt { return entry.time <= correctedAt }
        return supersededNote != nil
    }
}

struct WindowLink: Codable, Hashable {
    let bundle: String
    let title: String
}

struct Seed: Codable {
    let title: String
    let phase: Phase
    let note: String
    let snapshot: String?
}

struct Board: Codable, Equatable {
    var items = [Item]()
    var nextID = 1
    var delay = 120
    var members: [String]? = nil
    var meetingID: UUID? = nil
    var switchTrail: [SwitchHop]? = nil
    var epoch: Int? = nil
    var current: Item? { items.first { $0.phase == .focus } }

    static func precedes(_ lhs: Item, _ rhs: Item) -> Bool {
        if lhs.phase != rhs.phase { return lhs.phase.order < rhs.phase.order }
        if lhs.since != rhs.since { return lhs.since > rhs.since }
        return lhs.id < rhs.id
    }

    var ordered: [Item] { items.sorted(by: Self.precedes) }
    var orderedOpen: [Item] { items.filter { $0.phase != .done }.sorted(by: Self.precedes) }

    // /back and the resume card must agree, including for boards predating the trail.
    var returnCandidates: [Item] {
        var open = Dictionary(uniqueKeysWithValues: items.lazy
            .filter { $0.phase != .done && $0.phase != .focus }.map { ($0.id, $0) })
        var candidates = (switchTrail ?? []).reversed().compactMap { open.removeValue(forKey: $0.fromID) }
        candidates += open.values.filter { $0.phase == .lost || $0.phase == .away }.sorted {
            let a = $0.left ?? $0.since, b = $1.left ?? $1.since
            return a == b ? $0.id > $1.id : a > b
        }
        return candidates
    }

    func validate() throws {
        if let members, try MeetingCommand.validate(members) != members { throw Problem(tr("Check the participant names.")) }
        guard (members == nil) == (meetingID == nil),
              items.allSatisfy({ item in item.owner.map { participants.contains($0) } ?? true }),
              items.filter({ $0.phase == .focus }).count <= 1,
              Set(items.map(\.id)).count == items.count,
              delay > 0, delay <= 3600,
              items.allSatisfy({ $0.id > 0 && $0.id < nextID && !$0.title.trimmed.isEmpty &&
                  (($0.phase == .away) == ($0.deadline != nil)) }) else {
            throw Problem(tr("Invalid panel state. No data changed."))
        }
    }
}

struct Entry: Identifiable, Codable {
    let id: UUID
    let batch: UUID
    let time: Date
    let item: Int?
    let title: String
    let action: String
    let detail: String
    let source: String
    let cancels: UUID?
    var message: HistoryMessage? = nil
    var owner: String? = nil
    var meetingID: UUID? = nil
    var seq: Int? = nil
}

struct UndoStep: Codable {
    let board: Board
    let batch: UUID
}

struct Saved: Codable {
    var board = Board()
    var previous: Board?
    var previousBatch: UUID?
    // 1.4 stored only the most recent step. Missing older steps are valid.
    var revision: Int?
    var older: [UndoStep]?
    var undoDepth: Int { (previous == nil ? 0 : 1) + (older?.count ?? 0) }

    mutating func checkpoint(_ id: UUID) {
        if previousBatch == id { return } // all commands of a batch share one snapshot
        if let previous, let previousBatch {
            older = Array(((older ?? []) + [UndoStep(board: previous, batch: previousBatch)]).suffix(9))
        }
        previous = board
        previousBatch = id
    }
}

enum Action: Hashable {
    case create(String, focus: Bool)
    case note(Int?, String)
    case back(Int?)
    case ask(Int?, String?)
    case correct(Int?, String)
    case lesson(Int?, String?)
    case delegate(String, String)
    case assign(Int?, String?)
    case join(String)
    case attributed(Int?, String, String)
    case set(Int?, Phase, String)
    case handoff(Int?, Phase, Int, String)
    case rename(Int?, String)
    case delay(Int)
    case link(Int, WindowLink?)
    case undo
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var oneLine: String { split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
}

func intervalLabel(_ seconds: TimeInterval) -> String {
    let s = Int(max(0, seconds))
    if s < 60 { return tr("{0}s", s) }
    if s < 3600 { return tr("{0} min", s / 60) }
    return tr("{0}h {1}m", s / 3600, s / 60 % 60)
}

// Each operation produces a new state and its events. Publish them only after COMMIT.
struct Change {
    var saved: Saved
    let now: Date
    let source: String
    var events = [Entry]()
    var work = [WorkAction]()
    private var batch = UUID()
    private var board: Board {
        get { saved.board }
        set { saved.board = newValue }
    }

    init(_ saved: Saved, at now: Date, source: String) {
        self.saved = saved
        self.now = now
        self.source = source
    }

    mutating func emit(_ item: Item?, _ action: String, _ detail: String = "", cancels: UUID? = nil, message: HistoryMessage? = nil) {
        events.append(Entry(id: UUID(), batch: batch, time: now, item: item?.id, title: item?.title ?? Brand.short,
                            action: action, detail: message?.render(.en) ?? detail, source: source, cancels: cancels,
                            message: message, owner: item?.owner, meetingID: board.meetingID))
    }

    mutating func queue(_ card: Weekly.Card) throws {
        guard !board.isMeeting, card.task == nil, card.match(board) == nil,
              card.status != .reference else { throw Weekly.invalid }
        let id = board.nextID
        try apply(.create(card.title, focus: false))
        board.items[board.items.count - 1].weeklyKey = card.id
        try apply(.note(id, "Plan · " + card.next))
    }

    mutating func initialize(_ seeds: [Seed]) throws {
        guard board.items.isEmpty && board.nextID == 1 else { throw Problem(tr("The panel already has tasks.")) }
        for s in seeds {
            guard ![.lost, .away].contains(s.phase) else { throw Problem(tr("Invalid status in import.")) }
            let item = Item(id: board.nextID, title: try title(s.title), phase: s.phase, since: now,
                            note: s.note, snapshot: s.snapshot)
            board.items.append(item)
            board.nextID += 1
            emit(item, s.snapshot.map { recordText("Snapshot · {0} · {1}", $0, s.phase.key) } ?? s.phase.key, s.note)
        }
        try board.validate()
    }

    mutating func tick(idle: TimeInterval) {
        for i in board.items.indices {
            var item = board.items[i]
            if item.phase == .away, let due = item.deadline, due <= now {
                item.phase = .lost
                item.since = due
                item.deadline = nil
                board.items[i] = item
                emit(item, "Lost focus", message: .lost(item.switchedTo, now.timeIntervalSince(item.left ?? due)))
            }
            if item.phase == .focus && item.idleFrom == nil {
                let silence = min(idle, now.timeIntervalSince(item.acknowledged ?? item.since))
                if silence >= Double(board.delay) {
                    item.idleFrom = now.addingTimeInterval(-silence)
                    board.items[i] = item
                    emit(item, "Break", message: .idle(silence))
                }
            }
        }
    }

    func index(_ requested: Int?) throws -> Int {
        guard let id = requested ?? board.current?.id else { throw Problem(tr("Choose a task or type ! title.")) }
        guard let i = board.items.firstIndex(where: { $0.id == id }) else { throw Problem(tr("Task #{0} does not exist.", id)) }
        return i
    }

    func title(_ raw: String) throws -> String {
        let value = raw.oneLine
        guard (1...180).contains(value.count) else { throw Problem(tr("Use 1–180 characters for the title.")) }
        return value
    }

    mutating func apply(_ action: Action) throws {
        let start = events.count
        if case .undo = action {
            guard var last = saved.previous, let id = saved.previousBatch else { throw Problem(tr("Nothing to undo.")) }
            last.nextID = max(last.nextID, board.nextID)
            var history = saved.older ?? []
            let next = history.popLast()
            saved = Saved(board: last, previous: next?.board, previousBatch: next?.batch, revision: saved.revision,
                          older: history.isEmpty ? nil : history)
            emit(nil, "Action undone", cancels: id)
            try board.validate()
            work.append(WorkAction(action, board: board, events: events[start...]))
            return
        }
        saved.checkpoint(batch)
        switch action {
        case let .create(raw, focus):
            let item = Item(id: board.nextID, title: try title(raw), phase: .ready, since: now)
            board.items.append(item)
            board.nextID += 1
            if focus { transition(board.items.count - 1, .focus) }
            else { emit(item, "New task") }
        case let .delegate(name, raw):
            let person = try board.recipient(name)
            let item = Item(id: board.nextID, title: try title(raw), phase: .ready, since: now,
                            owner: person, needsOwner: person == nil ? true : nil)
            board.items.append(item)
            board.nextID += 1
            emit(item, person.map { recordText("Assigned to {0}", $0) } ?? "Confirm assignee")
        case let .assign(id, name):
            guard board.isMeeting else { throw Problem(tr("Assign tasks during a meeting.")) }
            let i = try index(id)
            let old = board.items[i].owner
            let person = try name.flatMap { try board.recipient($0) }
            let pending = name != nil && person == nil
            guard person != old || pending != (board.items[i].needsOwner == true) else { throw Problem(tr("Already assigned to this person.")) }
            board.items[i].owner = person
            board.items[i].needsOwner = pending ? true : nil
            emit(board.items[i], person.map { "Assigned to " + $0 } ?? (pending ? "Confirm assignee" : "Shared task"),
                 message: old.map(HistoryMessage.owner))
        case let .join(name):
            guard let members = board.members, members.count == 2 else {
                throw Problem(tr("A third participant can join a meeting of two."))
            }
            board.members = try MeetingCommand.validate(members + [name])
            emit(nil, "New participant", name)
        case let .attributed(id, name, text):
            let person = try board.recipient(name) ?? "Confirm speaker"
            guard !text.trimmed.isEmpty else { throw Problem(tr("Add text to the note.")) }
            try append(try index(id), "\(person) · \(text.trimmed)")
        case let .note(id, text):
            try append(try index(id), text)
        case let .back(requested):
            guard let id = requested ?? board.returnCandidates.first?.id else {
                throw Problem(tr("No interrupted task to return to."))
            }
            let i = try index(id)
            guard board.items[i].phase != .done, board.items[i].phase != .focus else {
                throw Problem(tr("Choose an open task outside the current focus."))
            }
            if let cut = board.switchTrail?.lastIndex(where: { $0.fromID == id }) {
                board.switchTrail?.removeSubrange(cut...)
            } else if requested == nil {
                board.switchTrail?.removeAll()
            }
            transition(i, .focus, recordHop: false)
        case let .ask(id, raw), let .lesson(id, raw):
            let i = try index(id)
            let text = raw?.trimmed
            if let text, !(1...240).contains(text.count) { throw Problem(tr("Use 1–240 characters.")) }
            if case .ask = action {
                board.items[i].question = text
                emit(board.items[i], text == nil ? "Question cleared" : "Needs input", text ?? "")
            } else {
                board.items[i].lesson = text
                emit(board.items[i], text == nil ? "Rule cleared" : "Rule saved", text ?? "")
            }
        case let .correct(id, raw):
            let i = try index(id)
            let text = raw.trimmed
            guard (1...16000).contains(text.utf8.count) else { throw Problem(tr("The note is empty or exceeds 16 KB.")) }
            var item = board.items[i]
            item.correctedAt = now
            if item.note.hasPrefix("Agent report · ") { item.supersededNote = item.note }
            let verified = "Verified · " + text
            item.fact = verified
            item.note = verified
            if item.phase == .focus { item.idleFrom = nil; item.acknowledged = now }
            board.items[i] = item
            emit(item, "Corrected", verified)
        case let .set(id, phase, note):
            guard phase != .away else { throw Problem(tr("Breaks are detected automatically.")) }
            let i = try index(id)
            transition(i, phase)
            if !note.isEmpty { try append(i, note) }
        case let .handoff(from, phase, to, text):
            let current = try index(from)
            let next = try index(to)
            guard board.items[current].phase == .focus, current != next,
                  [.waiting, .paused, .queue, .deferred, .done, .ready].contains(phase) else {
                throw Problem(tr("Hand off from the current task to a different one."))
            }
            let name = board.items[next].title
            transition(current, phase, destination: name)
            transition(next, .focus)
            if !text.isEmpty { try append(next, text) }
        case let .rename(id, text):
            let i = try index(id)
            let old = board.items[i].title
            board.items[i].title = try title(text)
            emit(board.items[i], "Renamed", message: .renamed(old))
        case let .link(id, link):
            let i = try index(id)
            if let link {
                guard !link.title.trimmed.isEmpty, !link.bundle.isEmpty,
                      !board.items.contains(where: { $0.id != id && $0.window == link }) else {
                    throw Problem(tr("This window is linked already or has no title."))
                }
            }
            board.items[i].window = link
            emit(board.items[i], link == nil ? "Window unlinked" : "Window linked")
        case let .delay(value):
            guard (1...3600).contains(value) else { throw Problem(tr("Set a delay of 1–3600 seconds.")) }
            board.delay = value
            for i in board.items.indices where board.items[i].phase == .away {
                board.items[i].deadline = board.items[i].left?.addingTimeInterval(Double(value))
            }
            emit(nil, "Reminder changed", message: .delay(Double(value)))
        case .undo: break
        }
        try board.validate()
        work.append(WorkAction(action, board: board, events: events[start...]))
    }

    private mutating func append(_ i: Int, _ text: String) throws {
        let value = text.trimmed
        guard !value.isEmpty, value.utf8.count <= 16000 else { throw Problem(tr("The note is empty or exceeds 16 KB.")) }
        var item = board.items[i]
        item.note = value
        if value.hasPrefix("Plan · ") { item.plan = value }
        if value.hasPrefix("Verified · ") { item.fact = value }
        if item.phase == .focus { item.idleFrom = nil; item.acknowledged = now }
        board.items[i] = item
        emit(item, "Note", value)
    }

    private mutating func transition(_ i: Int, _ phase: Phase, destination: String? = nil, recordHop: Bool = true) {
        var target = board.items[i]
        if phase == .focus, let j = board.items.firstIndex(where: { $0.phase == .focus }), j != i {
            var old = board.items[j]
            let afterBreak = old.idleFrom != nil
            old.phase = afterBreak ? .lost : .away
            old.left = now
            old.deadline = afterBreak ? nil : now.addingTimeInterval(Double(board.delay))
            old.switchedTo = target.title
            old.switchedToID = target.id
            if recordHop {
                var trail = board.switchTrail ?? []
                trail.append(SwitchHop(seq: (trail.last?.seq ?? 0) + 1, fromID: old.id, toID: target.id,
                                       at: now, plan: old.plan, fallbackTitle: target.title))
                board.switchTrail = Array(trail.suffix(64))
            }
            let span = now.timeIntervalSince(old.since)
            old.since = now
            old.idleFrom = nil
            old.acknowledged = nil
            board.items[j] = old
            emit(old, afterBreak ? "Left after a break" : "Switched tasks", message: .focused(span,target.title))
        }
        var detail: HistoryMessage?
        if target.phase == .focus && phase != .focus {
            detail = .focused(now.timeIntervalSince(target.since), destination)
        } else if let previous = target.left {
            detail = .away(now.timeIntervalSince(previous), target.switchedTo)
        }
        let same = target.phase == phase
        if !same { target.since = now }
        target.phase = phase
        target.left = phase == .lost ? (target.left ?? now) : nil
        if phase != .lost { target.switchedTo = nil; target.switchedToID = nil }
        target.idleFrom = nil
        target.deadline = nil
        target.acknowledged = phase == .focus ? now : nil
        target.snapshot = nil
        board.items[i] = target
        emit(target, same && phase == .focus ? "Focus confirmed" : phase.key, message: detail)
    }
}
