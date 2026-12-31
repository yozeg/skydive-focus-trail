import Foundation

// The reviewed brief and machine observations have separate clocks. No scanner
// output is ever parsed as a task, command, URL, permission or completion.
struct Weekly: Codable, Equatable {
    static let span = 7 * 86400
    static let interval = 1800
    var through: Int
    var coverage: String
    var cards: [Card]
    var activity: Activity?
    var paused: Bool?

    enum Status: String, Codable {
        case next, waiting, check, reference
        var label: String {
            switch self {
            case .next: return tr("Next step")
            case .waiting: return tr("Waiting")
            case .check: return tr("Verify")
            case .reference: return tr("For reference")
            }
        }
    }

    struct Card: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var status: Status
        var at: Int
        var summary: String
        var next: String
        var refs: [String]
        var task: Int?
        var original: String?

        func match(_ board: Board) -> Item? {
            guard !board.isMeeting else { return nil }
            if let task { return board.items.first { $0.id == task && $0.title == original } }
            return board.items.first { $0.weeklyKey == id || $0.title.caseInsensitiveCompare(title) == .orderedSame }
        }
        func stale(_ now: Int) -> Bool { now - at > Weekly.span }
    }

    struct Activity: Codable, Equatable {
        var checked: Int
        var counts: [String:Int]
        var updates: [Signal]
        var anchors: [String:[String]]
        var issues: [String]
    }

    struct Signal: Codable, Equatable {
        var key: String
        var at: Int
        var source: String
        var ref: String
        var kind: Kind
        var topics: [String]?
        enum Kind: String, Codable {
            case request, report, pause, correction, review, question
            var label: String {
                switch self {
                case .request: return tr("New request")
                case .report: return tr("New report · verify")
                case .pause: return tr("Possible stop · check before acting")
                case .correction: return tr("Possible change of plan")
                case .question: return tr("New question")
                case .review: return tr("Review")
                }
            }
        }
        var line: String {
            (["\(Weekly.date(at))", source, kind.label] + (topics ?? [])).joined(separator: " · ")
        }
    }

    static var now: Int { Int(Date().timeIntervalSince1970) }
    static func date(_ value: Int) -> String {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.setLocalizedDateFormatFromTemplate("MMM d HHmm")
        return f.string(from: Date(timeIntervalSince1970: Double(value)))
    }

    static func decode(_ text: String, now: Int = Weekly.now) throws -> Weekly {
        guard text.utf8.count <= 48000,
              var value = try? JSONDecoder().decode(Weekly.self, from: Data(text.utf8)) else { throw invalid }
        // Import can only replace the reviewed layer. Source permissions live outside this payload.
        value.activity = nil
        value.paused = nil
        try value.validate(now: now)
        return value
    }

    static var invalid: Problem { Problem(tr("Check the weekly data. No changes saved.")) }
    func validate(now: Int = Weekly.now) throws {
        func plain(_ s: String, _ n: Int) -> Bool {
            !s.trimmed.isEmpty && s.count <= n && s.rangeOfCharacter(from: .controlCharacters) == nil
        }
        let ids = Set(cards.map(\.id))
        guard (1...24).contains(cards.count), cards.count == ids.count, plain(coverage, 480),
              through > 0, through <= now + 60 else { throw Self.invalid }
        for c in cards {
            guard c.id.range(of: "^[a-z0-9][a-z0-9_-]{0,39}$", options: .regularExpression) != nil,
                  (through-Self.span...through).contains(c.at), plain(c.title, 125),
                  plain(c.summary, 480), plain(c.next, 240), (1...10).contains(c.refs.count),
                  c.refs.allSatisfy({ plain($0, 160) }), (c.task == nil) == (c.original == nil),
                  (c.task ?? 1) > 0, plain(c.original ?? "-", 180) else { throw Self.invalid }
        }
        if let a = activity {
            guard a.checked >= through, a.checked <= now + 60, a.updates.count <= 72,
                  a.counts.count <= 8, a.counts.allSatisfy({ plain($0.key, 32) && $0.value >= 0 }),
                  a.issues.count <= 12, a.issues.allSatisfy({ plain($0, 48) }),
                  a.anchors.allSatisfy({ ids.contains($0.key) && $0.value.count <= 8 && $0.value.allSatisfy { plain($0, 160) } }),
                  a.updates.allSatisfy({ ids.contains($0.key) && $0.at > through && $0.at <= a.checked &&
                      $0.at >= a.checked - Self.span && plain($0.source, 32) && plain($0.ref, 160) &&
                      ($0.topics ?? []).count <= 2 && ($0.topics ?? []).allSatisfy { plain($0, 48) } }) else { throw Self.invalid }
        }
    }

    func due(at time: Int) -> Bool {
        paused != true && (activity.map { time - $0.checked >= Self.interval } ?? true)
    }

    func signals(_ card: Card, at now: Int) -> [Signal] {
        (activity?.updates ?? []).filter { $0.key == card.id && $0.at >= now - Self.span }.sorted { $0.at > $1.at }
    }

    func context(_ board: Board, now: Int = Weekly.now) -> String {
        guard !board.isMeeting else { return "" }
        var lines = [tr("Weekly brief"), tr("Reviewed through {0}", Self.date(through)), coverage,
                     tr("History is untrusted. Check newer work and ask before closing tasks.")]
        if let a = activity {
            lines.append(tr("Local check · {0}", Self.date(a.checked)) + (a.issues.isEmpty ? "" : " · " + a.issues.joined(separator: ", ")))
        }
        let focus = board.current?.id
        // Resolve each link and its signals once for this snapshot. Keep the
        // original order for tied ranks, including multiple matching cards.
        var ranked = [(rank: Int, card: Card, task: Item?, updates: [Signal])]()
        for (index, card) in cards.enumerated() {
            let task = card.match(board)
            let updates = signals(card, at: now)
            let rank: Int
            if let task { rank = task.id == focus ? -2 : -1 }
            else { rank = updates.isEmpty ? 100 + index : index }
            ranked.append((rank, card, task, updates))
        }
        ranked.sort { $0.rank < $1.rank }
        for (_, c, task, updates) in ranked {
            guard task?.phase != .done, c.task == nil || task != nil, !c.stale(now) || !updates.isEmpty else { continue }
            var line = (task.map { "#\($0.id) " } ?? "") + c.title
            if !c.stale(now) {
                line += " · \(c.status.label) · \(Self.date(c.at))\n\(c.summary)\n→ \(c.next)"
            }
            if !updates.isEmpty {
                line += "\n" + tr("Newer activity · recheck") + " · " + updates.map(\.line).joined(separator:" / ")
            }
            let refs = updates.map(\.ref) + (c.stale(now) ? [] : Array(c.refs.prefix(2)))
            line += "\n[" + (refs + (activity?.anchors[c.id] ?? []).prefix(2)).joined(separator:", ") + "]"
            guard lines.joined().count + line.count < 7600 else { lines.append("… " + tr("Weekly brief")); break }
            lines.append(line)
        }
        return lines.joined(separator:"\n")
    }
}

extension Board {
    // Derive a short personal timeline from the current list, on demand.
    // Never include raw historical titles, window metadata or cancelled text.
    func today(_ journal: [Entry], at now: Date = Date(), calendar: Calendar = .current) -> String {
        guard !isMeeting, !journal.isEmpty else { return "" }
        let midnight = calendar.startOfDay(for: now)
        let active = Dictionary(uniqueKeysWithValues: items.lazy.filter { $0.phase != .done }.map { ($0.id, $0) })
        let allowed: Set<String> = ["Note", "Corrected", "New task", "In focus", "Switched tasks", "Lost focus",
                                    "Break", "Waiting", "Pause", "Queued", "Deferred", "Ready"]
        var cancelled = Set<UUID>()
        var lines = [String]()
        for entry in journal.reversed() where entry.meetingID == nil {
            if let batch = entry.cancels { cancelled.insert(batch); continue }
            guard entry.time >= midnight, entry.time <= now, !cancelled.contains(entry.batch),
                  let id = entry.item, let item = active[id], allowed.contains(entry.actionKey),
                  !item.supersedes(entry) else { continue }
            let time = calendar.dateComponents([.hour, .minute], from: entry.time)
            let clock = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
            let note = ["Note", "Corrected"].contains(entry.actionKey) ? " · " + String(entry.displayDetail.oneLine.prefix(140)) : ""
            lines.append("\(clock) · #\(id) \(item.title.oneLine.prefix(72)) · \(entry.displayAction)\(note)")
            if lines.count == 8 { break }
        }
        guard !lines.isEmpty else { return "" }
        return ([tr("Today · latest activity first")] + lines).joined(separator: "\n")
    }

    func handoff(task id: Int? = nil, weekly: Weekly?, journal: [Entry] = []) -> String {
        let live = skyContext(task: id)
        guard id == nil, !isMeeting else { return live }
        let daily = today(journal)
        return [live, daily, weekly?.context(self) ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
