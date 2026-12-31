import Foundation

// One operation per accepted command. A handoff produces several history
// entries but it moves the focus just once.
struct WorkAction {
    let item: Int?
    let focus: Int?
    let selected: Bool
    let returned: Bool
    let undo: Bool

    init(_ action: Action, board: Board, events: ArraySlice<Entry>) {
        item = events.last?.item
        focus = board.current.flatMap { $0.idleFrom == nil ? $0.id : nil }
        switch action {
        case .create(_, true), .set(_, .focus, _), .handoff, .back: selected = true
        default: selected = false
        }
        let destination = focus
        returned = selected && events.contains { event in
            guard event.item == destination, case .away = event.message else { return false }
            return true
        }
        if case .undo = action { undo = true } else { undo = false }
    }
}

struct TaskTime: Codable, Equatable {
    var seconds: TimeInterval = 0
    var skySeconds: TimeInterval = 0
    var switches = 0
    var returns = 0
    var commands = 0
    var skyCommands = 0

    mutating func add(_ other: Self) {
        seconds += other.seconds
        skySeconds += other.skySeconds
        switches += other.switches
        returns += other.returns
        commands += other.commands
        skyCommands += other.skyCommands
    }
}

struct FocusTotals: Codable, Equatable {
    var tasks = [Int: TaskTime]()
    var skyCommands = 0
    var panelCommands = 0
    var apiCommands = 0
    var skydiveActiveSeconds: TimeInterval? = nil
    var skydiveIdleSeconds: TimeInterval? = nil
    var skydiveActive: TimeInterval { skydiveActiveSeconds ?? 0 }
    var skydiveIdle: TimeInterval { skydiveIdleSeconds ?? 0 }
    var total: TaskTime {
        tasks.values.reduce(into: TaskTime()) { $0.add($1) }
    }

    mutating func add(_ other: Self) {
        skyCommands += other.skyCommands
        panelCommands += other.panelCommands
        apiCommands += other.apiCommands
        if let seconds = other.skydiveActiveSeconds { skydiveActiveSeconds = skydiveActive + seconds }
        if let seconds = other.skydiveIdleSeconds { skydiveIdleSeconds = skydiveIdle + seconds }
        for (id, task) in other.tasks { tasks[id, default: TaskTime()].add(task) }
    }
}

struct WorkSession: Identifiable, Codable, Equatable {
    var id = UUID()
    let start: Date
    var through: Date
    var totals = FocusTotals()

    init(start: Date) {
        self.start = start
        through = start
    }
}

// The in-progress interval lives in memory. Checkpoints project a copy, so
// reading statistics never advances the clock or rounds off partial seconds.
struct SessionClock {
    private var session: WorkSession
    private var focus: Int?
    private var lastFocus: Int?
    private var viaSky = false
    // A personal break can backdate the end to the last input. Keep just the
    // unconfirmed tail as ranges so a checkpoint never locks in those seconds.
    private var observations: [(start: Date, end: Date, idle: Bool)] = []
    private(set) var checkpoint: Date
    var id: UUID { session.id }
    var lastAction: Date { session.through }

    init(at date: Date, previous: Int?) {
        session = WorkSession(start: date)
        lastFocus = previous
        checkpoint = date
    }

    mutating func sample(from start: Date, to end: Date, idle: TimeInterval, skydive: SkydiveStatus = .off) {
        guard end > start else { return }
        if !observations.isEmpty, idle <= end.timeIntervalSince(start) {
            session.totals = observedTotals(through: start)
            observations.removeAll(keepingCapacity: true)
        }
        guard skydive == .working || skydive == .listening else { return }
        let silent = skydive == .listening && idle >= 30
        if let last = observations.last, last.end == start, last.idle == silent {
            observations[observations.count - 1].end = end
        } else {
            observations.append((start, end, silent))
        }
    }

    private func observedTotals(through date: Date) -> FocusTotals {
        var totals = session.totals
        for span in observations where span.start < date {
            let seconds = min(date, span.end).timeIntervalSince(span.start)
            if span.idle { totals.skydiveIdleSeconds = totals.skydiveIdle + seconds }
            else { totals.skydiveActiveSeconds = totals.skydiveActive + seconds }
        }
        return totals
    }

    func snapshot(at date: Date) -> WorkSession {
        var copy = session
        copy.through = max(copy.through, date)
        copy.totals = observedTotals(through: copy.through)
        if let focus {
            let delta = copy.through.timeIntervalSince(session.through)
            copy.totals.tasks[focus, default: TaskTime()].seconds += delta
            if viaSky { copy.totals.tasks[focus, default: TaskTime()].skySeconds += delta }
        }
        return copy
    }

    mutating func record(_ change: Change) {
        session = snapshot(at: change.now)
        observations.removeAll(keepingCapacity: true)
        checkpoint = session.through
        let sky = change.source == "Sky"
        for command in change.work {
            if sky { session.totals.skyCommands += 1 }
            else if change.source == "API" { session.totals.apiCommands += 1 }
            else { session.totals.panelCommands += 1 }
            if let id = command.item {
                session.totals.tasks[id, default: TaskTime()].commands += 1
                if sky { session.totals.tasks[id, default: TaskTime()].skyCommands += 1 }
            }
            if let next = command.focus {
                if command.selected, let lastFocus, next != lastFocus {
                    session.totals.tasks[next, default: TaskTime()].switches += 1
                }
                if command.returned { session.totals.tasks[next, default: TaskTime()].returns += 1 }
                lastFocus = next
            } else if command.undo { lastFocus = nil }
            if command.selected || command.undo || focus != command.focus {
                viaSky = sky && command.selected
            }
            focus = command.focus
        }
    }

    mutating func markCheckpoint(_ date: Date) { checkpoint = date }
}

struct SessionReport: Encodable {
    private(set) var sessions: [WorkSession]
    let liveID: UUID?
    let count: Int
    private(set) var totals: FocusTotals
    private(set) var summary: TaskTime
    // Closed records stay fixed until a new report is loaded. This is internal
    // to one list and never encoded on the wire or persisted as another total.
    private let closed: FocusTotals
    private enum CodingKeys: String, CodingKey { case sessions, liveID, count, totals, summary }

    init(_ records: [WorkSession], liveID: UUID?, limit: Int? = nil) {
        self.liveID = liveID
        count = records.count
        sessions = limit.map { Array(records.prefix(max(0, $0))) } ?? records
        let hasLive = liveID != nil && records.first?.id == liveID
        let history = records.dropFirst(hasLive ? 1 : 0).reduce(into: FocusTotals()) { $0.add($1.totals) }
        closed = history
        var all = history
        if hasLive { all.add(records[0].totals) }
        totals = all
        summary = all.total
    }

    func updating(_ live: WorkSession) -> Self {
        guard live.id == liveID, sessions.first?.id == live.id else { return self }
        var result = self
        result.sessions[0] = live
        result.totals = closed
        result.totals.add(live.totals)
        result.summary = result.totals.total
        return result
    }
}

struct SessionGroup: Identifiable {
    let id: String
    let date: Date
    var count = 0
    var totals = FocusTotals()
    mutating func add(_ record: WorkSession) {
        count += 1
        totals.add(record.totals)
    }
}
