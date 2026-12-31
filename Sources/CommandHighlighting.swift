import AppKit
import SwiftUI

// An editing hint, never a validation result. Only submission applies actions.
enum CommandInk {
    case focus, pause, wait, pending, done, attention, note, plan, people, tool

    private func hex(light: Bool) -> String {
        switch self {
        case .focus:     return light ? "#006448" : "#68E6AD"
        case .pause:     return light ? "#914900" : "#FFB35C"
        case .wait:      return light ? "#12559A" : "#85C4FF"
        case .pending:   return light ? "#705B00" : "#F0D67E"
        case .done:      return light ? "#00636F" : "#69DBE4"
        case .attention: return light ? "#AE283D" : "#FF8686"
        case .note:      return light ? "#6541A0" : "#CBB6FF"
        case .plan:      return light ? "#364CB0" : "#A3B6FF"
        case .people:    return light ? "#913A74" : "#FFACDC"
        case .tool:      return light ? "#42556A" : "#BACBE0"
        }
    }

    var color: Color {
        let style = Palette.style
        let value = hex(light: style.light)
        // On custom backgrounds prefer legible text to a low-contrast hue.
        return style.contrast(value) >= 4.5 ? Color(rgb: value) : .panelText
    }

    private static func phase(_ phase: Phase) -> Self {
        switch phase {
        case .focus: return .focus
        case .paused: return .pause
        case .waiting: return .wait
        case .queue, .deferred, .ready: return .pending
        case .done: return .done
        case .lost, .away: return .attention
        }
    }

    private static func ink(for input: String, action: Action?) -> Self? {
        if input.hasPrefix(";") { return .tool }
        let verb = input.hasPrefix("/") ? Command.canonical(String(input.prefix { !$0.isWhitespace })) : ""
        switch verb {
        case "/clear", "/reset": return .attention
        case "/meet", "/end", "/summary": return .people
        case "/sky", "/help", "/guide", "/context", "/resume", "/stats": return .tool
        default: break
        }
        switch action {
        case .set(_, let target, _), .handoff(_, let target, _, _): return phase(target)
        case .create(_, let focus): return focus ? .focus : .pending
        case .back: return .focus
        case .ask: return .wait
        case .correct: return .done
        case .lesson: return .plan
        case .note:
            switch verb {
            case "/plan": return .plan
            case "/fact": return .done
            default: return .note
            }
        case .attributed: return .note
        case .delegate, .assign, .join: return .people
        case .rename, .undo, .link, .delay: return .tool
        case nil: return nil
        }
    }

    typealias Span = (range: NSRange, ink: CommandInk)

    static func spans(in text: String) -> [Span] {
        guard !text.isEmpty, text.utf8.count <= SkyBatch.byteLimit else { return [] }
        var result = [Span]()
        var commands = 0
        for row in SkyBatch.rows(text) {
            guard commands < SkyBatch.commandLimit else { break }
            let input = String(row).trimmed
            guard let prefix = input.first, "#№@!=+/;".contains(prefix) else { continue }
            commands += 1
            let action = try? Command.parse(input)
            guard let ink = ink(for: input, action: action) else { continue }
            // An arrow in a note is ordinary text. Only a parsed handoff
            // changes the destination task, including the note that follows.
            if case .handoff = action,
               let arrow = Command.handoffArrows.compactMap({ row.range(of: $0)?.lowerBound }).min() {
                result.append((NSRange(row.startIndex..<arrow, in: text), ink))
                result.append((NSRange(arrow..<row.endIndex, in: text), .focus))
            } else {
                result.append((NSRange(row.startIndex..<row.endIndex, in: text), ink))
            }
        }
        return result
    }
}

// Layout-only attributes keep the editor plain. They never enter the draft,
// clipboard or undo stack, and don't replace the selection or marked text.
final class CommandHighlighter {
    private weak var editor: NSTextView?
    private var previous: String?
    private var style: Appearance?

    func clear() {
        if let editor, let layout = editor.layoutManager, let storage = editor.textStorage {
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: storage.length))
        }
        editor = nil
        previous = nil
    }

    func update(_ view: NSTextView, edited: Bool = false) {
        guard !view.hasMarkedText() else { previous = nil; return }
        let text = view.string
        guard edited || editor !== view || previous != text || style != Palette.style else { return }
        clear()
        editor = view
        previous = text
        style = Palette.style
        for (range, ink) in CommandInk.spans(in: text) {
            view.layoutManager?.addTemporaryAttribute(.foregroundColor, value: NSColor(ink.color), forCharacterRange: range)
        }
    }
}
