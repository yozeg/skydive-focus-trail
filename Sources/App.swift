import AppKit
import SwiftUI

enum Page: Equatable {
    case board, history(Int?), archive, meeting
}

@main enum Main {
    // Exercise the extracted app and the same runtime selection used at launch.
    // No user-supplied paths, board, preferences, global shortcuts or model calls.
    private static func checkInstall() throws {
        let path = URL(fileURLWithPath: "/private/tmp/ft-check-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: path, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer {
            if !fm.fileExists(atPath: path.appendingPathComponent("pg16/postmaster.pid").path) {
                try? fm.removeItem(at: path)
            }
        }
        let first = Store(home: path)
        defer { first.stop() }
        try first.start(seeds: [Seed(title: "Installation check", phase: .focus, note: "", snapshot: nil)])
        first.stop()
        let next = Store(home: path)
        defer { next.stop() }
        try next.start(seeds: [])
        guard next.saved.board.current?.title == "Installation check" else {
            throw Problem("Could not restore the sample task.")
        }
        next.stop()
        guard !fm.fileExists(atPath: path.appendingPathComponent("pg16/postmaster.pid").path) else {
            throw Problem("The test server did not stop.")
        }
        let bundled = Store.postgresBin.deletingLastPathComponent().lastPathComponent == "pgsql"
        print("Installation check passed with \(bundled ? "bundled" : "Homebrew") PostgreSQL 16.")
    }

    static func main() {
        if CommandLine.arguments.contains("--check-install") {
            do { try checkInstall() }
            catch { fputs("Installation check failed: \(error.localizedDescription)\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        let owner = Driver()
        app.setActivationPolicy(.accessory)
        app.delegate = owner
        withExtendedLifetime(owner) { app.run() }
    }
}

final class Driver: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate {
    @Published var appearance = Appearance()
    @Published var editingAppearance = false
    @Published var styleFeedback = ""
    @Published var styleFailed = false
    @Published var panelScale: CGFloat = 1
    var width: CGFloat { CGFloat(appearance.width) }
    @Published var height: CGFloat = 220
    @Published var board = Board()
    @Published var events = [Entry]()
    @Published var page: Page = .board
    @Published var showingWeek = false
    @Published var refreshingWeek = false
    @Published var weekError: String?
    @Published var weekly: Weekly?
    var nextWeekAttempt = 0
    var weekGeneration = UUID()
    @Published var sessionReport: SessionReport?
    @Published var meetingStats = [SessionGroup]()
    @Published var compact = false
    @Published var skydiveStatus: SkydiveStatus = .off
    @Published var skydiveListeningSeconds = 0
    @Published private(set) var skydiveSilentAlert = false
    var showSkydiveBadge: Bool {
        appearance.skyWatch && (skydiveStatus == .listening || skydiveStatus == .working)
    }
    var stripReturn: String? {
        guard !hideNotes, let item = board.items.lazy.filter({ $0.phase == .lost }).min(by: Board.precedes) else { return nil }
        let step = (item.plan ?? item.note).oneLine
        return step.isEmpty ? nil : "↩ #\(item.id) · " + L10n.note(step)
    }
    var hasStripExtras: Bool { showSkydiveBadge || codex.stripSummary != nil || stripReturn != nil }
    @Published var draft = ""
    @Published var skyMode = CommandLine.arguments.contains("--start-sky")
    @Published var skyDraft = ""
    var skyPinned: Int?
    @Published var suggestion: Int?
    @Published var meetingNotes = [Int: [String]]()
    @Published var taskHistory: [Entry]?
    @Published var revision = 0
    @Published var lastReceipt = ""
    var showTools: Bool { appearance.allIcons }
    var hideNotes: Bool { !appearance.showNotes }
    var hintsDisabled: Bool { !appearance.hints }
    @Published var privacyCover = false
    private var protectUntil = Date.distantPast
    private var retries = RetryWindow()
    private var repeated: RetryWindow.Success?
    private var armedQuickReturn = false
    var undoDepth: Int { store.saved.undoDepth }
    var pendingCount: Int { drafts.count }
    var inputDestination: Int? { protectID }
    var recap: String? { board.recap(notes: meetingNotes) }

    func summaryLines(_ item: Item) -> [String] {
        meetingNotes[item.id] ?? (item.note.isEmpty ? [] : [item.note])
    }
    func toggleTools() { setStyle(showTools ? ";icons hover" : ";icons all") }
    func toggleNoteVisibility() { setStyle(hideNotes ? ";notes show" : ";notes hide") }
    func toggleHints() { setStyle(hintsDisabled ? ";hints on" : ";hints off") }
    @objc func toggleShield() { setStyle(appearance.shield ? ";shield off" : ";shield on") }

    func updateWindowSharing() {
        let sharing: NSWindow.SharingType = appearance.shield ? .none : .readOnly
        panel?.sharingType = sharing
        codexWindow?.sharingType = sharing
        guidePanel?.sharingType = sharing
    }

    func setStyle(_ line: String) {
        do { try applyStyle(line) }
        catch { styleFailed = true; styleFeedback = error.localizedDescription }
    }

    func applyStyle(_ line: String) throws {
        let next = try appearance.applying(line)
        if !isTesting { try next.save(.standard) }
        if next.hints != appearance.hints { suggestion = nil; tracker.reset() }
        let languageChanged = next.language != appearance.language
        if appearance.skyWatch && !next.skyWatch { resetSkydive() }
        if appearance.voice && !next.voice { voiceCues.silence() }
        L10n.language = next.language
        Palette.style = next
        appearance = next
        updateWindowSharing()
        warning = nil
        styleFailed = false
        styleFeedback = tr("Saved")
        if languageChanged {
            copiedPreset = nil
            guideCopyDone = false
            guideContextDone = false
            feedback = ""
            lastReceipt = ""
            guideMessage = ""
            retries = RetryWindow()
            panel.title = tr("Threadbar · Tasks")
            panel.setAccessibilityLabel(panel.title)
            guidePanel?.title = tr("Threadbar · Skydive guide")
            guidePanel?.setAccessibilityLabel(tr("Threadbar · Skydive guide"))
            refreshTooltip()
        }
        guidePanel?.backgroundColor = NSColor(Color.ink)
        layout()
    }

    private func styleCommand(_ text: String) throws -> Bool {
        if [";ui",";settings",";appearance"].contains(text.trimmed.lowercased()) {
            openSettings()
            return true
        }
        try applyStyle(text)
        feedback = tr("Appearance saved")
        lastReceipt = feedback
        return false
    }

    func acceptSuggestion() {
        guard let id = suggestion, !board.isMeeting,
              let item = board.items.first(where: { $0.id == id && $0.window != nil }),
              [.ready, .lost, .away].contains(item.phase) else { suggestion = nil; return }
        suggestion = nil
        setPhase(item, .focus)
    }

    func showCoverIfNeeded() -> Bool {
        guard !board.isMeeting, privacyCover || Date() < protectUntil else { return false }
        closeCodex()
        voiceCues.silence()
        privacyCover = true
        status?.button?.title = ""
        compact = false
        layout()
        panel.orderFrontRegardless()
        return true
    }
    func revealPersonal() {
        privacyCover = false
        protectUntil = .distantPast
        navigate(.board)
        show()
    }

    weak var skyEditor: SkyEditor?
    @Published var inputMode: InputMode?
    @Published var dialog: Dialog?
    @Published var memberFilter: String?
    @Published var recents = [MeetingInfo]()
    @Published var summaryCopied = false
    private var meetingReturnHidden = false
    @Published var clearUndo = false
    @Published var ready = false
    @Published var warning: String?
    @Published var feedback = ""
    @Published var now = Date()
    @Published var combo = ""
    @Published var canUndo = false
    #if QA
    static let qaFolder = URL(fileURLWithPath: "/private/tmp/tbui-\(UUID().uuidString)")
    let store = Store(home: Driver.qaFolder)
    let server = LocalAPI(home: Driver.qaFolder)
    let isTesting = true
    let clipboard = NSPasteboard.withUniqueName()
    #else
    let store = Store()
    let server = LocalAPI()
    let isTesting = false
    var clipboard: NSPasteboard { .general }
    #endif
    let codex = CodexSession()
    var codexWindow: CodexWindow?
    weak var codexEditor: NSTextField?
    let key = HotKey()
    let tracker = WindowTracker()
    private let skydiveWatcher = SkydiveWatcher()
    private let voiceCues = VoiceCues()
    private var status: NSStatusItem!
    private var timer: Timer?
    var panel: FloatingPanel!
    var guidePanel: GuideWindow?
    var guideShortcut: String { key.helpShortcut }
    @Published var guideMessage = ""
    @Published var copiedPreset: AgentPreset?
    @Published var guideCopyDone = false
    @Published var guideContextDone = false
    private var busy = false
    private(set) var terminating = false
    private var restoreFocus = false
    private var previousApp: NSRunningApplication?
    private var focusRequest = 0
    private typealias Draft = (String, Int?, InputMode?)
    private var drafts = [Draft]()
    private typealias Drafts = (Draft, [Draft], Draft?, String, Int?)
    private var beforeClear: Drafts?
    private var pendingInputs: [UUID?: (Drafts, Drafts?)] = [:]
    private var protectID: Int?
    private var lastDraft: Draft?
    weak var field: NSTextField?
    var inputIsActive: Bool {
        guard panel.isKeyWindow else { return false }
        if skyMode { return skyEditor != nil && panel.firstResponder === skyEditor }
        return field?.currentEditor() != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !isTesting { appearance = .load(.standard) }
        L10n.language = appearance.language
        Palette.style = appearance
        if !isTesting {
            status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            status.button?.image = NSImage(systemSymbolName: "circle.dotted.circle", accessibilityDescription: Brand.name)
            status.button?.target = self
            status.button?.action = #selector(statusAction)
            status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(suspendSession(_:)),
                name: NSWorkspace.willSleepNotification, object: nil)
            key.run = { [weak self] in self?.quickInput() }
            key.sky = { [weak self] in self?.toggleSky() }
            key.help = { [weak self] in self?.toggleGuide() }
            key.meeting = { [weak self] in self?.meetingHub() }
            combo = key.register()
        } else { combo = "⌃⇧Space" }
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        updateWindowSharing()
        panel.title = tr("Threadbar · Tasks")
        panel.setAccessibilityLabel(tr("Threadbar · Tasks"))
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.dismissInput = { [weak self] in self?.escape() }
        let host = NSHostingView(rootView: PanelView(app: self))
        host.sizingOptions = []
        panel.contentView = host
        layout(initial: true)
        if isTesting || !CommandLine.arguments.contains("--start-hidden") { panel.orderFrontRegardless() }
        launch()
    }

    func seedData() throws -> [Seed] {
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--seed"), i+1 < arguments.count {
            let data = try Data(contentsOf: URL(fileURLWithPath: arguments[i+1]))
            return try JSONDecoder().decode([Seed].self, from: data)
        }
        return []
    }

    func launch() {
        guard !busy else { return }
        busy = true
        warning = nil
        let data = Result { try seedData() }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { try store.start(seeds: data.get()) }
            if case .failure = result { store.stop() }
            DispatchQueue.main.async { [self] in
                busy = false
                if terminating { store.stop(); NSApp.reply(toApplicationShouldTerminate: true); return }
                do {
                    try result.get()
                    ready = true
                    publish()
                    try server.start { [weak self] req in
                        guard let self else { throw Problem(tr("Threadbar is quitting.")) }
                        return try self.request(req)
                    }
                } catch {
                    warning = error.localizedDescription
                    #if QA
                    fputs("UI start failed: \(error)\n", stderr)
                    exit(1)
                    #endif
                }
                if ready {
                    #if QA
                    runChecks()
                    return
                    #else
                    if !CommandLine.arguments.contains("--start-expanded") && board.current != nil { compact = true; layout() }
                    clock()
                    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.clock() }
                    timer.tolerance = 0.2
                    RunLoop.main.add(timer, forMode: .common)
                    self.timer = timer
                    if restoreFocus { quickInput() }
                    #endif
                }
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        terminating = true
        voiceCues.silence()
        skydiveWatcher.reset()
        closeCodex()
        timer?.invalidate()
        server.stop()
        if busy { return .terminateLater }
        store.stop()
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return true
    }

    @objc func statusAction() {
        if NSApp.currentEvent?.type == .rightMouseUp, let button = status.button {
            let menu = NSMenu()
            for (text, action) in [(tr("Capture a thought"), #selector(quickInput)),
                                   (codex.label, #selector(openCodex)),
                                   (board.isMeeting ? tr("Meeting recap") : tr("Meeting"), #selector(meetingHub)),
                                   (tr("Weekly brief"), #selector(openWeek)),
                                   (tr("Sessions"), #selector(openSessions)),
                                   (tr("Privacy Shield"), #selector(toggleShield)),
                                   (tr("Guide and settings"), #selector(toggleGuide)), (tr("Appearance"), #selector(openSettings)), (tr("Move to right edge"), #selector(resetPosition)),
                                   (tr("Copy Skydive instructions"), #selector(copyRules)),
                                   (tr("Quit Threadbar"), #selector(quit))] {
                let item = menu.addItem(withTitle: text, action: action, keyEquivalent: "")
                item.target = self
                if action == #selector(toggleShield) { item.state = appearance.shield ? .on : .off }
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0,y: button.bounds.height), in: button)
        } else if guidePanel != nil { closeGuide() } else if panel.isVisible { hide() } else { show() }
    }

    @objc func quit() { NSApp.terminate(nil) }
    @objc func resetPosition() {
        UserDefaults.standard.removeObject(forKey: "topLeft")
        layout(initial: true)
        show()
    }

    private var programmaticMove = false
    private var expandedAnchor: NSPoint?
    private var docked: Bool { compact && appearance.notch && !privacyCover }
    func layout(initial: Bool = false) {
        var anchor = expandedAnchor ?? NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        let screen = NSScreen.main ?? NSScreen.screens.first!
        if initial {
            anchor = NSPoint(x: screen.visibleFrame.maxX - width - 14, y: screen.visibleFrame.maxY - 18)
            if !isTesting, let position = UserDefaults.standard.string(forKey: "topLeft") {
                anchor = NSPointFromString(position)
            }
        }
        expandedAnchor = docked ? anchor : nil
        let frame = (NSScreen.screens.first { $0.visibleFrame.contains(NSPoint(x: anchor.x + width/2, y: anchor.y - 10)) } ?? screen).visibleFrame
        let scale = min(CGFloat(appearance.size)/100, (frame.width - 10)/width, (frame.height - 22)/460)
        if panelScale != scale { panelScale = scale }
        let renderedWidth = width * scale
        panel.alphaValue = CGFloat(appearance.opacity)/100
        let count = board.items.filter { $0.phase != .done }.count
        let lost = board.items.filter { $0.phase == .lost }.count
        let base: CGFloat = board.current == nil ? 244 : 316
        let extra = max(0, count - lost - (board.current == nil ? 0 : 1)) * (board.isMeeting ? 88 : 65) + min(lost, 2) * 109
        let teamSpace: CGFloat = board.isMeeting ? 68 : 0
        // Keep the editor and the submit control stationary as rows change.
        let listHeight = max(354 + teamSpace, base + teamSpace + CGFloat(extra) + (count > 1 ? 32 : 0))
        let ideal: CGFloat = skyMode && page != .meeting ? 760 : (page == .board ? listHeight + 38 : 616)
        let h: CGFloat = privacyCover ? 128 : compact ? (hasStripExtras ? 112 : 94) : min(!ready ? 220 : min(ideal, 790), (frame.height - 22)/scale)
        if height != h { height = h }
        let x = docked ? frame.midX - renderedWidth / 2 : min(max(anchor.x, frame.minX + 4), frame.maxX - renderedWidth - 4)
        let y = docked ? frame.maxY - h * scale - 2 : min(max(anchor.y - h * scale, frame.minY + 5), frame.maxY - h * scale - 5)
        programmaticMove = true
        panel.setFrame(NSRect(x: x, y: y, width: renderedWidth, height: h * scale), display: true)
        programmaticMove = false
    }

    func windowDidMove(_ notification: Notification) {
        guard !programmaticMove, !docked, panel.isVisible, !isTesting else { return }
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: panel.frame.minX, y: panel.frame.maxY)), forKey: "topLeft")
    }
    func windowDidChangeScreen(_ notification: Notification) {
        if !programmaticMove && panel != nil { layout() }
    }
    func show() {
        guard !showCoverIfNeeded() else { return }
        closeGuide(restore: false)
        if compact { compact = false }
        refreshTooltip()
        layout()
        panel.orderFrontRegardless()
    }
    func hide() { hideCodex(); closeGuide(restore: false); dialog = nil; leaveInput(keepVisible: false); panel.orderOut(nil) }
    func shrink() { leaveInput(); compact.toggle(); layout() }
    func navigate(_ view: Page) {
        if page == .meeting && view != .meeting {
            recents = []
            panel.becomesKeyOnlyIfNeeded = true
        }
        let fromGuide = guidePanel != nil
        closeGuide(restore: false)
        page = view
        refreshDetails()
        compact = false
        layout()
        if fromGuide { panel.orderFrontRegardless() }
    }

    func refreshDetails() {
        do {
            if case let .history(id?) = page { taskHistory = try store.scopedHistory(id) }
            else { taskHistory = nil }
            if page == .meeting, board.isMeeting { meetingNotes = try store.meetingNotes() }
        } catch { taskHistory = nil; meetingNotes = [:]; warning = error.localizedDescription }
    }

    @objc func quickInput() {
        guard dialog == nil, !showCoverIfNeeded() else { return }
        if skyMode { activateSky(); return }
        // The hotkey is a new command. Preserve anything already being edited.
        armedQuickReturn = compact
        if inputMode != nil || !draft.isEmpty {
            drafts.append(currentDraft)
            loadDraft()
        }
        if page != .board { navigate(.board) }
        show()
        if !ready { restoreFocus = true; return }
        focusField(select: false)
    }

    private var currentDraft: Draft { (draft, protectID, inputMode) }
    private func loadDraft(_ value: Draft = ("", nil, nil)) {
        (draft, protectID, inputMode) = value
    }
    func compose(_ mode: InputMode, text: String = "") {
        armedQuickReturn = false
        if skyMode { exitSky() }
        feedback = ""
        if inputMode == mode { focusField(select: false); return }
        if !draft.isEmpty { drafts.append(currentDraft) }
        loadDraft((text, board.current?.id, mode))
        warning = nil
        focusField(select: !text.isEmpty)
    }

    func focusField(select: Bool) {
        focusRequest += 1
        let generation = focusRequest
        let sky = skyMode
        let requestedText = sky ? skyDraft : draft
        let start = ProcessInfo.processInfo.systemUptime
        let origin = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let active = NSWorkspace.shared.frontmostApplication, active.processIdentifier != getpid() { previousApp = active }
        panel.becomesKeyOnlyIfNeeded = false
        panel.makeKeyAndOrderFront(nil)
        func edit(attempt: Int) {
            guard generation == focusRequest, panel.isVisible, skyMode == sky,
                  (sky ? skyDraft : draft) == requestedText else { return }
            if attempt > 0 {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                // Stop retries as soon as the user gives input or switches apps.
                let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
                guard front == origin || front == getpid(),
                      CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) >= elapsed,
                      CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .rightMouseDown) >= elapsed,
                      CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) >= elapsed else { return }
            }
            panel.contentView?.layoutSubtreeIfNeeded()
            if !panel.isKeyWindow {
                if attempt == 1 { NSApp.activate() }
                panel.makeKeyAndOrderFront(nil)
                panel.makeKey()
            }
            if sky, let view = skyEditor, view.window === panel {
                if panel.makeFirstResponder(view), inputIsActive {
                    view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
                    view.scrollRangeToVisible(view.selectedRange())
                    return
                }
            } else if !sky, let field, field.window === panel {
                if field.stringValue != draft { field.stringValue = draft }
                panel.makeFirstResponder(field)
                if field.currentEditor() == nil { field.selectText(nil) }
                if let editor = field.currentEditor(), panel.isKeyWindow {
                    if select { editor.selectAll(nil) }
                    else { editor.selectedRange = NSRange(location: (draft as NSString).length, length: 0) }
                    // AppKit may deliver a late resignation from the previous
                    // hide after makeKey() has already returned successfully.
                    if attempt == 0 {
                        for delay in [0.10, 0.28] {
                            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                                if !self.inputIsActive { edit(attempt: 1) }
                            }
                        }
                    }
                    return
                }
            }
            if attempt < 8 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { edit(attempt: attempt + 1) }
            } else {
                panel.becomesKeyOnlyIfNeeded = true
                warning = tr("Click the field at the bottom to type.")
            }
        }
        DispatchQueue.main.async { edit(attempt: 0) }
    }

    func leaveInput(keepVisible: Bool = true) {
        focusRequest += 1
        panel.becomesKeyOnlyIfNeeded = true
        panel.makeFirstResponder(nil)
        // Let AppKit release the key window. Sending resignKey() directly can
        // leave the old key window cached when the next icon requests input.
        if keepVisible && panel.isKeyWindow && panel.isVisible {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        if NSApp.isActive, let app = previousApp, !app.isTerminated {
            NSApp.yieldActivation(to: app)
            app.activate(options: [])
        }
        previousApp = nil
    }

    func escape() {
        if page == .meeting { leaveMeetingHub(); return }
        if dialog != nil { dismissDialog(); return }
        if skyMode { exitSky(); return }
        if !draft.isEmpty || inputMode != nil || !drafts.isEmpty {
            if !draft.isEmpty {
                lastDraft = currentDraft
                feedback = tr("Draft tucked away")
            }
            loadDraft(drafts.popLast() ?? ("", nil, nil))
        } else if page != .board { navigate(.board) }
        else { leaveInput() }
        warning = nil
    }

    func recoverDraft() {
        guard let value = lastDraft else { return }
        lastDraft = nil
        if !draft.isEmpty { drafts.append(currentDraft) }
        loadDraft(value)
        focusField(select: false)
    }
    var hasDraft: Bool { lastDraft != nil }
    var canClear: Bool {
        !clearUndo && (weekly != nil || !board.items.isEmpty || board.delay != 120 || !events.isEmpty || !drafts.isEmpty || hasPendingInput)
    }

    func setPhase(_ item: Item, _ phase: Phase) {
        do {
            try perform(.set(item.id, phase, ""))
            if phase == .focus && page != .board { navigate(.board) }
        } catch { warning = error.localizedDescription }
    }

    func returnAndOpen(_ item: Item) {
        guard !privacyCover, board.items.contains(item) else { return }
        setPhase(item, .focus)
        guard warning == nil, board.current?.id == item.id, !board.isMeeting, let link = item.window else { return }
        if !tracker.openLinkedWindow(link) { feedback = tr("Refocused · window not open") }
    }

    // These actions are intentionally absent from the command parser, API and
    // Codex proposals. Resolve the displayed item against the active list only.
    func draftTaskInSkydive(_ item: Item) {
        guard !isTesting, !privacyCover, !showCoverIfNeeded(), board.items.contains(item) else { return }
        let brief = board.skyContext(task: item.id, hideNotes: hideNotes)
        do {
            try SkydiveComposer.draft(brief)
            warning = nil
            feedback = tr("Drafted in Skydive")
        } catch { warning = error.localizedDescription }
    }

    func draftCodexInSkydive(_ answer: String) {
        guard !isTesting, !privacyCover, !showCoverIfNeeded(), codexWindow?.isVisible == true,
              answer == codex.shown?.a, !answer.trimmed.isEmpty else { return }
        do {
            try SkydiveComposer.draft(String((tr("From Codex:\n") + answer.trimmed).prefix(3000)))
            codex.issue = nil
            warning = nil
            feedback = tr("Drafted in Skydive")
        } catch { codex.issue = error.localizedDescription }
    }

    func askClear() {
        guard ready, dialog == nil, canClear else { return }
        leaveInput(keepVisible: false)
        warning = nil
        dialog = .clear
        panel.makeKeyAndOrderFront(nil)
    }

    func confirmClear() {
        guard dialog == .clear, ready, canClear else { return }
        do {
            try store.clearBoard()
            closeCodex()
            retries = RetryWindow()
            repeated = nil
            lastReceipt = ""
            suggestion = nil
            tracker.reset()
            beforeClear = (currentDraft, drafts, lastDraft, skyDraft, skyPinned)
            resetSkyDraft()
            drafts = []
            lastDraft = nil
            loadDraft()
            field?.stringValue = ""
            panel.undoManager?.removeAllActions()
            dismissDialog()
            page = .board
            feedback = tr("List cleared")
            publish()
        } catch { warning = error.localizedDescription }
    }

    func askHandoff(_ item: Item) {
        guard let from = board.current, board.items.count > 1 else { return }
        leaveInput(keepVisible: false)
        warning = nil
        dialog = .handoff(from: from.id, to: item.id == from.id ? nil : item.id)
        panel.makeKeyAndOrderFront(nil)
    }

    func confirmHandoff(_ phase: Phase, note: String) {
        guard case let .handoff(from, to?) = dialog else { return }
        do {
            try perform(.handoff(from, phase, to, note))
            dismissDialog()
            navigate(.board)
        } catch { warning = error.localizedDescription }
    }

    func dismissDialog() {
        guard dialog != nil else { return }
        dialog = nil
        warning = nil
        leaveInput()
    }

    func draftChanged(_ value: String) {
        if draft.isEmpty { protectID = board.current?.id }
        if value != draft { feedback = "" }
        draft = value
    }

    private func resetSkyDraft() {
        skyDraft = ""
        skyPinned = nil
        skyEditor?.string = ""
    }

    private func resumeCard(since: Int? = nil) throws -> ResumePayload {
        guard !privacyCover else { throw Problem(tr("Your personal list is hidden while sharing.")) }
        return board.resumeCard(events: events, revision: revision, since: since, hideNotes: hideNotes)
    }

    private func copyResume() throws {
        guard ready, !showCoverIfNeeded() else { return }
        let card = try resumeCard()
        clipboard.clearContents()
        guard clipboard.setString(card.text, forType: .string) else { throw Problem(tr("Copy failed")) }
        warning = nil
        copiedPreset = nil
        guideCopyDone = false
        guideContextDone = false
        feedback = tr("Resume copied") + (card.focus.map { " · #\($0.id)" } ?? "")
        lastReceipt = feedback
    }

    private func submitSky(yield: Bool) throws {
        let line = skyDraft.trimmed
        guard !line.isEmpty else { return }
        if line.hasPrefix(";") {
            let opened = try styleCommand(line)
            resetSkyDraft()
            if yield && !opened { leaveInput(); skyMode = false; compact = true; layout() }
            return
        }
        if let enable = Command.skyMode(line) {
            resetSkyDraft()
            if !enable { exitSky() }
            return
        }
        if line.lowercased() == "/stats" { resetSkyDraft(); openSessions(); return }
        if Command.requestsGuide(line) { resetSkyDraft(); openGuide(); return }
        if Command.requestsContext(line) { resetSkyDraft(); copyContext(); return }
        if Command.requestsResume(line) { try copyResume(); resetSkyDraft(); return }
        if Command.requestsSummary(line) {
            guard board.isMeeting else { throw Problem(tr("Start a meeting first.")) }
            resetSkyDraft()
            meetingHub()
            return
        }
        if Command.requestsClear(line) {
            resetSkyDraft()
            if canClear { askClear() } else { feedback = tr("List already empty") }
            return
        }
        if !line.contains(where: \.isNewline), let meeting = try MeetingCommand.parse(line) {
            try changeMeeting(meeting, submitted: true)
            return
        }
        if Command.isUndo(line) {
            let restoring = clearUndo
            try perform(.undo, source: "Sky")
            if !restoring { resetSkyDraft() }
        } else {
            let parsed = try SkyBatch(skyDraft)
            guard !parsed.needsOriginalFocus || skyPinned == board.current?.id else {
                throw Problem(tr("Focus changed. Check task IDs and re-enter the commands."))
            }
            _ = try performBatch(parsed, source: "Sky")
            resetSkyDraft()
        }
        if page != .board { navigate(.board) }
        if yield {
            leaveInput()
            skyMode = false
            compact = true
            layout()
            return
        }
        // Stay in our own editor, without activating or switching other apps.
        if panel.isKeyWindow, let view = skyEditor { panel.makeFirstResponder(view) }
    }

    private func finishQuick() {
        loadDraft(drafts.popLast() ?? ("", nil, nil))
        leaveInput()
        if armedQuickReturn { compact = true; layout() }
        armedQuickReturn = false
    }

    func submit(yield: Bool = false) {
        do {
            guard dialog == nil, !privacyCover else { return }
            if skyMode { try submitSky(yield: yield); return }
            if inputMode == nil, draft.trimmed.hasPrefix(";") {
                if try styleCommand(draft) {
                    loadDraft(drafts.popLast() ?? ("",nil,nil))
                } else { finishQuick() }
                return
            }
            if inputMode == nil, SkyBatch.isInline(draft) {
                let packet = try SkyBatch(draft)
                if packet.needsOriginalFocus, protectID != board.current?.id {
                    throw Problem(tr("Focus changed. Specify task IDs."))
                }
                _ = try performBatch(packet, source: "Panel")
                if page != .board { navigate(.board) }
                finishQuick()
                return
            }
            if inputMode == nil, let enable = Command.skyMode(draft) {
                loadDraft(drafts.popLast() ?? ("", nil, nil))
                if enable { activateSky() } else { leaveInput() }
                return
            }
            if inputMode == nil, Command.requestsContext(draft) {
                loadDraft(drafts.popLast() ?? ("", nil, nil))
                copyContext()
                leaveInput()
                return
            }
            if inputMode == nil, Command.requestsResume(draft) {
                try copyResume()
                finishQuick()
                return
            }
            if inputMode == nil && draft.trimmed.lowercased() == "/stats" {
                loadDraft(drafts.popLast() ?? ("", nil, nil))
                openSessions()
                return
            }
            if inputMode == nil && Command.requestsGuide(draft) {
                loadDraft(drafts.popLast() ?? ("", nil, nil))
                openGuide()
                return
            }
            if inputMode == nil && Command.requestsClear(draft) {
                loadDraft(drafts.popLast() ?? ("", nil, nil))
                if canClear { askClear() } else { feedback = tr("List already empty") }
                return
            }
            if inputMode == nil, let meeting = try MeetingCommand.parse(draft) {
                try changeMeeting(meeting, submitted: true)
                return
            }
            if inputMode == nil, Command.requestsSummary(draft) {
                guard board.isMeeting else { throw Problem(tr("Start a meeting first.")) }
                loadDraft(drafts.popLast() ?? ("", nil, nil))
                meetingHub()
                return
            }
            var action = try inputMode?.action(draft) ?? Command.parse(draft)
            if case let .attributed(nil, person, text) = action, let pinned = protectID {
                action = .attributed(pinned, person, text)
            }
            if case .note(nil, let text) = action {
                if let pinned = protectID { action = .note(pinned, text) }
                else if board.current == nil && !draft.trimmed.hasPrefix("=") { action = .create(text, focus: true) }
            }
            if action.implicitTarget && protectID != board.current?.id {
                throw Problem(tr("Focus changed. Specify a task ID."))
            }
            let restoring = clearUndo
            try perform(action)
            if case .undo = action, restoring { leaveInput(); return }
            if case .handoff = action { navigate(.board) }
            if case .back = action { navigate(.board) }
            if case .create = action { memberFilter = nil; navigate(.board) }
            if case .delegate = action { navigate(.board) }
            if case .set(_, .focus, _) = action { navigate(.board) }
            finishQuick()
        } catch { warning = error.localizedDescription; focusField(select: false) }
    }

    private func resetSkydive() {
        skydiveWatcher.reset()
        skydiveStatus = .off
        skydiveListeningSeconds = 0
        skydiveSilentAlert = false
    }

    private func updateSkydive(at date: Date, idle: TimeInterval) {
        guard appearance.skyWatch else {
            if skydiveStatus != .off { resetSkydive() }
            return
        }
        skydiveWatcher.update(enabled: appearance.skyWatch, at: date, idle: idle, idleStopThreshold: appearance.skyIdleStop)
        let status = skydiveWatcher.status
        if skydiveStatus != status || skydiveWatcher.listeningSince == date {
            if status == .listening { voiceCues.silence() }
            skydiveStatus = status
            skydiveSilentAlert = false
        }
        let seconds = skydiveWatcher.listeningSince.map { max(0, Int(date.timeIntervalSince($0))) } ?? 0
        if skydiveListeningSeconds != seconds { skydiveListeningSeconds = seconds }
        // The mic could pick up a spoken warning. Alert visually, once per
        // listening episode, and never use speech while Skydive is listening.
        if !skydiveSilentAlert && skydiveWatcher.silentListeningSeconds >= 60 { skydiveSilentAlert = true }
    }

    func stopSkydiveNow() {
        guard !isTesting, !privacyCover, showSkydiveBadge else { return }
        if !skydiveWatcher.stopListening() { warning = tr("Couldn’t stop Skydive. Check its window.") }
    }

    private func cue(_ phrase: String) {
        let allowed = appearance.voice && !board.isMeeting && skydiveStatus != .listening &&
            !privacyCover && !isTesting && page != .meeting && Date() >= protectUntil
        voiceCues.speak(phrase, language: appearance.language, allowed: allowed)
    }

    func codexDidFinish() {
        if codexWindow?.isVisible != true { cue(tr("Codex answer ready")) }
    }

    func clock() {
        guard ready, !isTesting else { return }
        let date = Date()
        let idle = WindowTracker.idle
        updateSkydive(at: date, idle: idle)
        if !board.isMeeting, weekly != nil, Int(date.timeIntervalSince1970) >= nextWeekAttempt { scheduleWeek() }
        do { try store.sample(at: date, idle: idle, skydive: skydiveStatus) }
        catch { warning = error.localizedDescription }
        guard dialog == nil else { return }
        if board.items.contains(where: { $0.phase == .away }) || date.timeIntervalSince(now) > 12 { now = date }
        do {
            try checkTime(date)
            if let report = sessionReport {
                if report.liveID != store.session?.id { refreshSessions() }
                else if let live = store.session {
                    sessionReport = report.updating(live.snapshot(at: date))
                }
            }
            if !board.isMeeting, !hintsDisabled, page == .board, guidePanel == nil, !inputIsActive,
               !privacyCover, Date() >= protectUntil {
                if let id = tracker.update(board, at: date) { suggestion = id }
                else if let id = suggestion, !tracker.stillMatches(id) { suggestion = nil }
            }
        } catch { warning = error.localizedDescription }
    }

    private func checkTime(_ date: Date) throws {
        var change = Change(store.saved, at: date, source: "Timer")
        // A discussion can continue for a long time without keyboard activity.
        // QA supplies its own timeline. A real idle Mac must not insert a
        // synthetic break into a scripted return or a batch test.
        change.tick(idle: board.isMeeting || isTesting ? 0 : WindowTracker.idle)
        if !change.events.isEmpty {
            try store.commit(change)
            publish()
            if let id = change.events.first(where: { $0.action == "Lost focus" })?.item {
                cue(tr("Return to task #{0}", id))
            }
        }
    }

    func act(_ action: Action) {
        do { try perform(action) } catch { warning = error.localizedDescription }
    }

    func link(_ item: Item) {
        guard !board.isMeeting, !privacyCover, board.items.contains(item) else { return }
        do { try perform(.link(item.id, item.window == nil ? try tracker.bindFront() : nil)) }
        catch { warning = error.localizedDescription }
    }

    @discardableResult
    private func retry(_ actions: [Action], needsFocus: Bool) -> RetryWindow.Key {
        let key = RetryWindow.Key(actions, on: board, needsFocus: needsFocus)
        repeated = retries.previous(key, at: ProcessInfo.processInfo.systemUptime)
        // A real switch back (1 → 2 → 1) or a revised status is not a retry.
        if repeated?.revision != revision, actions.contains(where: {
            switch $0 {
            case .note, .attributed, .delegate, .create(_, false): return false
            default: return true
            }
        }) { repeated = nil }
        if let prior = repeated {
            warning = nil
            feedback = tr("Already saved · ") + prior.message
            lastReceipt = feedback
        }
        return key
    }

    private func record(_ key: RetryWindow.Key?, _ change: Change, ids: [Int]) {
        lastReceipt = feedback
        guard let key else { retries = RetryWindow(); return }
        let success = RetryWindow.Success(time: ProcessInfo.processInfo.systemUptime, message: feedback, ids: ids,
                                          lastID: change.events.last?.item, revision: store.saved.revision ?? 0)
        retries.record(key, success: success)
        // Implicit handoffs can be retried from the new focus. Consecutive
        // /back commands deliberately unwind different levels of the stack.
        if key.focus != nil, key.focus != change.saved.board.current?.id, !key.actions.contains(.back(nil)) {
            let after = RetryWindow.Key(key.actions, on: change.saved.board, needsFocus: true)
            retries.record(after, success: success)
        }
    }

    private func performBatch(_ commands: SkyBatch, source: String, op: Store.OperationKey? = nil,
                              checkedRevision: Bool = false) throws -> (count: Int, ids: [Int]) {
        repeated = nil
        let key = op == nil ? retry(commands.lines.map(\.action), needsFocus: commands.needsOriginalFocus) : nil
        if let repeated { return (0, repeated.ids) }
        let date = Date()
        if op == nil && !checkedRevision { try checkTime(date) }
        var change = Change(store.saved, at: date, source: source)
        try change.apply(commands)
        let count = commands.lines.count
        let ids = try commitCommands(change, count: count, key: key, op: op)
        if commands.lines.contains(where: { line in
            switch line.action {
            case .delegate, .assign, .create: return true
            default: return false
            }
        }) { memberFilter = nil }
        publish()
        return (count, ids)
    }

    private func commitCommands(_ change: Change, count: Int, key: RetryWindow.Key?, op: Store.OperationKey?) throws -> [Int] {
        var seen = Set<Int>()
        let ids = change.events.compactMap(\.item).filter { seen.insert($0).inserted }
        let message: String
        if count == 1, let event = change.events.last {
            message = receipt(event)
        } else {
            let numbers = ids.prefix(5).map { tr("#{0}", $0) }.joined(separator: ", ")
            message = tr("Saved {0}/{1}", count, count) + (numbers.isEmpty ? "" : " · \(numbers)") + (ids.count > 5 ? " …" : "")
        }
        let write = op.map { operation -> Store.ReceiptWrite in
            let payload = StoredReceipt(op: operation.id, revision: (change.saved.revision ?? 0) + 1, applied: count,
                                        changedIDs: ids, lastID: change.events.last?.item, receipt: message)
            return (operation.id, operation.bodyHash, payload)
        }
        try store.commit(change, op: write)
        warning = nil
        summaryCopied = false
        feedback = message
        if op == nil { record(key, change, ids: ids) }
        else { lastReceipt = feedback }
        return ids
    }

    private func receipt(_ event: Entry) -> String {
        guard let id = event.item else { return event.displayAction }
        let action = event.actionKey == "Note" ? tr("Recorded") : event.displayAction
        return tr("#{0} · ", id) + action
    }

    @discardableResult
    private func perform(_ action: Action, source: String = "Panel", op: Store.OperationKey? = nil,
                         checkedRevision: Bool = false) throws -> [Int] {
        repeated = nil
        if case .undo = action, store.canRestoreClear {
            let typedRestore = skyMode && source == "Sky" && Command.isUndo(skyDraft.trimmed)
            if !skyDraft.isEmpty, !typedRestore, !(beforeClear?.3 ?? "").isEmpty {
                throw Problem(tr("Save the new Sky draft elsewhere and empty the field before restoring."))
            }
            try store.restoreClear(op: op)
            if let (savedInput, stack, folded, skyText, pinned) = beforeClear {
                let unsent = currentDraft
                if skyDraft.isEmpty || typedRestore {
                    skyDraft = skyText
                    skyPinned = pinned
                }
                drafts = stack
                lastDraft = folded
                loadDraft(savedInput)
                if !unsent.0.isEmpty && !(unsent.2 == nil && Command.isUndo(unsent.0.trimmed)) {
                    if !draft.isEmpty { drafts.append(currentDraft) }
                    loadDraft(unsent)
                }
            }
            beforeClear = nil
            warning = nil
            retries = RetryWindow()
            feedback = tr("Restored")
            lastReceipt = feedback
            page = .board
            publish()
            return []
        }
        var key: RetryWindow.Key?
        if case .undo = action { key = nil }
        else if op == nil {
            key = retry([action], needsFocus: action.implicitTarget)
            if let repeated { return repeated.ids }
        }
        let date = Date()
        if op == nil && !checkedRevision { try checkTime(date) }
        var change = Change(store.saved, at: date, source: source)
        try change.apply(action)
        let ids = try commitCommands(change, count: 1, key: key, op: op)
        if case .undo = action { retries = RetryWindow() }
        if case let .delegate(person, _) = action, memberFilter != nil {
            memberFilter = try? change.saved.board.participant(person)
        }
        if case .assign = action { memberFilter = nil }
        publish()
        return ids
    }

    func publish() {
        if board.meetingID != store.saved.board.meetingID {
            voiceCues.silence()
            resetSkydive()
            closeCodex()
        }
        if board.current?.id != store.saved.board.current?.id { suggestion = nil }
        board = store.saved.board
        if weekly != store.week {
            weekGeneration = UUID()
            weekly = store.week
            weekError = nil
            nextWeekAttempt = 0
        }
        if board.isMeeting { showingWeek = false }
        if let id = suggestion, !board.items.contains(where: {
            $0.id == id && $0.window != nil && [.ready, .lost, .away].contains($0.phase)
        }) { suggestion = nil }
        refreshDetails()
        if sessionReport != nil { refreshSessions() }
        revision = store.saved.revision ?? 0
        if let memberFilter, !board.participants.contains(memberFilter) { self.memberFilter = nil }
        events = store.journal
        now = Date()
        clearUndo = store.canRestoreClear
        if !clearUndo { beforeClear = nil }
        canUndo = clearUndo || store.saved.previous != nil
        refreshTooltip()
        layout()
    }

    private func refreshTooltip() {
        let n = privacyCover || Date() < protectUntil ? 0 : board.items.filter { $0.phase == .lost }.count
        status?.button?.title = n == 0 ? "" : " \(n)"
        status?.button?.toolTip = tr("Threadbar · {0}\n{1} · Input. Right-click for menu.", board.isMeeting ? tr("Meeting") : tr("Personal tasks"), combo)
    }

    func request(_ req: Request) throws -> Reply {
        var reply = Reply()
        let method = req.commandMethod
        // The cover also protects state, history, stats and cached receipts.
        // Handle hooks below so a covered hook still gets its ignored response.
        if privacyCover && !["status", "settings", "rules", "instructions", "show", "hide", "guide", "input", "hook"].contains(method) {
            throw Problem(tr("Your personal list is hidden while sharing."))
        }
        var operation: Store.OperationKey?
        if method == "run" || method == "batch" {
            let text = req.text ?? ""
            if method == "run" {
                try Command.validateWriteOptions(text, op: req.op, expectedRev: req.expectedRev)
            }
            let decision = try store.prepareWrite(method: method, text: text, op: req.op, expectedRev: req.expectedRev)
            switch decision {
            case .duplicate(let cached):
                return Reply(current: board.current?.id, lastID: cached.lastID, applied: cached.applied,
                             changedIDs: cached.changedIDs, receipt: cached.receipt, duplicate: true,
                             receiptRevision: cached.revision, revision: revision, op: cached.op)
            case .revisionConflict(let current):
                return Reply(ok: false, error: "rev_conflict", current: board.current?.id, revision: current, conflictRev: current)
            case .apply(let key):
                operation = key
                reply.op = key?.id
            }
            guard dialog == nil else { throw Problem(tr("Finish the open dialog in Threadbar.")) }
        }
        switch method {
        case "hook":
            let result = try store.receiveHook(event: req.event, id: req.id, threadID: req.threadID, turnID: req.turnID,
                                               subagentID: req.subagentID, privacyCover: privacyCover)
            // Hooks never receive the general status envelope, instructions or task data.
            switch result {
            case .ignored: return Reply(hookApplied: false)
            case .duplicate: return Reply(duplicate: true, hookApplied: false)
            case .applied: publish()
            case .readOnly: break
            }
            return Reply(current: board.current?.id, revision: revision, hookApplied: true)
        case "resume":
            reply.resume = try resumeCard(since: req.since)
        case "state":
            reply.items = board.ordered.map { item in
                var safe = item
                safe.window = nil
                safe.supersededNote = nil
                return safe
            }
        case "summary":
            guard let recap = try board.recap(notes: store.meetingNotes()) else { throw Problem(tr("No active meeting.")) }
            reply.summary = recap
        case "instructions": reply.instructions = instructions
        case "rules": reply.instructions = skyRules
        case "settings":
            reply.appearance = appearance
            reply.styleCommand = appearance.command
        case "today":
            guard !board.isMeeting, !privacyCover else { throw Weekly.invalid }
            reply.context = board.today(events)
        case "week", "week-import", "week-refresh":
            guard !board.isMeeting, !privacyCover else { throw Weekly.invalid }
            if req.method == "week-import" {
                try store.importWeek(req.text ?? "")
                weekGeneration = UUID()
                weekly = store.week
                weekError = nil
                nextWeekAttempt = 0
            } else if req.method == "week-refresh" {
                try refreshWeek()
            }
            if req.method == "week" { reply.week = weekly }
            reply.weekThrough = weekly?.through
            reply.cardCount = weekly?.cards.count
            reply.refreshing = refreshingWeek
            reply.refreshError = weekError
        case "context":
            guard !privacyCover else { throw Problem(tr("Your personal list is hidden while sharing.")) }
            if let id = req.id, !board.items.contains(where: { $0.id == id }) { throw Problem(tr("Task #{0} does not exist.", id)) }
            reply.context = board.handoff(task: req.id, weekly: store.week, journal: events)
        case "codex-send", "codex-read", "codex-cancel", "codex-ack", "codex-steer":
            reply.codex = try codex.exchange(req)
            return reply
        case "status": break
        case "stats":
            reply.stats = try store.sessions(limit: min(200, max(0, req.limit ?? 30)))
        case "history":
            let limit = min(200, max(1, req.limit ?? 30))
            if let id = req.id { reply.events = try store.scopedHistory(id, limit: limit) }
            else { reply.events = Array(events.reversed().prefix(limit)) }
        case "batch":
            let result = try performBatch(SkyBatch(req.text ?? ""), source: "API", op: operation, checkedRevision: req.expectedRev != nil)
            reply.applied = result.count
            reply.changedIDs = result.ids
            reply.lastID = repeated?.lastID ?? events.last?.item
            reply.receipt = feedback
        case "run":
            if let line = req.text, line.trimmed.hasPrefix(";") {
                repeated = nil
                let opened = try styleCommand(line)
                reply.appearance = appearance
                reply.styleCommand = appearance.command
                if !opened { reply.receipt = feedback }
                break
            }
            guard !Command.requestsClear(req.text ?? "") else { throw Problem(tr("Clearing requires confirmation in the panel.")) }
            if req.text?.trimmed.lowercased() == "/stats" { reply.stats = try store.sessions(limit: 30); break }
            if Command.requestsResume(req.text ?? "") {
                reply.resume = try resumeCard(since: req.since)
                break
            }
            if Command.requestsContext(req.text ?? "") {
                guard !privacyCover else { throw Problem(tr("Your personal list is hidden while sharing.")) }
                reply.context = board.handoff(weekly: store.week, journal: events)
                break
            }
            if Command.requestsSummary(req.text ?? "") {
                guard let recap = try board.recap(notes: store.meetingNotes()) else { throw Problem(tr("No active meeting.")) }
                reply.summary = recap
                break
            }
            if let meeting = try MeetingCommand.parse(req.text ?? "") {
                try changeMeeting(meeting)
                if meeting == .end { reply.visible = false; return reply }
                break
            }
            let action = try Command.parse(req.text ?? "")
            let ids = try perform(action, source: "API", op: operation, checkedRevision: req.expectedRev != nil)
            reply.applied = repeated == nil ? 1 : 0
            reply.changedIDs = ids
            reply.receipt = feedback
            if case .undo = action { break }
            reply.lastID = repeated?.lastID ?? events.last?.item
        case "guide":
            guard dialog == nil else { throw Problem(tr("A Threadbar dialog is open.")) }
            openGuide()
        case "show": navigate(.board); show()
        case "hide": hide()
        case "input": quickInput()
        default: throw Problem(tr("Unknown API method."))
        }
        if privacyCover {
            reply.visible = panel.isVisible
            return reply
        }
        if reply.receipt != nil {
            reply.duplicate = repeated != nil
            reply.receiptRevision = repeated?.revision ?? revision
        }
        reply.canRestoreClear = store.canRestoreClear
        reply.language = appearance.language.rawValue
        reply.revision = revision
        reply.undoDepth = undoDepth
        reply.compact = compact
        reply.meetingID = board.meetingID
        reply.members = board.members
        reply.meetingHotkey = key.meetingShortcut
        reply.skyMode = skyMode
        reply.skyHotkey = key.skyShortcut
        reply.hasDraft = hasPendingInput || !drafts.isEmpty
        reply.current = board.current?.id
        reply.delay = board.delay
        reply.hotkey = combo
        reply.visible = panel.isVisible || guidePanel != nil
        reply.guideVisible = guidePanel != nil
        reply.guideHotkey = guideShortcut
        reply.editing = inputIsActive
        return reply
    }

    var inputKeys: String {
        if combo.isEmpty { return tr("Input field") }
        return combo.contains("⌘") ? "Ctrl+Shift+Cmd+Space" : "Ctrl+Shift+Space"
    }

    // One reference for the clipboard, read-only API and standalone guide.
    var skyRules: String { rules(for: .skydive) }
    private func rules(for preset: AgentPreset) -> String {
        preset.rules.replacingOccurrences(of: "Ctrl+Shift+S ", with: skyKeys + " ")
            .replacingOccurrences(of: "Ctrl+Shift+/", with: guideShortcut.isEmpty ? "/help" : "Ctrl+Shift+/")
    }
    @objc func copyRules() { copyPreset(.skydive) }

    func copyPreset(_ preset: AgentPreset) {
        clipboard.clearContents()
        guideContextDone = false
        guideCopyDone = false
        copiedPreset = clipboard.setString(rules(for: preset), forType: .string) ? preset : nil
        feedback = copiedPreset != nil ? tr("Copied") : tr("Copy failed")
    }

    var instructions: String {
        let team = board.members.map { tr("Current meeting · {0}. Use the actual names of participants.\n\n", $0.joined(separator: ", ")) } ?? ""
        return team + Instructions.reference(example: board.members?[1] ?? "Sam")
            .replacingOccurrences(of: "Ctrl+Shift+Space", with: inputKeys)
            .replacingOccurrences(of: "Ctrl+Shift+S ", with: skyKeys + " ")
            .replacingOccurrences(of: "Ctrl+Shift+M", with: key.meetingShortcut.isEmpty ? tr("meeting button") : key.meetingShortcut)
            .replacingOccurrences(of: "Ctrl+Shift+/", with: guideShortcut.isEmpty ? "/help" : "Ctrl+Shift+/")
    }

    @objc func copyInstructions() {
        clipboard.clearContents()
        guideContextDone = false
        copiedPreset = nil
        guideCopyDone = clipboard.setString(instructions, forType: .string)
        feedback = guideCopyDone ? tr("Copied") : tr("Copy failed")
    }
}


extension Driver {
    @objc func meetingHub() {
        guard ready, dialog == nil else { return }
        voiceCues.silence()
        if page == .meeting, guidePanel == nil, panel.isVisible, !privacyCover { leaveMeetingHub(); return }
        if privacyCover { panel.orderOut(nil); privacyCover = false }
        meetingReturnHidden = !(guidePanel?.sidebarWasVisible ?? panel.isVisible)
        warning = nil
        summaryCopied = false
        if !board.isMeeting {
            do { recents = try store.recentMeetings() } catch { warning = error.localizedDescription }
        }
        leaveInput(keepVisible: false)
        navigate(.meeting)
        panel.becomesKeyOnlyIfNeeded = false
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.makeKeyAndOrderFront(nil)
    }

    func leaveMeetingHub() {
        if meetingReturnHidden || Date() < protectUntil { hide() }
        navigate(.board)
        warning = nil
        if skyMode && panel.isVisible { focusField(select: false) }
        else { leaveInput() }
    }

    func beginMeeting(_ members: [String]) {
        do { try changeMeeting(.start(members)) } catch { warning = error.localizedDescription }
    }

    func resumeMeeting(_ id: UUID) {
        do { try store.switchList(to: id); presentList() } catch { warning = error.localizedDescription }
    }

    func finishMeeting() {
        do { try changeMeeting(.end) } catch { warning = error.localizedDescription }
    }

    private func changeMeeting(_ command: MeetingCommand, submitted: Bool = false) throws {
        switch command {
        case let .start(names): try store.startMeeting(names)
        case .end: try store.switchList(to: nil)
        }
        if submitted {
            if skyMode { resetSkyDraft() }
            else { loadDraft(drafts.popLast() ?? ("", nil, nil)) }
        }
        presentList()
    }

    private func presentList() {
        let wasVisible = panel.isVisible || guidePanel != nil
        // Hide before any personal view is restored during a screen share.
        hide()
        panel.undoManager?.removeAllActions()
        pendingInputs[board.meetingID] = ((currentDraft, drafts, lastDraft, skyDraft, skyPinned), beforeClear)
        let held = pendingInputs.removeValue(forKey: store.saved.board.meetingID)
        drafts = held?.0.1 ?? []
        lastDraft = held?.0.2
        beforeClear = held?.1
        loadDraft(held?.0.0 ?? ("", nil, nil))
        skyDraft = held?.0.3 ?? ""
        skyPinned = held?.0.4
        if !store.saved.board.isMeeting {
            skyMode = false
            protectUntil = Date().addingTimeInterval(60)
        } else { privacyCover = false; protectUntil = .distantPast }
        lastReceipt = ""
        suggestion = nil
        meetingNotes = [:]
        armedQuickReturn = false
        tracker.reset()
        field?.stringValue = draft
        warning = nil
        feedback = ""
        memberFilter = nil
        summaryCopied = false
        recents = []
        page = .board
        compact = false
        publish()
        if wasVisible && board.isMeeting {
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.orderFrontRegardless()
            if skyMode { focusField(select: false) }
        }
    }

    func askOwner(_ item: Item) {
        guard board.isMeeting else { return }
        leaveInput(keepVisible: false)
        warning = nil
        dialog = .owner(item.id)
        panel.makeKeyAndOrderFront(nil)
    }

    func assign(_ id: Int, to person: String?) {
        do { try perform(.assign(id, person)); dismissDialog() }
        catch { warning = error.localizedDescription }
    }

    func copySummary() {
        guard let summary = recap else { return }
        clipboard.clearContents()
        summaryCopied = clipboard.setString(summary, forType: .string)
    }
}
