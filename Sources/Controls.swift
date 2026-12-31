import AppKit
import SwiftUI

// AppKit and SwiftUI use the same palette. Only the main application thread
// changes it, together with Driver.appearance so existing views redraw.
enum Palette {
    static var style = Appearance()
}

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255)/255, green: Double(hex >> 8 & 255)/255, blue: Double(hex & 255)/255)
    }
    init(rgb: String) { self.init(hex: Int(rgb.dropFirst(), radix:16) ?? 0) }
    static var ink: Color { Color(rgb:Palette.style.background) }
    static var panelText: Color { Color(rgb:Palette.style.text) }
    static var muted: Color { panelText.opacity(0.73) }
    static var dim: Color { panelText.opacity(0.60) }
    static var mintAccent: Color { Color(rgb:Palette.style.accent) }
    static var coral: Color { Color(rgb:Palette.style.alert) }
    static var amber: Color { Color(hex:Palette.style.light ? 0x915300 : 0xffb96a) }
    static var line: Color { panelText.opacity(0.11) }
    static var card: Color { panelText.opacity(0.052) }
    static var focusFill: Color { mintAccent.opacity(0.10) }

}

extension Phase {
    var color: Color {
        switch self {
        case .lost: return .coral
        case .focus: return .mintAccent
        case .ready: return .amber
        case .away: return Color(hex:Palette.style.light ? 0x674394 : 0xc9bfff)
        case .paused, .deferred, .done: return .muted
        default: return Color.muted
        }
    }
}

struct ThreadMark: View {
    var body: some View {
        Canvas { context, size in
            let s = size.width / 24
            context.scaleBy(x: s, y: s)
            var outline = Path()
            outline.move(to: CGPoint(x: 4,y: 19))
            outline.addCurve(to: CGPoint(x: 11,y: 12), control1: CGPoint(x: 4,y: 15), control2: CGPoint(x: 6,y: 12))
            outline.addLine(to: CGPoint(x: 14,y: 12))
            outline.addCurve(to: CGPoint(x: 20,y: 5), control1: CGPoint(x: 18,y: 12), control2: CGPoint(x: 20,y: 9))
            outline.addLine(to: CGPoint(x: 12,y: 5))
            outline.addCurve(to: CGPoint(x: 4,y: 13), control1: CGPoint(x: 7,y: 5), control2: CGPoint(x: 4,y: 8))
            context.stroke(outline, with: .color(.mintAccent), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: 13, y: 15.5, width: 5.5, height: 5.5)), with: .color(.mintAccent))
        }.frame(width: 23, height: 23)
    }
}

// Back each action with a native AXButton, including in an inactive floating
// panel. Its AX identifier follows the task across reordering and status changes.
struct NativeAction: NSViewRepresentable {
    let glyph: String
    let label: String
    let id: String
    var color: Color = .panelText
    var size: CGFloat = 13
    var showsTitle = true
    let run: () -> Void

    final class Control: NSButton {
        var invoke: (() -> Void)?
        var symbol = ""
        var pointSize: CGFloat = 0
        var tint: Color?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        @objc func clicked() { if isEnabled { invoke?() } }
        override func accessibilityPerformPress() -> Bool {
            guard isEnabled, window?.isVisible == true, !isHiddenOrHasHiddenAncestor, invoke != nil else { return false }
            clicked()
            return true
        }
    }
    func makeNSView(context: Context) -> Control {
        let control = Control()
        control.setButtonType(.momentaryChange)
        control.isBordered = false
        control.title = ""
        control.focusRingType = .none
        control.refusesFirstResponder = true
        control.imagePosition = glyph.isEmpty ? .noImage : (showsTitle ? .imageLeading : .imageOnly)
        control.imageHugsTitle = true
        control.lineBreakMode = .byTruncatingTail
        control.cell?.truncatesLastVisibleLine = true
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.target = control
        control.action = #selector(Control.clicked)
        return control
    }
    func updateNSView(_ control: Control, context: Context) {
        control.invoke = run
        control.isTransparent = !showsTitle && glyph.isEmpty
        control.isEnabled = context.environment.isEnabled
        let sizeChanged = control.pointSize != size
        control.pointSize = size
        let glyphChanged = control.symbol != glyph
        if glyphChanged || (sizeChanged && !glyph.isEmpty) {
            control.symbol = glyph
            control.image = glyph.isEmpty ? nil : NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
        }
        control.imagePosition = glyph.isEmpty ? .noImage : (showsTitle ? .imageLeading : .imageOnly)
        if control.toolTip != label || control.tint != color || sizeChanged || glyphChanged {
            control.tint = color
            control.toolTip = label
            control.setAccessibilityLabel(label)
            control.contentTintColor = NSColor(color)
            if showsTitle {
                control.attributedTitle = NSAttributedString(string: (glyph.isEmpty ? "" : " ") + label, attributes: [
                    .foregroundColor: NSColor(color), .font: NSFont.systemFont(ofSize: size, weight: .medium)
                ])
            }
        }
        control.setAccessibilityIdentifier("threadbar." + id)
    }
    static func dismantleNSView(_ control: Control, coordinator: ()) { control.invoke = nil }
}

struct IconButton: View {
    let glyph: String
    let title: String
    var color: Color = .muted
    var size: CGFloat = 14
    var action: () -> Void
    var id: String
    var selected: Bool
    var width: CGFloat
    @State private var hover = false
    init(_ glyph: String, _ title: String, color: Color = .muted, size: CGFloat = 14, id: String = "", selected: Bool = false, width: CGFloat = 25, action: @escaping () -> Void) {
        self.glyph = glyph; self.title = title; self.color = color; self.size = size; self.action = action
        self.id = id; self.selected = selected
        self.width = width
    }
    var body: some View {
        NativeAction(glyph: glyph, label: title, id: id.isEmpty ? glyph : id,
                     color: hover ? .panelText : color, size: size, showsTitle: false, run: action)
            .frame(width: width, height: 27)
            .background(hover ? Color.panelText.opacity(0.15) : (selected ? color.opacity(0.15) : .clear), in: RoundedRectangle(cornerRadius: 6))
            .onHover { hover = $0 }
    }
}

struct DragArea: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> NSView { Handle() }
    func updateNSView(_ nsView: NSView, context: Context) { }
}

struct QuickField: NSViewRepresentable {
    @ObservedObject var app: Driver
    class Input: NSTextField {
        let highlighter = CommandHighlighter()
        var acceptsCommands = true

        func refreshColors(edited: Bool = false) {
            if acceptsCommands, let editor = currentEditor() as? NSTextView {
                highlighter.update(editor, edited: edited)
            } else {
                highlighter.clear()
            }
        }

        override func becomeFirstResponder() -> Bool {
            let active = super.becomeFirstResponder()
            if active { refreshColors(edited: true) }
            return active
        }

        override var needsPanelToBecomeKey: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    class Coordinator: NSObject, NSTextFieldDelegate {
        let app: Driver
        init(_ app: Driver) { self.app = app }
        @objc func entered(_ sender: NSTextField) {
            guard !sender.stringValue.trimmed.isEmpty else { return }
            app.draftChanged(sender.stringValue)
            app.submit()
        }
        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? Input else { return }
            field.refreshColors(edited: true)
            app.draftChanged(field.stringValue)
        }
        func controlTextDidEndEditing(_ obj: Notification) {
            // AppKit lends this field editor to other controls in the window.
            (obj.object as? Input)?.highlighter.clear()
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if command == #selector(NSResponder.insertNewline(_:)) {
                app.draftChanged(textView.string)
                if !app.draft.trimmed.isEmpty { app.submit() }
                return true
            }
            if command == #selector(NSResponder.cancelOperation(_:)) { app.escape(); return true }
            return false
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(app) }
    func makeNSView(context: Context) -> Input {
        let f = Input()
        f.stringValue = app.draft
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.usesSingleLineMode = true
        f.cell?.isScrollable = true
        f.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        f.textColor = NSColor(Color.panelText)
        f.delegate = context.coordinator
        f.target = context.coordinator
        f.action = #selector(Coordinator.entered(_:))
        f.setAccessibilityIdentifier("threadbar.input")
        f.setAccessibilityLabel(tr("Threadbar. Note or command"))
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        app.field = f
        return f
    }
    func updateNSView(_ f: Input, context: Context) {
        f.isEnabled = context.environment.isEnabled
        if f.textColor != NSColor(Color.panelText) { f.textColor = NSColor(Color.panelText) }
        f.setAccessibilityLabel(app.inputMode?.label ?? tr("Threadbar. Note or command"))
        f.placeholderAttributedString = NSAttributedString(string: app.inputMode?.hint ?? (app.board.current == nil ? tr("Start a new task…") : tr("Note or command…")),
                                                          attributes: [.foregroundColor: NSColor(Color.muted)])
        if f.stringValue != app.draft, (f.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            f.stringValue = app.draft
        }
        f.acceptsCommands = app.inputMode == nil
        f.refreshColors()
    }
}

struct TaskBadges: View {
    @ObservedObject var app: Driver
    let item: Item
    var canClear = false

    var body: some View {
        let hook = app.board.isMeeting ? nil : item.hookBadge
        if item.question != nil || hook != nil {
            HStack(spacing: 5) {
                if let question = item.question {
                    Label(tr("Needs input"), systemImage: "questionmark.circle.fill")
                        .fontWeight(.semibold).foregroundStyle(Color.amber)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.amber.opacity(0.11), in: Capsule()).layoutPriority(1)
                    if !app.hideNotes { Text(verbatim: question.oneLine).foregroundStyle(Color.amber) }
                    if canClear {
                        IconButton("xmark.circle", tr("Clear question"), color: .amber, size: 12,
                                   id: "task.\(item.id).clearQuestion", width: 19) { app.act(.ask(item.id, nil)) }
                    }
                }
                Spacer(minLength: 0)
                if let hook {
                    Label(tr(hook), systemImage: "terminal").foregroundStyle(Color.muted).layoutPriority(1)
                }
            }.font(.system(size: 11.5)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

struct TaskRule: View {
    let lesson: String
    var body: some View {
        Label(tr("  Rule · {0}", lesson.oneLine).trimmed, systemImage: "bookmark.fill")
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
    }
}

struct TaskRow: View {
    @ObservedObject var app: Driver
    let item: Item
    @State private var hover = false
    var daysWaiting: Int { item.phase == .waiting ? max(0, Int(app.now.timeIntervalSince(item.since) / 86400)) : 0 }
    var labelColor: Color { daysWaiting > 0 ? Color.amber : item.phase.color }
    var label: String {
        if daysWaiting > 0 { return tr("Waiting {0}d", daysWaiting) }
        if let due = item.deadline {
            let s = max(0, Int(ceil(due.timeIntervalSince(app.now))))
            return String(format: "%d:%02d", s/60, s%60)
        }
        return item.phase.label
    }
    var body: some View {
        VStack(spacing: 1) {
            if app.board.isMeeting {
                Button {
                    if item.phase == .done { app.navigate(.history(item.id)) }
                    else { app.setPhase(item, .focus) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("\(item.id)").font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.muted).frame(minWidth: 17, alignment: .trailing)
                        Text(item.title).font(.system(size: 14, weight: .semibold))
                            .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }.padding(.top, 4).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("threadbar.task.\(item.id).title")
                    .accessibilityLabel(tr("#{0} · {1} · {2}", item.id, item.title, item.ownerLabel)).help(item.title)
                HStack(spacing: 5) {
                    Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(labelColor)
                    Spacer()
                    TaskMeta(app: app, item: item)
                }.padding(.leading, 5)
            } else {
                HStack(spacing: 4) {
                    Button {
                        if item.phase == .done { app.navigate(.history(item.id)) }
                        else { app.setPhase(item, .focus) }
                    } label: {
                        HStack(spacing: 7) {
                            Text("\(item.id)").font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.dim).frame(minWidth: 17, alignment: .trailing)
                            Text(item.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.panelText)
                                .lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 0)
                            Text(label).font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                                .fixedSize().foregroundStyle(labelColor)
                        }.frame(height: 27).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(tr("Task {0} · {1} · {2}", item.id, item.title, item.phase.label))
                        .accessibilityIdentifier("threadbar.task.\(item.id).title")
                        .help(app.hideNotes ? item.title : item.title + "\n" + L10n.note(item.note) + "\n" + (item.snapshot.map { tr("Snapshot · {0}", $0) } ?? tr("#{0}", item.id)))
                    TaskMeta(app: app, item: item)
                }
            }
            TaskBadges(app: app, item: item)
            if hover || app.showTools {
                TaskTools(app: app, item: item).frame(height: 27)
            } else {
                HStack(spacing: 4) {
                    Text(app.hideNotes || item.note.isEmpty ? tr("Hover for actions") : L10n.note(item.note.oneLine))
                        .font(.system(size: 11.5)).foregroundStyle(Color.muted).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "ellipsis").foregroundStyle(Color.dim)
                }.padding(.horizontal, 6).frame(height: 27)
            }
        }.padding(.horizontal, 7).padding(.vertical, 5)
            .background(hover ? Color.panelText.opacity(0.065) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .bottom) { Rectangle().fill(Color.line).frame(height: 1).padding(.horizontal, 6) }
            .onHover { hover = $0 }
    }
}

// SwiftUI static Text can disappear from AX in an inactive borderless panel.
// Keep the complete value even if the visible label is truncated.
struct StatusLabel: NSViewRepresentable {
    let value: String
    let id: String
    let color: Color
    var bold = false
    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(labelWithString: "")
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        field.stringValue = value
        field.setAccessibilityIdentifier("threadbar." + id)
        field.setAccessibilityLabel(value)
        field.textColor = NSColor(color)
        field.font = .systemFont(ofSize: 11.5, weight: bold ? .semibold : .regular)
    }
}
