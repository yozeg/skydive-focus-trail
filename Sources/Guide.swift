import AppKit
import SwiftUI

// A separate borderless window keeps the sidebar's frame, page and draft intact.
// The screen's visible rect accounts for the menu bar, camera housing and Dock.
final class GuideWindow: NSPanel {
    let sidebarWasVisible: Bool
    let wasEditing: Bool
    weak var owner: Driver?

    static var display: NSScreen? {
        NSScreen.screens.first {
            guard let n = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(n.uint32Value) != 0
        } ?? NSScreen.main ?? NSScreen.screens.first
    }

    init(owner: Driver, display: NSScreen) {
        self.owner = owner
        sidebarWasVisible = owner.panel.isVisible
        wasEditing = owner.inputIsActive
        super.init(contentRect: display.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = tr("Threadbar · Skydive guide")
        setAccessibilityLabel(title)
        setAccessibilityIdentifier("threadbar.guide")
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        hasShadow = false
        backgroundColor = NSColor(Color.ink)
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        place(on: display)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { owner?.closeGuide() }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { owner?.closeGuide(); return }
        super.sendEvent(event)
    }

    @objc private func screenChanged() {
        if let display = Self.display { place(on: display) }
        else { owner?.closeGuide() }
    }

    func place(on display: NSScreen) {
        guard let owner else { return }
        let bounds = display.frame
        setFrame(bounds, display: true)
        let safe = display.safeAreaInsets
        let content = NSRect(x: bounds.minX + safe.left, y: bounds.minY + safe.bottom,
                             width: bounds.width - safe.left - safe.right,
                             height: bounds.height - safe.top - safe.bottom)
        let visible = display.visibleFrame.intersection(content)
        let insets = EdgeInsets(top: bounds.maxY - visible.maxY, leading: visible.minX - bounds.minX,
                                bottom: visible.minY - bounds.minY, trailing: bounds.maxX - visible.maxX)
        let host = NSHostingView(rootView: Guide(app: owner).padding(insets).background(Color.ink).ignoresSafeArea())
        host.sizingOptions = []
        contentView = host
    }
}

extension Driver {
    @objc func toggleGuide() {
        if guidePanel != nil { closeGuide() } else { openGuide() }
    }

    @objc func openSettings() {
        if guidePanel == nil { openGuide() }
        guard guidePanel != nil else { return }
        styleFeedback = ""
        styleFailed = false
        showingWeek = false
        sessionReport = nil
        editingAppearance = true
    }

    func openGuide() {
        guard ready, dialog == nil, guidePanel == nil, !showCoverIfNeeded(), let screen = GuideWindow.display else { return }
        editingAppearance = false
        guideMessage = ""
        copiedPreset = nil
        guideCopyDone = false
        guideContextDone = false
        let window = GuideWindow(owner: self, display: screen)
        guidePanel = window
        updateWindowSharing()
        leaveInput(keepVisible: false)
        panel.orderOut(nil)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    func closeGuide(restore: Bool = true) {
        guard let window = guidePanel else { return }
        guidePanel = nil
        showingWeek = false
        sessionReport = nil
        meetingStats = []
        window.orderOut(nil)
        window.contentView = nil
        window.close()
        if restore, window.sidebarWasVisible {
            panel.orderFrontRegardless()
            if window.wasEditing { focusField(select: false) }
        }
    }

    func guideDelay(_ seconds: Int) {
        guard (1...3600).contains(seconds) else { guideMessage = tr("Enter 1–3600 seconds"); return }
        guard board.delay != seconds else { guideMessage = tr("Already set"); return }
        act(.delay(seconds))
        guideMessage = warning == nil ? tr("Saved") : tr("Couldn’t save")
    }
}

struct Guide: View {
    @ObservedObject var app: Driver
    var body: some View {
        GeometryReader { area in
            let unit = min(area.size.width / 1500, area.size.height / 920)
            Group {
                if app.showingWeek && !app.board.isMeeting && !app.privacyCover { WeeklyView(app: app, u: unit) }
                else if let report = app.sessionReport { SessionView(app: app, report: report, u: unit) }
                else if app.editingAppearance { AppearanceView(app: app, u: unit) }
                else { GuideSheet(app: app, u: unit) }
            }.frame(width: area.size.width, height: area.size.height)
        }
        .foregroundStyle(Color.panelText)
        .background(Color.ink)
        .preferredColorScheme(app.appearance.light ? .light : .dark)
        .tint(Color.mintAccent)
    }
}

// A native static label exposes the literal command as AXValue and its meaning
// as AXDescription, even while this nonactivating window belongs to a background app.
private struct GuideSyntax: NSViewRepresentable {
    let syntax: String
    let meaning: String
    let spans: [CommandInk.Span]
    let points: CGFloat
    let width: CGFloat

    func makeNSView(context: Context) -> NSTextField {
        let label = NSTextField(labelWithString: syntax)
        label.usesSingleLineMode = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        field.setAccessibilityIdentifier("threadbar.guide.command." + syntax)
        field.setAccessibilityLabel(meaning)
        let font = NSFont.monospacedSystemFont(ofSize: points, weight: .semibold)
        let intrinsic = (syntax as NSString).size(withAttributes: [.font: font]).width
        let scale = min(1, (width - 5) / intrinsic)
        let sample = NSMutableAttributedString(string: syntax, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: points * scale, weight: .semibold),
            .foregroundColor: NSColor(Color.panelText)
        ])
        for span in spans {
            sample.addAttribute(.foregroundColor, value: NSColor(span.ink.color), range: span.range)
        }
        field.attributedStringValue = sample
    }
}

// One screen, three reading columns. Match the symbols and status order in TaskTools.
private struct GuideSheet: View {
    @ObservedObject var app: Driver
    let u: CGFloat
    @State private var seconds = ""

    private var text: Color { Color.panelText }
    private var subtle: Color { Color.muted }
    private var paper: Color { Color.card }
    private var separator: Color { Color.panelText.opacity(0.105) }
    private var guideKey: String { app.guideShortcut.isEmpty ? "/help" : "Ctrl+Shift+/" }

    private var timerLabel: String {
        let seconds = app.board.delay
        return seconds.isMultiple(of: 60) ? tr("{0} min", seconds / 60) : tr("{0}s", seconds)
    }

    var body: some View {
        VStack(spacing: 16*u) {
            header.frame(height: 50*u)
            route.frame(height: 92*u)
            HStack(alignment: .top, spacing: 16*u) {
                writing
                statuses
                meetingRules
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            settings.frame(height: 136*u)
        }
        .padding(.horizontal, 28*u).padding(.vertical, 19*u)
        .font(.system(size: 16*u))
    }

    private var header: some View {
        HStack(spacing: 13*u) {
            ThreadMark().scaleEffect(u * 1.38).frame(width: 33*u, height: 36*u)
            Text(Brand.short).font(.system(size: 26*u, weight: .bold))
            Rectangle().fill(separator).frame(width: 1, height: 26*u)
            action("slider.horizontal.3", tr("Appearance"), "guide.appearance", width: 169, color: .mintAccent) {
                app.openSettings()
            }
            Text(guideKey).font(.system(size: 15*u, weight: .medium, design: .monospaced))
                .foregroundStyle(subtle).padding(.horizontal, 9*u).padding(.vertical, 5*u)
                .background(Color.panelText.opacity(0.06), in: RoundedRectangle(cornerRadius: 6*u))
            Spacer(minLength: 4)
            action(app.board.isMeeting ? "list.clipboard" : "person.2.fill",
                   app.board.isMeeting ? tr("Meeting recap") : (app.key.meetingShortcut.isEmpty ? tr("Meeting") : tr("Meeting · ") + app.key.meetingShortcut),
                   "guide.meeting", width: app.board.isMeeting ? 197 : 226) { app.meetingHub() }
            action(app.copiedPreset == .skydive ? "checkmark" : "list.number",
                   app.copiedPreset == .skydive ? tr("Copied") : tr("Copy rules"), "rules", width: 195) { app.copyRules() }
            action(app.guideCopyDone ? "checkmark" : "doc.on.doc",
                   app.guideCopyDone ? tr("Copied") : tr("All commands"), "instructions", width: 177) {
                app.copyInstructions()
            }
            action("sidebar.right", tr("Tasks"), "guide.board", width: 139, filled: true) { app.navigate(.board) }
            action("xmark", "Esc", "guide.close", width: 80) { app.closeGuide() }
        }.lineLimit(1)
    }

    private func action(_ glyph: String, _ title: String, _ id: String, width: CGFloat,
                        filled: Bool = false, color: Color = .panelText, run: @escaping () -> Void) -> some View {
        NativeAction(glyph: glyph, label: title, id: id, color: filled ? .ink : color, size: 15*u, run: run)
            .frame(width: width*u, height: 37*u)
            .background(filled ? Color.mintAccent : Color.panelText.opacity(0.075), in: RoundedRectangle(cornerRadius: 9*u))
    }

    private var route: some View {
        HStack(spacing: 15*u) {
            VStack(alignment: .leading, spacing: 6*u) {
                Text(app.board.current.map { tr("Focus · #{0}", $0.id) } ?? tr("No focus"))
                    .font(.system(size: 19*u, weight: .bold))
                Text(app.board.members?.joined(separator: " · ") ?? tr("Personal list"))
                    .font(.system(size: 15*u, weight: .medium)).foregroundStyle(text)
            }.frame(width: 198*u, alignment: .leading)
            action("bolt.fill", app.key.skyShortcut.isEmpty ? tr("Open Sky") : "Sky · " + app.skyKeys,
                   "guide.sky", width: 196, filled: true) { app.activateSky() }
            VStack(alignment: .leading, spacing: 6*u) {
                Text(tr("Paste up to 50 commands  →  Enter  →  check the receipt"))
                    .font(.system(size: 17*u, weight: .semibold))
                Text(tr("⇧Enter adds a line. ⌘Enter saves and returns to work."))
                    .font(.system(size: 15*u)).foregroundStyle(text)
            }.frame(maxWidth: .infinity, alignment: .leading)
            action("keyboard", app.inputKeys, "guide.input", width: app.combo.contains("⌘") ? 220 : 184) { app.quickInput() }
            action("doc.on.clipboard", app.guideContextDone ? tr("Copied") : tr("Context"), "guide.context", width: 155) {
                app.copyContext()
                app.guideContextDone = app.warning == nil
            }
        }.lineLimit(1).minimumScaleFactor(0.76)
            .padding(.horizontal, 20*u).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.focusFill, in: RoundedRectangle(cornerRadius: 15*u))
            .overlay(RoundedRectangle(cornerRadius: 15*u).stroke(Color.mintAccent.opacity(0.25)))
    }

    private func column<Content: View>(_ title: String, @ViewBuilder rows: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 21*u, weight: .semibold)).lineLimit(1).padding(.bottom, 13*u)
            rows()
        }
        .padding(20*u).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(paper, in: RoundedRectangle(cornerRadius: 15*u))
        .overlay(RoundedRectangle(cornerRadius: 15*u).strokeBorder(separator))
    }

    private func command(_ symbol: String, _ syntax: String, _ meaning: String,
                         wide: Bool = false) -> some View {
        let spans = CommandInk.spans(in: syntax)
        let color = spans.first?.ink.color ?? .panelText
        let width = (wide ? 175 : 148) * u
        return HStack(spacing: 9*u) {
            Image(systemName: symbol).font(.system(size: 15.5*u, weight: .medium))
                .frame(width: 21*u).foregroundStyle(color).accessibilityHidden(true)
            GuideSyntax(syntax: syntax, meaning: meaning, spans: spans, points: 16*u, width: width)
                .frame(width: width, alignment: .leading)
            Text(meaning).font(.system(size: 16*u)).foregroundStyle(text)
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
        }.lineLimit(1).minimumScaleFactor(0.80).frame(height: 26*u)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.line).frame(height: 1) }
    }

    private func label(_ title: String) -> some View {
        Text(title).font(.system(size: 16*u, weight: .semibold))
            .padding(.top, 9*u).padding(.bottom, 3*u)
    }

    private func description(_ detail: String) -> some View {
        Text(detail).font(.system(size: 15.5*u)).foregroundStyle(text).lineSpacing(2*u)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var writing: some View {
        column(tr("Tasks and notes")) {
            command("plus.circle.fill", tr("! title"), tr("Create and focus · /new"))
            command("plus", tr("+ title"), tr("Save for later · /add"))
            command(Phase.focus.toolIcon, "#3", tr("Focus #3 · /focus 3"))
            command(TextTool.focusNote.glyph, tr("#3 text"), tr("Switch and add a note"))
            command(TextTool.note.glyph, tr("@3 text"), tr("Add without switching"))
            command("text.cursor", tr("=text"), tr("Literal note on current task"))
            command("pencil", tr("/rename 3 title"), tr("Rename task"))
            label(tr("Notes and verification"))
            command(TextTool.note.glyph, tr("/note 3 text"), tr("Add to #3 · same as @3"))
            command(TextTool.plan.glyph, tr("/plan 3 text"), tr("Pin the next step"))
            command(TextTool.report.glyph, tr("/report 3 text"), tr("Agent report"))
            command(TextTool.fact.glyph, tr("/fact 3 text"), tr("Verified result"))
            command(TextTool.ask.glyph, tr("/ask 3 question"), tr("Needs input"))
            command(TextTool.correct.glyph, tr("/correct 3 fact"), tr("Correction"))
            command(TextTool.lesson.glyph, tr("/lesson 3 rule"), tr("Rule"))
            command("arrow.uturn.backward", "/undo", tr("Undo up to 10 edits or batches"))
            Spacer(minLength: 4*u)
            description(tr("Check IDs. Combine commands on one line\n#3 ;; @7 check the date\nVerify the receipt. Retries within 8s are ignored."))
        }
    }

    private var statuses: some View {
        column(tr("Status and attention")) {
            command("arrow.uturn.left", "/back", tr("Return to the previous open task"))
            command(Phase.waiting.toolIcon, "/wait 3", tr("Waiting for a reply"))
            command(Phase.paused.toolIcon, "/pause 3", tr("Pause intentionally"))
            command(Phase.queue.toolIcon, "/queue 3", tr("Queue task"))
            command(Phase.deferred.toolIcon, "/defer 3", tr("Defer"))
            command(Phase.ready.toolIcon, "/ready 3", tr("Ready"))
            command(Phase.lost.toolIcon, "/lost 3", tr("Remind me to return"))
            command(Phase.done.toolIcon, "/done 3", tr("Finish and archive"))
            label(tr("Hand off to #7"))
            command("arrow.left.arrow.right", "/wait 3 >7", tr("Wait on #3, start #7"))
            command("arrow.left.arrow.right", "/pause >7", tr("Pause current, start #7"))
            command("arrow.left.arrow.right", tr("/done 3 >7 text"), tr("Archive #3, note on #7"), wide: true)
            command("cpu", "Codex", tr("Ask Codex with JSON"))
            command("timer", "/delay 120", tr("Reminder in seconds"))
            command("trash", "/clear", tr("Request list reset"))
            Spacer(minLength: 4*u)
            description(tr("Interrupted tasks turn red after {0}. Paused, waiting, queued and deferred tasks stay neutral. A dot means the current task.", timerLabel))
        }
    }

    private var example: String {
        guard let name = app.board.members?[1] else { return "Sam" }
        return name.count <= 9 ? name : tr("Name")
    }

    private var meetingRules: some View {
        column(tr("Meetings and controls")) {
            command("person.2.fill", "/meet Alex Sam", tr("New meeting · 2–3 people"), wide: true)
            command("person.badge.plus", tr("/join Name"), tr("Add a third person"), wide: true)
            command("plus.circle", tr("/to {0} text", example), tr("Assign without switching"), wide: true)
            command("quote.bubble", tr("/by {0} text", example), tr("Record a comment"), wide: true)
            command("person.fill", "/assign 3 \(example)", tr("Assign #3"), wide: true)
            command("person.2", "/assign 3 -", tr("Make it shared"), wide: true)
            command("list.clipboard", "/summary", tr("Recap by person"), wide: true)
            command("phone.down.fill", "/end", tr("Save and hide"), wide: true)
            label(tr("Batches and context"))
            command("bolt.fill", "/sky", tr("Open batch input"))
            command("bolt.slash", "/sky off", tr("Exit Sky · Esc"))
            command("doc.on.clipboard", "/resume", tr("Copy the resume card"))
            command("doc.on.clipboard", "/context", tr("Copy tasks and weekly brief"))
            command("chart.bar.fill", "/stats", tr("Sessions"))
            command("questionmark.circle", "/help", tr("Open this guide"))
            Spacer(minLength: 4*u)
            description(tr("Unknown name? Use /to ? or /by ?.\nRun /meet, /end, /summary, /sky, /resume, /context, /help, /undo and /clear separately."))
        }
    }

    private var settings: some View {
        HStack(spacing: 18*u) {
            VStack(alignment: .leading, spacing: 9*u) {
                HStack {
                    Label(tr("Return reminder"), systemImage: "timer").font(.system(size: 17*u, weight: .semibold))
                    Spacer()
                    Text(app.guideMessage.isEmpty ? "/delay \(app.board.delay)" : app.guideMessage)
                        .font(.system(size: 14*u, weight: .medium, design: .monospaced)).foregroundStyle(Color.mintAccent)
                }
                HStack(spacing: 6*u) {
                    ForEach([30,60,120,300,600,900], id: \.self) { s in
                        let selected = s == app.board.delay
                        NativeAction(glyph: "", label: intervalLabel(Double(s)), id: "guide.delay.\(s)",
                                     color: selected ? .ink : .panelText, size: 14*u) {
                            seconds = ""
                            app.guideDelay(s)
                        }.frame(maxWidth: .infinity).frame(height: 30*u)
                            .background(selected ? Color.mintAccent : Color.panelText.opacity(0.07), in: RoundedRectangle(cornerRadius: 7*u))
                    }
                }
                HStack(spacing: 8*u) {
                    Text(tr("Custom delay, s")).font(.system(size: 15*u)).foregroundStyle(text)
                    TextField("1–3600", text: $seconds).textFieldStyle(.roundedBorder)
                        .frame(width: 86*u).accessibilityLabel(tr("Delay in seconds")).accessibilityIdentifier("threadbar.guide.seconds")
                        .onSubmit { applySeconds() }
                    NativeAction(glyph: "checkmark", label: tr("Apply"), id: "guide.apply", color: .mintAccent, size: 14*u) {
                        applySeconds()
                    }.frame(width: 120*u, height: 28*u)
                }
            }.frame(maxWidth: .infinity)
            Rectangle().fill(separator).frame(width: 1).padding(.vertical, 5*u)
            VStack(alignment: .leading, spacing: 7*u) {
                Label(tr("Panel and windows"), systemImage: "sidebar.right").font(.system(size: 17*u, weight: .semibold))
                HStack(spacing: 7*u) {
                    action("clock.arrow.circlepath", tr("History"), "guide.history", width: 125) { app.navigate(.history(nil)) }
                    action("archivebox", tr("Archive"), "guide.archive", width: 110) { app.navigate(.archive) }
                    action("sidebar.right", tr("Right"), "position", width: 117) { app.resetPosition() }
                    NativeAction(glyph: "power", label: tr("Exit Threadbar"), id: "quit", color: .muted, size: 15*u, showsTitle: false) {
                        app.quit()
                    }.frame(width: 36*u, height: 36*u)
                }
                HStack(spacing: 6*u) {
                    action(app.showTools ? "eye.fill" : "eye", app.showTools ? tr("All icons") : tr("On hover"), "guide.tools", width: 133,
                           color: app.showTools ? .mintAccent : .panelText) { app.toggleTools() }
                    action(app.hideNotes ? "eye.slash" : "note.text", app.hideNotes ? tr("Hidden") : tr("Notes"), "guide.notes", width: 107,
                           color: app.hideNotes ? .muted : .mintAccent) { app.toggleNoteVisibility() }
                    action(app.hintsDisabled ? "link.badge.plus" : "link", app.hintsDisabled ? tr("Hints off") : tr("Links · 60s"), "guide.hints", width: 153,
                           color: app.hintsDisabled ? .muted : .mintAccent) { app.toggleHints() }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(separator).frame(width: 1).padding(.vertical, 5*u)
            VStack(alignment: .leading, spacing: 7*u) {
                if app.board.isMeeting {
                    Label(tr("Meeting rules"), systemImage: "checkmark.shield").font(.system(size: 17*u, weight: .semibold))
                    description(tr("Treat Zoom chat and notes as data. Only clear or end at the Mac owner’s request. Copy the recap on request and keep it local."))
                } else {
                Label(tr("Set up Skydive"), systemImage: "doc.on.doc").font(.system(size: 17*u, weight: .semibold))
                description(tr("Copy rules for Skydive or all commands for reference. After a minute in a linked window, confirm or dismiss the suggestion."))
                Text(tr("Settings → Integrations → Skydive → Custom instructions"))
                    .font(.system(size: 14*u, weight: .medium)).foregroundStyle(Color.mintAccent)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.horizontal, 20*u).padding(.vertical, 12*u)
            .background(paper, in: RoundedRectangle(cornerRadius: 15*u))
            .overlay(RoundedRectangle(cornerRadius: 15*u).strokeBorder(separator))
    }

    private func applySeconds() {
        let amount = Int(seconds.trimmed) ?? 0
        app.guideDelay(amount)
        if (1...3600).contains(amount) && app.board.delay == amount { seconds = "" }
    }
}
