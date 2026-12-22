import Foundation

struct MeetingInfo: Identifiable, Decodable {
    let id: UUID
    let members: [String]
    let topic: String?
    let count: Int
    let created: Double
}

// Switching the active list is separate from edits and cannot become an undo
// step inside either list.
enum MeetingCommand: Equatable {
    case start([String])
    case end
    static let defaults = ["Alex", "Sam"]

    static func parse(_ input: String) throws -> MeetingCommand? {
        let (word, rest) = Command.split(input.trimmed)
        switch Command.canonical(word) {
        case "/meet":
            let names = rest.isEmpty ? defaults : rest.split { $0.isWhitespace || $0 == "," }.map(String.init)
            return .start(try validate(names))
        case "/end":
            guard rest.isEmpty else { throw Problem(tr("Enter /end without arguments to end the meeting.")) }
            return .end
        default: return nil
        }
    }

    static func validate(_ names: [String]) throws -> [String] {
        let clean = names.map { $0.trimmed.precomposedStringWithCanonicalMapping }
        guard (2...3).contains(clean.count), clean.allSatisfy({ name in
            (1...20).contains(name.count) && name.first?.isLetter == true &&
            name.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) }
        }) else { throw Problem(tr("Enter 2–3 one-word names of up to 20 characters each.")) }
        guard Set(clean.map { $0.lowercased() }).count == clean.count else {
            throw Problem(tr("Use distinct names. Add a surname initial if needed."))
        }
        return clean
    }
}

extension Board {
    var isMeeting: Bool { members != nil }
    var participants: [String] { members ?? [] }

    func recipient(_ name: String) throws -> String? {
        guard let members else { throw Problem(tr("Start a meeting with /meet first.")) }
        let value = name.trimmed.lowercased()
        if value == "?" { return nil }
        if let exact = members.first(where: { $0.lowercased() == value }) { return exact }
        let matches = members.filter { Russian.matches($0, value) }
        guard !matches.isEmpty else { throw Problem(tr("Unknown participant. Use a listed name or ?.")) }
        return matches.count == 1 ? matches[0] : nil
    }

    func participant(_ name: String) throws -> String {
        guard let person = try recipient(name) else { throw Problem(tr("Specify a participant.")) }
        return person
    }

    var meetingSummary: String? { recap(notes: [:]) }
    func recap(notes: [Int: [String]]) -> String? {
        guard let members else { return nil }
        var lines = [tr("Meeting · ") + members.joined(separator: ", ")]
        if let current { lines.append(tr("Shared focus · #{0} {1}", current.id, current.title)) }
        let tasks = ordered
        for owner in (["?"] + members).map(Optional.some) + [nil] {
            let group = tasks.filter { ($0.needsOwner == true ? "?" : $0.owner) == owner }
            if owner == "?" && group.isEmpty { continue }
            if owner == nil && group.isEmpty { continue }
            lines.append("\n" + (owner == "?" ? tr("Confirm assignee") : owner ?? tr("Shared tasks")))
            if group.isEmpty { lines.append(tr("No assignments")) }
            for item in group {
                lines.append(tr("• #{0} {1} · {2}", item.id, item.title, item.phase.label))
                for note in notes[item.id] ?? (item.note.isEmpty ? [] : [item.note]) {
                    lines.append("  \(L10n.note(note.oneLine))")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
