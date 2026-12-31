import AppKit
import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var dismissInput: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { dismissInput?() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let key = event.charactersIgnoringModifiers?.lowercased(),
           let editor = firstResponder as? NSTextView {
            if [36, 76].contains(event.keyCode), let sky = editor as? SkyEditor {
                if !event.isARepeat, !sky.hasMarkedText() { sky.driver?.submit(yield: true) }
                return true
            }
            switch key {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "v": editor.pasteAsPlainText(nil)
            case "x": editor.cut(nil)
            case "z": editor.undoManager?.undo()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

// A real multiline editor keeps pasted line breaks. A paste never submits.
final class SkyEditor: NSTextView {
    weak var driver: Driver?
    let highlighter = CommandHighlighter()
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func didChangeText() {
        super.didChangeText()
        highlighter.update(self, edited: true)
        guard let driver, driver.skyEditor === self, driver.skyMode else { return }
        driver.skyDraftChanged(string)
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText() {
            switch event.keyCode {
            case 36, 76:
                if event.modifierFlags.contains(.command), !event.isARepeat { driver?.submit(yield: true) }
                else if event.modifierFlags.contains(.shift) { addLine() }
                else if !event.isARepeat { insertNewline(nil) }
                return
            case 53:
                driver?.escape()
                return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    override func insertNewline(_ sender: Any?) {
        guard let driver, driver.skyEditor === self, driver.skyMode, !hasMarkedText() else { return }
        driver.skyDraftChanged(string)
        driver.submit()
    }

    func addLine() {
        insertText("\n", replacementRange: selectedRange())
        scrollRangeToVisible(selectedRange())
    }
}

struct SkyField: NSViewRepresentable {
    @ObservedObject var app: Driver

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let view = SkyEditor(frame: NSRect(x: 0, y: 0, width: 300, height: 64))
        view.isRichText = false
        view.allowsUndo = false
        view.importsGraphics = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.drawsBackground = false
        view.font = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .medium)
        view.textColor = NSColor(Color.panelText)
        view.insertionPointColor = NSColor(Color.mintAccent)
        view.textContainerInset = NSSize(width: 2, height: 5)
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.containerSize = NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityIdentifier("threadbar.sky.input")
        view.setAccessibilityLabel(tr("Sky · One command per line. Enter saves, Shift+Enter adds a line, Cmd+Enter saves and returns."))
        view.string = app.skyDraft
        view.highlighter.update(view)
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        view.driver = app
        app.skyEditor = view
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? SkyEditor else { return }
        view.isEditable = context.environment.isEnabled
        if view.textColor != NSColor(Color.panelText) { view.textColor = NSColor(Color.panelText) }
        view.insertionPointColor = NSColor(Color.mintAccent)
        view.setAccessibilityLabel(tr("Sky · One command per line. Enter saves, Shift+Enter adds a line, Cmd+Enter saves and returns."))
        if view.string != app.skyDraft, !view.hasMarkedText() { view.string = app.skyDraft }
        view.highlighter.update(view)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: ()) {
        (scroll.documentView as? SkyEditor)?.driver = nil
    }
}

extension Driver {
    var skyKeys: String { key.skyShortcut.isEmpty ? tr("Sky button") : key.skyShortcut }
    var skyCount: Int {
        (try? SkyBatch(skyDraft).lines.count) ?? skyDraft.split(whereSeparator: \.isNewline).filter { !String($0).trimmed.isEmpty }.count
    }
    var hasPendingInput: Bool {
        !skyDraft.isEmpty || !draft.isEmpty || inputMode != nil || hasDraft
    }

    func skyDraftChanged(_ value: String) {
        guard value != skyDraft else { return }
        if skyDraft.isEmpty { skyPinned = board.current?.id }
        skyDraft = value
        warning = nil
        feedback = ""
    }

    func activateSky() {
        guard ready, dialog == nil, !showCoverIfNeeded() else { return }
        if page != .board { navigate(.board) }
        show()
        skyMode = true
        warning = nil
        feedback = ""
        layout()
        focusField(select: false)
    }

    func exitSky() {
        guard skyMode else { return }
        leaveInput()
        skyMode = false
        warning = nil
        feedback = skyDraft.isEmpty ? "" : tr("Saved as Sky draft")
        layout()
    }

    func toggleSky() {
        guard dialog == nil else { return }
        if skyMode && guidePanel == nil && panel.isVisible && !compact && page == .board && inputIsActive {
            exitSky()
        } else { activateSky() }
    }

    func copyContext(task id: Int? = nil) {
        guard ready, dialog == nil, !showCoverIfNeeded() else { return }
        let value = board.handoff(task: id, weekly: store.week, journal: events)
        clipboard.clearContents()
        guard clipboard.setString(value, forType: .string) else {
            warning = tr("Couldn’t copy context.")
            return
        }
        warning = nil
        copiedPreset = nil
        guideCopyDone = false
        feedback = id.map { tr("Copied context for #{0}", $0) } ?? tr("Context copied · {0} open", board.items.filter { $0.phase != .done }.count)
    }
}
