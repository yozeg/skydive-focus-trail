import SwiftUI
import AppKit

enum TextTool: String, CaseIterable {
    case note, focusNote, plan, report, fact, ask, correct, lesson
    static let primary: [Self] = [.note, .focusNote, .plan, .report, .fact]
    static let more: [Self] = [.ask, .correct, .lesson]
    var glyph: String {
        switch self {
        case .note: return "plus.bubble"
        case .focusNote: return "text.badge.star"
        case .plan: return "list.bullet.clipboard"
        case .report: return "doc.text"
        case .fact: return "checkmark.seal"
        case .ask: return "questionmark.circle"
        case .correct: return "pencil.line"
        case .lesson: return "bookmark.fill"
        }
    }
    var label: String {
        switch self {
        case .note: return tr("Add note")
        case .focusNote: return tr("Focus and add a note")
        case .plan: return tr("Plan")
        case .report: return tr("Agent report")
        case .fact: return tr("Verified")
        case .ask: return tr("Needs input")
        case .correct: return tr("Correction")
        case .lesson: return tr("Rule")
        }
    }
    func prefix(_ id: Int) -> String {
        switch self {
        case .note: return "@\(id)"
        case .focusNote: return "#\(id)"
        case .plan, .report, .fact, .ask, .correct, .lesson: return "/\(rawValue) \(id)"
        }
    }
}

// Keep the selected target out of the editable text. Pasting over the field
// cannot erase a task number or turn a note into an executable command.
enum InputMode: Equatable {
    case create(Bool), write(Int, TextTool), rename(Int), delay
    case delegate(String), join, attributed(Int, String)
    var glyph: String {
        switch self {
        case let .create(focus): return focus ? "plus.circle.fill" : "plus"
        case let .write(_, tool): return tool.glyph
        case .rename: return "pencil"
        case .delegate: return "person.badge.plus"
        case .attributed: return "quote.bubble"
        case .join: return "person.3"
        case .delay: return "timer"
        }
    }
    var label: String {
        switch self {
        case let .create(focus): return focus ? tr("Create and focus") : tr("Add to list")
        case let .write(id, tool): return tr("#{0} · {1}", id, tool.label)
        case let .rename(id): return tr("#{0} · Rename", id)
        case let .delegate(person): return tr("Assign to {0}", person)
        case let .attributed(id, person): return tr("{0}’s note · #{1}", person, id)
        case .join: return tr("Third participant")
        case .delay: return tr("Reminder · 1–3600 seconds")
        }
    }
    var hint: String {
        switch self {
        case .delegate, .create, .rename: return tr("Task title")
        case .join: return tr("One-word name")
        case .attributed: return tr("What did they say?")
        case .write: return tr("Enter text")
        case .delay: return tr("Seconds")
        }
    }
    func action(_ text: String) throws -> Action {
        guard !text.trimmed.isEmpty else { throw Problem(tr("Enter some text.")) }
        let prefix: String
        switch self {
        case let .create(focus): prefix = focus ? "!" : "+"
        case let .write(id, tool): prefix = tool.prefix(id)
        case let .rename(id): prefix = "/rename \(id)"
        case let .delegate(name): return .delegate(name, text)
        case let .attributed(id, name): return .attributed(id, name, text)
        case .join: return .join(text)
        case .delay: prefix = "/delay"
        }
        return try Command.parse(prefix + " " + text)
    }
}

enum Dialog: Equatable {
    case clear
    case owner(Int)
    case handoff(from: Int, to: Int?)
}

extension Phase {
    static let manual: [Phase] = [.focus, .waiting, .paused, .done, .ready, .queue, .deferred, .lost]
    static let handoff: [Phase] = [.waiting, .paused, .done, .ready, .queue, .deferred]

    var toolIcon: String {
        switch self {
        case .focus: return "scope"
        case .waiting: return "hourglass"
        case .paused: return "pause.fill"
        case .done: return "checkmark.circle"
        case .ready: return "play.circle"
        case .queue: return "text.line.first.and.arrowtriangle.forward"
        case .deferred: return "moon"
        case .lost: return "flag"
        case .away: return "timer"
        }
    }
    var toolTitle: String {
        switch self {
        case .focus: return tr("Focus")
        case .waiting: return tr("Wait")
        case .paused: return tr("Pause")
        case .done: return tr("Finish")
        case .ready: return tr("Ready")
        case .queue: return tr("Add to queue")
        case .deferred: return tr("Defer")
        case .lost: return tr("Remind me to return")
        case .away: return label
        }
    }
}

struct TaskTools: View {
    @ObservedObject var app: Driver
    let item: Item

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Phase.manual, id: \.self) { phase in
                let active = item.phase == phase
                let label = active && phase == .focus ? tr("Confirm focus") : phase.toolTitle
                IconButton(phase.toolIcon, tr("{0} · #{1}", label, item.id),
                           color: active ? phase.color : .muted, size: 13.5,
                           id: "task.\(item.id).\(phase.rawValue)", selected: active, width: 23) {
                    app.setPhase(item, phase)
                }
            }
            Spacer(minLength: 1)
            Rectangle().fill(Color.panelText.opacity(0.16)).frame(width: 1, height: 15)
            Spacer(minLength: 1)
            ForEach(TextTool.primary, id: \.self) { tool in
                IconButton(tool.glyph, tr("{0} · #{1}", tool.label, item.id), color: tool == .note ? .panelText : .muted,
                           size: 13.5, id: "task.\(item.id).\(tool.rawValue)", width: 23) {
                    app.compose(.write(item.id, tool))
                }
            }
            Menu {
                ForEach(TextTool.more, id: \.self) { tool in
                    Button { app.compose(.write(item.id, tool)) } label: {
                        Label(tool.label + "  /" + tool.rawValue, systemImage: tool.glyph)
                    }
                }
                Divider()
                Button { app.draftTaskInSkydive(item) } label: {
                    Label(tr("Draft in Skydive"), systemImage: "paperplane")
                }
                if !app.board.isMeeting && item.window != nil {
                    Button { app.returnAndOpen(item) } label: {
                        Label(tr("Return & Open"), systemImage: "arrow.up.forward.app")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 14))
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .frame(width: 25, height: 27).accessibilityLabel(tr("More actions"))
                .accessibilityIdentifier("threadbar.task.\(item.id).more")
            Spacer(minLength: 1)
            Rectangle().fill(Color.panelText.opacity(0.16)).frame(width: 1, height: 15)
            Spacer(minLength: 1)
            IconButton("arrow.left.arrow.right", tr("Hand off focus · #{0}", item.id), color: .mintAccent, size: 13,
                       id: "task.\(item.id).handoff") { app.askHandoff(item) }
                .disabled(app.board.current == nil || app.board.items.count < 2)
        }.frame(maxWidth: .infinity)
    }
}

struct TaskMeta: View {
    @ObservedObject var app: Driver
    let item: Item
    var body: some View {
        HStack(spacing: 0) {
            IconButton("doc.on.clipboard", tr("Copy context for #{0}", item.id), size: 13, id: "task.\(item.id).context") {
                app.copyContext(task: item.id)
            }
            IconButton("pencil", tr("Rename · #{0}", item.id), size: 13, id: "task.\(item.id).rename") {
                app.compose(.rename(item.id), text: item.title)
            }
            IconButton("clock.arrow.circlepath", tr("Notes and history · #{0}", item.id), size: 13, id: "task.\(item.id).history") {
                app.navigate(.history(item.id))
            }
            if app.board.isMeeting {
                OwnerButton(app: app, item: item)
            } else {
                IconButton(item.window == nil ? "link" : "link.circle.fill",
                           (item.window == nil ? tr("Link active window") : tr("Unlink window")) + tr(" · #{0}", item.id),
                           color: item.window == nil ? .dim : .mintAccent, size: 13,
                           id: "task.\(item.id).link", selected: item.window != nil) { app.link(item) }
            }
        }
    }
}

struct Confirmation: View {
    @ObservedObject var app: Driver
    let dialog: Dialog
    @State private var note = ""

    var body: some View {
        ZStack {
            Color.black.opacity(0.64).contentShape(Rectangle()).onTapGesture { app.dismissDialog() }
            VStack(alignment: .leading, spacing: 12) {
                switch dialog {
                case let .owner(id):
                    HStack {
                        Label(tr("Assign to whom?"), systemImage: "person.2").font(.headline)
                        Spacer()
                        cancelButton
                    }
                    Text(tr("#{0} · {1}", id, title(id))).lineLimit(2)
                    let target = app.board.items.first { $0.id == id }
                    let current = target?.owner
                    ForEach(Array(app.board.participants.enumerated()), id: \.offset) { index, name in
                        NativeAction(glyph: current == name ? "checkmark.circle.fill" : "person.fill",
                                     label: name, id: "owner.\(index+1)", color: teamColor(index), size: 14) {
                            app.assign(id, to: name)
                        }.frame(maxWidth: .infinity).frame(height: 34)
                            .background(teamColor(index).opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
                            .disabled(current == name)
                    }
                    NativeAction(glyph: "questionmark.circle", label: tr("Confirm assignee"), id: "owner.unknown", color: .amber) {
                        app.assign(id, to: "?")
                    }.frame(maxWidth: .infinity).frame(height: 30).disabled(target?.needsOwner == true)
                    NativeAction(glyph: "person.2", label: tr("Shared task"), id: "owner.all") {
                        app.assign(id, to: nil)
                    }.frame(maxWidth: .infinity).frame(height: 30).disabled(current == nil && target?.needsOwner != true)
                case .clear:
                    Label(app.board.isMeeting ? tr("Clear this meeting?") : tr("Clear your personal list?"), systemImage: "trash")
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.coral)
                    Text(tr("Clear {0} tasks, archives, notes, history, session statistics, links and drafts in this list. IDs restart at #1 and reminders reset to 2 minutes.", app.board.items.count))
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    Text(app.board.isMeeting ? tr("Your personal list and other meetings stay intact.") : (app.weekly != nil ? tr("The weekly brief will also be cleared. Meetings stay intact.") : tr("Meetings stay intact."))).foregroundStyle(Color.mintAccent)
                    Text(tr("Undo is available until you change this list or quit."))
                        .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        cancelButton
                        Spacer()
                        NativeAction(glyph: "trash.fill", label: tr("Clear all"), id: "clear.confirm", color: .ink) {
                            app.confirmClear()
                        }.frame(width: 146, height: 34).background(Color.coral, in: RoundedRectangle(cornerRadius: 8))
                    }
                case let .handoff(from, to):
                    HStack {
                        Label(tr("Hand off focus"), systemImage: "arrow.left.arrow.right").font(.headline)
                        Spacer()
                        cancelButton
                    }
                    Text(tr("From #{0} · {1}", from, title(from))).fontWeight(.medium).lineLimit(1)
                    if let to {
                        Text(tr("To #{0} · {1}", to, title(to))).foregroundStyle(Color.mintAccent).lineLimit(1)
                        TextField(tr("Optional note for #{0}", to), text: $note)
                            .textFieldStyle(.roundedBorder).accessibilityIdentifier("threadbar.transfer.note")
                        Text(tr("What happens to #{0}?", from)).foregroundStyle(Color.muted)
                        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 7) {
                            ForEach(Phase.handoff, id: \.self) { phase in
                                NativeAction(glyph: phase.toolIcon, label: phase.toolTitle, id: "transfer.\(phase.rawValue)") {
                                    app.confirmHandoff(phase, note: note)
                                }.frame(maxWidth: .infinity).frame(height: 31)
                                    .background(Color.panelText.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                            }
                        }
                    } else {
                        Text(tr("Choose the next task")).foregroundStyle(Color.muted)
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(app.board.ordered.filter { $0.id != from }) { next in
                                    NativeAction(glyph: "scope", label: tr("#{0} · {1}", next.id, next.title), id: "transfer.to.\(next.id)") {
                                        app.askHandoff(next)
                                    }.frame(maxWidth: .infinity).frame(height: 33)
                                        .background(Color.panelText.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                                }
                            }
                        }.frame(height: min(225, app.height - 195))
                    }
                }
                if let warning = app.warning { Text(warning).font(.caption).foregroundStyle(Color.coral).lineLimit(2) }
            }.padding(17).frame(width: app.width - 38)
                .background(Color.ink, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.panelText.opacity(0.15)))
                .shadow(color: .black.opacity(0.25), radius: 15)
        }
    }

    var cancelButton: some View {
        NativeAction(glyph: "xmark", label: tr("Cancel"), id: "dialog.cancel") { app.dismissDialog() }
            .frame(width: 92, height: 32)
    }
    func title(_ id: Int) -> String { app.board.items.first { $0.id == id }?.title ?? "" }
}
