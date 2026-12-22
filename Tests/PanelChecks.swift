import AppKit
import Foundation
import SwiftUI
import Carbon.HIToolbox

private extension NSTextView {
    func checkInk(_ token: String, _ expected: CommandInk?) throws {
        let range = (string as NSString).range(of: token)
        guard range.location != NSNotFound, let layout = layoutManager else { throw Problem("Missing token \(token)") }
        let color = expected.map { NSColor($0.color) }
        for index in range.location..<NSMaxRange(range) {
            let actual = layout.temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor
            guard actual == color else { throw Problem("Unexpected command color for \(token) at \(index) · \(String(describing: actual))") }
        }
    }
}

extension Driver {
    var testedWindow: NSWindow { if let codexWindow { return codexWindow }; if let guidePanel { return guidePanel }; return panel }

    func snapshot(_ name: String, around input: NSView? = nil) throws {
        guard let view = testedWindow.contentView else { throw Problem("missing content") }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        var bounds = view.bounds
        if let input {
            let row = input.convert(input.bounds, to: view).insetBy(dx: 0, dy: -46)
            bounds = bounds.intersection(NSRect(x: 0, y: row.minY, width: bounds.width, height: row.height)).integral
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { throw Problem("missing bitmap") }
        view.cacheDisplay(in: bounds, to: rep)
        let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/\(name).png")
        try rep.representation(using: .png, properties: [:])!.write(to: file)
        print("✓ saved \(file.lastPathComponent) \(rep.pixelsWide) × \(rep.pixelsHigh)")
    }

    func dispatchHotkey(_ id: UInt32 = 1) throws {
        var event: EventRef?
        guard CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(),
                          0, &event) == noErr, let event else { throw Problem("CreateEvent") }
        defer { ReleaseEvent(event) }
        var identifier = EventHotKeyID(signature: 0x54484252, id: id)
        guard SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                MemoryLayout<EventHotKeyID>.size, &identifier) == noErr,
              SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr else { throw Problem("hotkey event") }
    }

    // Exercise only the application's own test window, even if the personal board is open.
    func controls() -> [String: AnyObject] {
        var found = [String: AnyObject]()
        var visited = Set<ObjectIdentifier>()
        func walk(_ control: AnyObject) {
            guard visited.insert(ObjectIdentifier(control)).inserted else { return }
            if let id = control.accessibilityIdentifier?(), id.hasPrefix("threadbar.") {
                found[String(id.dropFirst("threadbar.".count))] = control
            }
            let children = control.accessibilityChildren?() ?? []
            for child in children { walk(child as AnyObject) }
            if let v = control as? NSView { v.subviews.forEach { walk($0) } }
        }
        walk(testedWindow)
        if let root = testedWindow.contentView { walk(root) }
        if found.count < 2 { print("AX nodes visited", visited.count, "root children", panel.contentView?.accessibilityChildren()?.count ?? -1) }
        return found
    }

    func press(_ key: String) throws {
        let exposed = controls()
        guard let button = exposed[key] as? NativeAction.Control, button.image != nil || button.imagePosition == .noImage else {
            throw Problem("Missing native control \(key) · \(String(describing: exposed[key]))")
        }
        guard button.accessibilityPerformPress() else {
            throw Problem("AXPress \(key) refused · enabled \(button.isEnabled) visible \(button.window?.isVisible == true) hidden \(button.isHiddenOrHasHiddenAncestor)")
        }
    }

    // Reproduce the README using the real panel and an empty QA database.
    // Backdate the sample events so the return button can use the normal clock.
    private func returnSteps() -> [() throws -> Void] {
        let switched = Date().addingTimeInterval(-240)
        let first = "Draft the launch email"
        let next = "Fix mobile sign-in"
        let note = "Add the demo link below the opening line."
        return [
            { [self] in
                guard isTesting, board.items.isEmpty, board.delay == 120 else { throw Problem("Expected fresh QA board") }
                var start = Change(store.saved, at: switched.addingTimeInterval(-540), source: "Panel")
                try start.apply(SkyBatch("! \(first)\n=\(note)\n+ \(next)"))
                try store.commit(start)
                var interrupt = Change(store.saved, at: switched, source: "Sky")
                try interrupt.apply(SkyBatch("#2 Check the redirect on a phone."))
                try store.commit(interrupt)
                publish()
                now = switched.addingTimeInterval(15)
                guard board.current?.id == 2, let prior = board.items.first,
                      prior.phase == .away, prior.switchedTo == next, prior.left == switched,
                      prior.deadline == switched.addingTimeInterval(120) else { throw Problem("Missing interrupted task") }
            },
            { [self] in
                try snapshot("return-switch")
                var timer = Change(store.saved, at: switched.addingTimeInterval(120), source: "Timer")
                timer.tick(idle: 0)
                try store.commit(timer)
                publish()
                guard let prior = board.ordered.first, prior.id == 1, prior.phase == .lost,
                      prior.switchedTo == next, board.current?.id == 2 else { throw Problem("Missing return reminder") }
            },
            { [self] in
                try snapshot("return-reminder")
                shrink()
            },
            { [self] in
                guard controls()["strip.lost"] != nil else { throw Problem("Missing strip reminder") }
                try snapshot("return-strip")
                shrink()
            },
            { [self] in
                try press("task.1.focus")
                guard board.current?.id == 1, board.current?.note == note,
                      board.items.last?.phase == .away, board.items.last?.switchedTo == first else {
                    throw Problem("Return failed to restore the note or track the next interruption")
                }
            },
            { [self] in
                try snapshot("return-resumed")
                navigate(.history(1))
            },
            { [self] in
                try snapshot("return-history")
                print("✓ switch, countdown, reminder, compact strip, one-click return and history")
            }
        ]
    }

    private func sessionSteps() -> [() throws -> Void] {
        let now = Date()
        var draft = ""
        func edit(_ offset: Int, _ text: String, source: String = "Sky") throws {
            var change = Change(store.saved, at: now.addingTimeInterval(Double(offset)), source: source)
            try change.apply(SkyBatch(text))
            try store.commit(change)
        }
        return [
            { [self] in
                guard isTesting, board.items.isEmpty else { throw Problem("Empty QA list required") }
                _ = try store.startMeeting(["Alex", "Sam"])
                try edit(-190000, "! Review launch schedule")
                try edit(-189000, "! Agree on the date")
                try store.endSession(at: now.addingTimeInterval(-188200))
                guard try store.meetingRollups().isEmpty else { throw Problem("Meeting statistics escaped scope") }
                try store.switchList(to: nil)
                try edit(-178000, "! Draft the launch email ;; + Fix mobile sign-in ;; + Review the demo ;; + Test the payment flow ;; + Plan the next sprint")
                try edit(-176300, "#2 Check the redirect")
                try edit(-175600, "#1 Add the demo link")
                try store.endSession(at: now.addingTimeInterval(-174600))
                try edit(-91400, "#4")
                try edit(-90800, "#5 Outline the milestones")
                try edit(-89600, "#4", source: "Panel")
                try store.endSession(at: now.addingTimeInterval(-88800))
                try edit(-8600, "#3")
                try edit(-7400, "#2")
                try edit(-6200, "#3")
                try store.endSession(at: now.addingTimeInterval(-5800))
                try edit(-3600, "#1 Add one sentence about sharing")
                try edit(-2310, "#2", source: "Panel")
                try edit(-1700, "#1 Confirm the demo link")
                try edit(-600, "/wait 1 >4 Check the receipt")
                publish()
                draft = "Keep my draft"
                draftChanged(draft)
                try press("stats")
            },
            { [self] in
                guard let report = sessionReport, report.count == 4, report.liveID != nil, meetingStats.count == 1,
                      report.summary.switches == 12, report.summary.returns == 8 else {
                    throw Problem("Session scope or totals · \(String(describing: sessionReport?.summary))")
                }
                try snapshot("sessions")
                try press("stats." + report.sessions[1].id.uuidString)
            },
            { [self] in
                try snapshot("session-detail")
                try press("stats.overall")
            },
            { [self] in
                try snapshot("sessions-overall")
                try press("stats.finish")
                guard sessionReport?.liveID == nil, board.current?.id == 4, draft == self.draft else { throw Problem("Session finish") }
                try applyStyle(";language en; theme paper")
            },
            { [self] in
                try snapshot("sessions-paper")
                try applyStyle(";language ru; theme paper")
            },
            { [self] in
                try snapshot("sessions-ru")
                try press("stats.close")
                guard guidePanel == nil, self.draft == draft else { throw Problem("Session draft restore") }
                try applyStyle(";language en; theme graphite")
                draftChanged("/stats")
                submit()
            },
            { [self] in
                guard sessionReport?.count == 4, self.draft.isEmpty else { throw Problem("Statistics command") }
                try press("stats.close")
                print("✓ sessions · chart, history, global totals, meeting privacy, manual finish, draft and /stats")
            }
        ]
    }

    private func weekSteps() -> [() throws -> Void] {
        let t = Weekly.now
        let sample = Weekly(through: t, coverage: "Codex  ·  Antigravity  ·  ChatGPT  ·  Gemini", cards: [
            .init(id:"design", title:"Design review", status:.check, at:t, summary:"The compact layout is ready. The narrowest display still needs a visual check.", next:"Check line heights and notes.", refs:["Codex · design","Graphify · Layout.swift"], task:1, original:"Design · Task panel"),
            .init(id:"color", title:"Launch palette", status:.waiting, at:t-3600, summary:"The team has two candidates. Both work on dark backgrounds.", next:"Check whether the team approved the new palette.", refs:["Antigravity · review","Gemini · design"], task:2, original:"Review · Colors"),
            .init(id:"demo", title:"Prepare a short demo", status:.next, at:t-7200, summary:"The launch script is ready. The recording needs a clean workspace and sample tasks.", next:"Record the return to a paused task.", refs:["ChatGPT · demo","Project Memory · script"]),
            .init(id:"data", title:"Validate the weekly report", status:.waiting, at:t-86000, summary:"Two data sources use different time zones. The report needs a single cutoff.", next:"Compare the totals at local midnight.", refs:["Codex · date","Gemini · review"], task:3, original:"Data · Check"),
            .init(id:"font", title:"Choose a typeface", status:.next, at:t-97000, summary:"The shortlist includes two fonts with tabular numbers. Both support six languages.", next:"Compare the timer in the compact strip.", refs:["ChatGPT · notes"], task:4, original:"Research · Fonts"),
            .init(id:"release", title:"Write release notes", status:.next, at:t-120000, summary:"The build is ready. The notes still need a short example of a focus switch.", next:"Use the design review and launch palette as the example.", refs:["Project Memory · release"]),
            .init(id:"feedback", title:"Read pilot feedback", status:.check, at:t-160000, summary:"Two early users mentioned the keyboard shortcut. The team has a proposed change.", next:"Check the new shortcut against macOS defaults.", refs:["Gemini · review"]),
            .init(id:"tests", title:"Check contrast", status:.next, at:t-190000, summary:"The light theme passed. Lower opacity may affect note visibility on bright backgrounds.", next:"Retest the smallest text on a white desktop.", refs:["Antigravity · contrast"], task:5, original:"Tests · Legibility"),
            .init(id:"notes", title:"Research notes", status:.reference, at:t-250000, summary:"The usability study and the latest interviews are now filed together.", next:"Review the findings before the next planning call.", refs:["ChatGPT · research"]),

        ])
        return [
            { [self] in
                try store.saveWeek(sample)
                publish()
                draftChanged("Unsent draft")
                try press("week")
            }, { [self] in
                guard showingWeek && guidePanel?.frame == GuideWindow.display?.frame else { throw Problem("weekly layout") }
                try snapshot("weekly")
                try press("week.today")
                let timeline = board.today(events)
                guard timeline.isEmpty ? guideMessage == tr("No activity today.") : clipboard.string(forType:.string) == timeline else {
                    throw Problem("weekly today action")
                }
                try press("week.context")
                guard clipboard.string(forType:.string)?.contains("The launch script") == true else { throw Problem("weekly context") }
                try press("week.refs.demo")
                guard clipboard.string(forType:.string)?.contains("Project Memory") == true else { throw Problem("weekly sources") }
                try press("week.web")
                guard clipboard.string(forType:.string) == Instructions.weekRequest else { throw Problem("weekly request") }
                try press("week.timer")
                try press("week.refresh")
                guard weekError != nil && weekly?.paused == true else { throw Problem("isolated refresh") }
                try press("week.add.demo")
            }, { [self] in
                guard board.current?.id == 1, board.items.count == 7, board.items.last?.weeklyKey == "demo" else { throw Problem("week queue") }
                try press("week.close")
            }, { [self] in
                guard !showingWeek && self.draft == "Unsent draft" else { throw Problem("week draft") }
                act(.undo)
                guard board.items.count == 6 else { throw Problem("weekly undo") }
                print("✓ weekly board · active ID, sources, prompt, isolated refresh, queue, undo and draft")
            }
        ]
    }

    func codexSteps() -> [() throws -> Void] {
        [
            { [self] in
                guard isTesting, board.current?.id == 1 else { throw Problem("Missing QA task") }
                try snapshot("codex-panel")
                try press("codex")
            },
            { [self] in
                guard codex.connection == "ready", let field = codexEditor, field.window == codexWindow else {
                    throw Problem("Codex input or isolated QA helper offline " + codex.status)
                }
                field.stringValue = #"{"id":"q1","q":"Where did I leave off?","ctx":"focus"}"#
                guard field.sendAction(field.action, to: field.target) else { throw Problem("Input action failed") }
            },
            { [self] in
                guard let frame = codex.selected, frame.state == "done", frame.a?.contains("Resume") == true,
                      board.current?.id == 1, codex.draft.isEmpty else { throw Problem("Codex reply " + codex.status) }
                try snapshot("codex-chat")
                try press("codex.copy")
                guard clipboard.string(forType: .string) == frame.json else { throw Problem("Copy mismatch") }
                try press("codex.ack")
                guard codex.selected?.ack == true else { throw Problem("No ACK") }
                try press("codex.stage")
                guard skyDraft == "#1", board.current?.id == 1, revision == frame.rev else { throw Problem("Stage must only preview") }
                skyDraftChanged("unsaved")
                codex.stage()
                guard skyDraft == "unsaved", codex.issue == "draft" else { throw Problem("Draft was overwritten") }
                skyDraftChanged("")
                exitSky()
                try press("codex.close")
                guard !codex.open, codex.count == 0 else { throw Problem("Retained private chat") }
                shrink()
            },
            { [self] in
                try snapshot("codex-strip")
                try press("codex")
            },
            { [self] in
                guard codex.connection == "ready", codex.count == 0 else { throw Problem("Reopen failed") }
                print("✓ Codex AX panel, editor, strip, copy, ACK and session teardown")
            }
        ]
    }

    func runChecks() {
        key.run = { [weak self] in self?.quickInput() }
        key.sky = { [weak self] in self?.toggleSky() }
        key.help = { [weak self] in self?.toggleGuide() }
        key.meeting = { [weak self] in self?.meetingHub() }
        combo = key.register()
        print("Hotkey · \(combo)")
        var preserved = Board()
        var previousEntries = [UUID]()
        var sidebarFrame = NSRect.zero
        let singleSteps: [() throws -> Void] = [
            { [self] in
                try snapshot("panel")
                guard !showTools else { throw Problem("hover default") }
                try press("appearance")
            },
            { [self] in
                guard editingAppearance, let guidePanel, guidePanel.frame == GuideWindow.display?.frame else {
                    throw Problem("appearance must open full-screen")
                }
                try snapshot("appearance")
                for lang in Language.allCases {
                    try press("settings.language." + lang.rawValue)
                    guard appearance.language == lang && L10n.language == lang else { throw Problem("language selection failed") }
                }
                try press("settings.language.es")
            },
            { [self] in
                try press("settings.rules")
                guard let value = clipboard.string(forType: .string), value == skyRules,
                      value.hasPrefix("[Threadbar]"), value.contains(";language es"), !value.contains(board.current!.title) else {
                    throw Problem("private localized rules")
                }
                try applyStyle(";language de; theme paper; width 490; size 120; radius 8")
            },
            { [self] in
                try snapshot("appearance-paper")
                try press("settings.copy")
                guard clipboard.string(forType:.string) == appearance.command else { throw Problem("copy appearance") }
                try press("settings.reset")
                guard appearance.language == .de && width == 408 else { throw Problem("reset changed language") }
                try press("settings.language.en")
                try press("settings.done")
            },
            { [self] in
                guard panel.isVisible, !showTools, appearance == Appearance() else { throw Problem("appearance did not reset") }
                draftChanged(";theme ocean; size 110")
                submit()
                guard draft.isEmpty && appearance.size == 110 && appearance.theme == .ocean && board.current?.id == 1 else {
                    throw Problem("quick input appearance")
                }
                try applyStyle(";language fr; theme paper; width 500; size 120; opacity 90; radius 6; icons all")
            },
            { [self] in
                try snapshot("panel-paper")
                guard abs(panel.frame.width - 600) < 1.1, abs(panel.alphaValue - 0.90) < 0.01,
                      showTools, appearance.light, let ax = controls()["appearance"] as? NativeAction.Control,
                      ax.accessibilityLabel() == "Apparence" else { throw Problem("resized, translated panel") }
                try applyStyle(";language en; reset")
                print("✓ local appearance, six languages, clipboard, size, themes and quick input")
                try press("tools")
                guard showTools else { throw Problem("persistent tools toggle") }
                guard board.current?.id == 1, field?.window == panel else { throw Problem("bootstrap") }
                hide()
            },
            { [self] in
                guard !panel.isVisible else { throw Problem("panel did not hide") }
                try dispatchHotkey()
            },
            { [self] in
                guard inputIsActive, let editor = field?.currentEditor() as? NSTextView else { throw Problem("hotkey focus: active=\(NSApp.isActive), key=\(panel.isKeyWindow), field=\(field != nil), editor=\(field?.currentEditor() != nil), responder=\(String(describing: panel.firstResponder))") }
                let sample = "/pause 1 ;; #3 ;; @2 📎"
                editor.insertText(sample, replacementRange: editor.selectedRange())
                try editor.checkInk("/pause 1", .pause)
                try editor.checkInk(" ;; ", nil)
                try editor.checkInk("#3", .focus)
                try editor.checkInk("@2 📎", .note)
                try snapshot("quick-colors", around: field)
                guard draft == sample, editor.selectedRange() == NSRange(location: sample.utf16.count, length: 0) else {
                    throw Problem("Quick input text or selection changed")
                }
                editor.insertText("plain ;; #3", replacementRange: NSRange(location: 0, length: sample.utf16.count))
                try editor.checkInk("#3", nil)
                editor.selectAll(nil)
                editor.insertText("#3 Check result", replacementRange: editor.selectedRange())
                try editor.checkInk("#3 Check result", .focus)
                print("✓ quick batch colors, neutral separators, live replacement and caret")
                let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                             isARepeat: false, keyCode: 36)!
                panel.sendEvent(enter)
            },
            { [self] in
                guard board.current?.id == 3, board.current?.note == "Check result" else { throw Problem("field submit · id \(board.current?.id ?? 0) · draft \(draft) · error \(warning ?? "-") · editor \(field?.stringValue ?? "-")") }
                guard events.filter({ $0.detail == "Check result" }).count == 1 else { throw Problem("duplicate submit") }
                var fake = board
                let target = WindowLink(bundle: "test", title: "Linked project")
                let tracker = WindowTracker()
                let now = Date()
                fake.items[1].window = target
                guard tracker.sample(target, fake, at: now) == nil,
                      tracker.sample(target, fake, at: now.addingTimeInterval(59)) == nil,
                      tracker.sample(target, fake, at: now.addingTimeInterval(60)) == 2,
                      tracker.sample(target, fake, at: now.addingTimeInterval(61)) == nil else { throw Problem("window debounce") }
                fake.items[1].phase = .paused
                _ = tracker.sample(nil, fake, at: now)
                _ = tracker.sample(target, fake, at: now)
                guard tracker.sample(target, fake, at: now.addingTimeInterval(62)) == nil else { throw Problem("window pause") }
                print("✓ opt-in window matching, dwell, intentional pause")
                print("✓ hotkey callback → field → Return → focus and note")
                try snapshot("switch")
                let result = try request(Request(method: "run", text: "@2 Link", id: nil, limit: nil))
                guard result.current == 3, board.items[1].note == "Link" else { throw Problem("API note") }
                var change = Change(store.saved, at: Date().addingTimeInterval(123), source: "Timer")
                change.tick(idle: 0)
                try store.commit(change)
                publish()
                guard board.ordered.first?.phase == .lost else { throw Problem("timer") }
            },
            { [self] in
                try snapshot("reminder")
                act(.set(1,.focus,""))
                act(.set(3,.waiting,""))
                navigate(.history(1))
            },
            { [self] in
                try snapshot("history")
                sidebarFrame = panel.frame
                previousEntries = events.map(\.id)
                draftChanged("Keep the draft")
                try press("help")
            },
            { [self] in
                guard let guidePanel, guidePanel.isVisible, !panel.isVisible,
                      guidePanel.frame == GuideWindow.display?.frame else { throw Problem("not full screen") }
                try snapshot("help")
                let keys = controls()
                for key in ["instructions","rules","guide.tools","guide.notes","guide.hints","guide.history","guide.archive","position","quit","guide.input","guide.sky","guide.context","guide.close","guide.board","guide.apply","guide.delay.300"] {
                    guard keys[key] != nil else { throw Problem("missing guide control \(key)") }
                }
                try press("rules")
                guard guideRulesDone, clipboard.string(forType: .string) == skyRules, skyRules.contains("8."), skyRules.contains("Codex"), skyRules.contains("Cmd+Enter") else { throw Problem("short rules") }
                let commands = keys.keys.filter { $0.hasPrefix("guide.command.") }
                guard commands.count == 38, keys["guide.command.Codex"] != nil, keys["guide.command.#3 text"] != nil,
                      keys["guide.command./wait 3 >7"] != nil else { throw Problem("AX command labels missing: \(commands.count)") }
                for command in commands {
                    guard let label = keys[command] as? NSTextField,
                          label.accessibilityValue() == label.stringValue,
                          label.accessibilityLabel()?.isEmpty == false else { throw Problem("missing AX value for \(command)") }
                }
                guard let handoff = keys["guide.command./wait 3 >7"] as? NSTextField,
                      handoff.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == NSColor(CommandInk.wait.color),
                      handoff.attributedStringValue.attribute(.foregroundColor, at: 8, effectiveRange: nil) as? NSColor == NSColor(CommandInk.focus.color)
                else { throw Problem("Guide handoff colors") }
                print("✓ 38 accessible command examples including focus with a note and handoff")
                // Simulate the available content area at a lower display resolution.
                let preview = NSHostingView(rootView: Guide(app: self))
                preview.sizingOptions = []
                guidePanel.setFrame(NSRect(x: 0, y: 0, width: 1280, height: 752), display: true)
                guidePanel.contentView = preview
            },
            { [self] in
                guard let guidePanel else { throw Problem("guide disappeared") }
                try snapshot("help-small")
                let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: guidePanel.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                    isARepeat: false, keyCode: 53)!
                guidePanel.sendEvent(event)
                guard self.guidePanel == nil, panel.isVisible, panel.frame == sidebarFrame, page == .history(1),
                      draft == "Keep the draft", previousEntries == events.map(\.id) else { throw Problem("guide restoration") }
                draftChanged("")
                navigate(.board)
                shrink()
                print("✓ full-screen help on built-in display, native controls, Esc restores sidebar, page, event list and draft")
            },
            { [self] in
                try snapshot("small")
                try press("help")
            },
            { [self] in
                try press("guide.delay.300")
                guard board.delay == 300 else { throw Problem("guide settings") }
                guideDelay(120)
                guard board.delay == 120 else { throw Problem("guide custom delay") }
                try press("guide.input")
            },
            { [self] in
                guard inputIsActive else { throw Problem("reopen from compact mode") }
                print("✓ compact → hotkey callback → field")
                _ = try request(Request(method: "run", text: "/pause 1", id: nil, limit: nil))
                guard board.current == nil else { throw Problem("pause command") }
                try snapshot("paused")
                print("✓ API and timer transitions")
                leaveInput()
                act(.set(1, .focus, ""))
            },
            { [self] in
                let buttons = controls()
                let commands = Phase.manual.map(\.rawValue) + TextTool.allCases.map(\.rawValue) + ["handoff", "history", "rename", "link", "context"]
                for id in [1,2,3] {
                    let missing = commands.filter { buttons["task.\(id).\($0)"] == nil }
                    guard missing.isEmpty else { throw Problem("Missing task icons \(missing) in \(buttons.keys.sorted().prefix(30))") }
                }
                guard ["clear","archive","undo","delay","history","help","new","add","quickInput","submit"].allSatisfy({ buttons[$0] != nil }) else { throw Problem("missing global buttons") }
                for tool in TextTool.allCases {
                    let action = try InputMode.write(2, tool).action("Saved")
                    var test = Change(store.saved, at: Date(), source: "Icon")
                    try test.apply(action)
                    guard test.saved.board.items[1].note.contains("Saved"),
                          test.saved.board.current?.id == (tool == .focusNote ? 2 : 1) else { throw Problem("typed action \(tool)") }
                }
                try press("task.2.note")
            },
            { [self] in
                try snapshot("note")
                guard inputMode == .write(2, .note), inputIsActive else {
                    throw Problem("note mode · \(String(describing: inputMode)) · active \(NSApp.isActive) key \(panel.isKeyWindow) editor \(field?.currentEditor() != nil) field \(field != nil) warning \(warning ?? "none")")
                }
                guard let editor = field?.currentEditor() as? NSTextView else { throw Problem("Directed note editor") }
                editor.insertText("/clear", replacementRange: editor.selectedRange())
                try editor.checkInk("/clear", nil)
                submit()
                guard board.current?.id == 1, board.items[1].note == "/clear", dialog == nil else { throw Problem("literal note") }
            },
            { [self] in
                try press("task.2.handoff")
            },
            { [self] in
                guard dialog == .handoff(from: 1, to: 2) else { throw Problem("handoff dialog") }
                try snapshot("handoff")
                try press("transfer.waiting")
            },
            { [self] in
                guard board.current?.id == 2, board.items[0].phase == .waiting else { throw Problem("handoff status") }
                try press("task.1.done")
            },
            { [self] in
                guard board.items[0].phase == .done else { throw Problem("done icon") }
                navigate(.archive)
            },
            { [self] in
                guard controls()["task.1.rename"] != nil else { throw Problem("archive toolbar") }
                try snapshot("archive")
                navigate(.board)
                act(.delay(60))
                preserved = board
                previousEntries = events.map(\.id)
                draftChanged("Before clearing")
            },
            { [self] in try press("clear") },
            { [self] in
                guard dialog == .clear, board == preserved else { throw Problem("premature clear") }
                try snapshot("confirm")
                if let underlying = controls()["task.2.focus"] as? NativeAction.Control, underlying.isEnabled {
                    throw Problem("confirmation did not block underlying tasks")
                }
                try press("dialog.cancel")
            },
            { [self] in
                guard dialog == nil, board == preserved, events.map(\.id) == previousEntries, draft == "Before clearing" else { throw Problem("cancel changed data") }
                try press("clear")
            },
            { [self] in try press("clear.confirm") },
            { [self] in
                guard dialog == nil, board == Board(), draft.isEmpty, events.isEmpty, clearUndo else { throw Problem("clear confirmation") }
                try snapshot("empty")
                try press("clear.undo")
            },
            { [self] in
                guard board == preserved, events.map(\.id) == previousEntries, draft == "Before clearing", !clearUndo else { throw Problem("restore") }
                draftChanged("/clear")
                submit()
                guard dialog == .clear && board == preserved else { throw Problem("typed reset skipped confirmation") }
                escape()
                guard dialog == nil && board == preserved else { throw Problem("Esc") }
                print("✓ 18 actions per row via accessibility, literal note, handoff, archive, reset, cancel, undo, drafts, Esc")
                try press("task.2.rename")
            },
            { [self] in
                guard inputMode == .rename(2), inputIsActive else { throw Problem("repeat focus after clear and undo") }
                draftChanged("Changed name")
                submit()
                guard board.items[1].title == "Changed name" else { throw Problem("rename") }
                try press("task.2.report")
            },
            { [self] in
                guard inputMode == .write(2, .report), inputIsActive else { throw Problem("focus after rename") }
                draftChanged("Done")
                submit()
                guard board.items[1].note == "Agent report · Done" else { throw Problem("report") }
                print("✓ repeated input focus and directed edits")
                hide()
                try dispatchHotkey()
            },
            { [self] in
                guard inputIsActive else { throw Problem("immediate reopen after hide") }
                leaveInput()
                print("✓ immediate reopen and key field after hide")
                hide()
                try dispatchHotkey(2)
                guard guidePanel?.isVisible == true else { throw Problem("guide hotkey") }
                try dispatchHotkey(2)
                guard guidePanel == nil, !panel.isVisible else { throw Problem("hidden sidebar restored") }
                show()
                draftChanged("/help")
                submit()
                guard guidePanel?.isVisible == true else { throw Problem("guide command") }
                closeGuide()
                compose(.write(3, .note), text: "My draft")
                openGuide()
                try dispatchHotkey()
            },
            { [self] in
                guard inputIsActive, guidePanel == nil, draft.isEmpty, inputMode == nil else { throw Problem("guide to input") }
                draftChanged("@2 Separate entry")
                submit()
                guard draft == "My draft", inputMode == .write(3, .note), board.items[1].note == "Separate entry" else {
                    throw Problem("guide did not protect the directed draft")
                }
                escape()
                leaveInput()
                print("✓ help from hidden sidebar, typed /help, hotkey to quick input")
            }
        ]
        let steps: [() throws -> Void]
        let sessions = CommandLine.arguments.contains("--session-demo")
        let live = CommandLine.arguments.contains("--codex-live")
        let demo = live || sessions || CommandLine.arguments.contains("--return-demo")
        let testingCodex = CommandLine.arguments.contains("--codex")
        if live {
            steps = [
                { [self] in
                    guard isTesting, board.current?.title == "Design · Task panel" else { throw Problem("Expected QA board") }
                    try press("codex")
                },
                { [self] in
                    guard let field = codexEditor else { throw Problem("Missing input") }
                    field.stringValue = #"{"id":"q1","q":"Propose a /plan command for the next check on task 1. Answer briefly in English.","ctx":"focus"}"#
                    guard field.sendAction(field.action, to:field.target) else { throw Problem("Submit") }
                },
                { [self] in
                    guard let frame = codex.shown, frame.state == "done", frame.a != nil, frame.rev == revision else {
                        throw Problem("Codex failed " + (codex.shown?.error ?? codex.status))
                    }
                    try snapshot("codex-live")
                    print("✓ App → Codex → app ·",frame.ms ?? -1,"ms, no board changes")
                }
            ]
        } else if testingCodex {
            steps = codexSteps()
        } else if CommandLine.arguments.contains("--week-demo") {
            steps = weekSteps()
        } else if sessions {
            steps = sessionSteps()
        } else if demo {
            steps = returnSteps()
        } else if CommandLine.arguments.contains("--meeting-controls") {
            setStyle(";icons all")
            steps = meetingSteps()
        } else if CommandLine.arguments.contains("--sky-only") {
            steps = skySteps()
        } else {
            steps = (CommandLine.arguments.contains("--meetings-only") ? [] : singleSteps) + meetingSteps() + skySteps()
        }
        func finish(_ status: Int32) -> Never {
            closeCodex()
            server.stop()
            store.stop()
            try? FileManager.default.removeItem(at: Driver.qaFolder)
            exit(status)
        }
        let liveStart = Date()
        func next(_ step: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.55) {
                do {
                    if live, step == 2, self.codex.shown?.terminal != true, self.codex.issue == nil,
                       Date().timeIntervalSince(liveStart) < 70 { next(step); return }
                    if step < steps.count {
                        try steps[step]()
                        next(step+1)
                    } else if demo {
                        finish(0)
                    } else {
                        let test = Process()
                        test.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                        test.arguments = [testingCodex ? "Tests/CodexAPI.py" : "Tests/API.py", Driver.qaFolder.path]
                        test.terminationHandler = { proc in
                            DispatchQueue.main.async {
                                print(proc.terminationStatus == 0 ? "PASS" : "FAILED API")
                                finish(proc.terminationStatus)
                            }
                        }
                        try test.run()
                    }
                } catch {
                    let lastClick = min(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown),
                                        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .rightMouseDown))
                    fputs("FAIL \(error.localizedDescription) · last pointer click \(lastClick)s ago\n", stderr)
                    finish(1)
                }
            }
        }
        next(0)
    }
}

extension Driver {
    func skyEvent(_ code: UInt16 = 36, shift: Bool = false) throws {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            characters: code == 53 ? "\u{1b}" : "\r", charactersIgnoringModifiers: code == 53 ? "\u{1b}" : "\r",
            isARepeat: false, keyCode: code) else { throw Problem("Sky key event") }
        panel.sendEvent(event)
    }
    func skyText(_ value: String) throws {
        guard skyMode, inputIsActive, let editor = skyEditor, editor.string.isEmpty else { throw Problem("Sky not ready, draft length \(skyDraft.count), active \(inputIsActive), \(warning ?? "-")") }
        editor.insertText(value, replacementRange: editor.selectedRange())
    }
    func skySteps() -> [() throws -> Void] {
        var personal = Board()
        var editorPosition: NSRect?
        let preview = "/pause 1 >2 Review the design\n/plan 2 Check the mobile layout\n/wait 3 ;; @3 Ask Alex for a date"
        let block = "/to Sam Check design\n/to Alex Agree on a deadline\n/by Sam Test on the phone"
        return [
            { [self] in
                personal = board
                draftChanged("Quick draft")
                hide()
                try dispatchHotkey(4)
            },
            { [self] in
                guard draft == "Quick draft", controls()["sky.input"] != nil else { throw Problem("Sky activated without draft isolation") }
                try skyText(";language it; accent #7DD3FC")
                try skyEvent()
            },
            { [self] in
                guard appearance.language == .it && appearance.accent == "#7DD3FC" && board == personal else {
                    throw Problem("Sky field appearance command")
                }
                try applyStyle(";language en; reset")
                try skyText("/meet")
                try skyEvent()
            },
            { [self] in
                guard board.isMeeting, draft.isEmpty else { throw Problem("Sky enter meeting") }
                try skyText("! App release")
                try skyEvent()
            },
            { [self] in
                guard board.current?.id == 1, inputIsActive, let editor = skyEditor else { throw Problem("Sky single input focus") }
                clipboard.clearContents()
                guard clipboard.setString(block, forType: .string), editor.readSelection(from: clipboard, type: .string),
                      skyDraft == block, skyCount == 3, board.items.count == 1 else { throw Problem("multiline paste must not submit") }
            },
            { [self] in
                try skyEditor?.checkInk("/to Sam", .people)
                try skyEditor?.checkInk("/by Sam", .note)
                try snapshot("sky-input")
                editorPosition = skyEditor?.enclosingScrollView?.convert(NSRect.zero, to: nil)
                try skyEvent()
            },
            { [self] in
                guard skyMode, inputIsActive, skyDraft.isEmpty, skyEditor?.string == "", board.items.count == 3,
                      board.items[1].owner == "Sam", board.items[2].owner == "Alex", board.current?.id == 1,
                      feedback.contains("3/3"), events.count == 4 else { throw Problem("multiline batch receipt \(feedback), error \(warning ?? "-")") }
                guard let editorPosition, editorPosition == skyEditor?.enclosingScrollView?.convert(NSRect.zero, to: nil) else {
                    throw Problem("Sky editor moved after batch")
                }
                try snapshot("sky-receipt")
                try press("context")
                let copy = clipboard.string(forType: .string) ?? ""
                guard copy.contains("Focus #1"), copy.contains("#3"), copy.contains("Test on the phone"),
                      !copy.contains("Quick draft"), !copy.contains("Test API") else { throw Problem("Sky context") }
                try press("task.2.context")
                guard let one = clipboard.string(forType: .string), one.contains("#2"), !one.contains("#3"),
                      !one.contains("phone") else { throw Problem("Sky topic context") }
                guard let editor = skyEditor else { throw Problem("Missing Sky editor") }
                clipboard.clearContents()
                guard clipboard.setString(preview, forType: .string), editor.readSelection(from: clipboard, type: .string),
                      skyDraft == preview, skyCount == 4 else { throw Problem("Preview paste") }
            },
            { [self] in
                guard let editor = skyEditor else { throw Problem("Missing colors") }
                try editor.checkInk("/pause 1", .pause)
                try editor.checkInk(">2 Review the design", .focus)
                try editor.checkInk("/plan 2", .plan)
                try editor.checkInk("/wait 3", .wait)
                try editor.checkInk(" ;; ", nil)
                try editor.checkInk("@3 Ask Alex for a date", .note)
                try snapshot("sky-colors")
                try snapshot("sky-input-detail", around: editor.enclosingScrollView)
                editor.setSelectedRange((preview as NSString).range(of: "mobile"))
                try applyStyle(";theme paper")
            },
            { [self] in
                guard let editor = skyEditor, editor.string == preview, skyDraft == preview, events.count == 4,
                      editor.selectedRange() == (preview as NSString).range(of: "mobile") else { throw Problem("Recolor changed draft or selection") }
                try editor.checkInk("/pause 1", .pause)
                try editor.checkInk(">2", .focus)
                try editor.checkInk("@3", .note)
                editor.setSelectedRange(NSRange(location: preview.utf16.count, length: 0))
                try snapshot("sky-colors-paper")
                try applyStyle(";theme graphite")
                let literal = "=🧑🏽‍💻 #2 ;; /pause 3 →1"
                editor.selectAll(nil)
                editor.insertText(literal + "\n/пауза . →2 Открыть\n/done 2 ->1\n/lost 3\n/notacommand",
                                  replacementRange: editor.selectedRange())
                try editor.checkInk(literal, .note)
                try editor.checkInk("/пауза .", .pause)
                try editor.checkInk("→2 Открыть", .focus)
                try editor.checkInk("/done 2", .done)
                try editor.checkInk("->1", .focus)
                try editor.checkInk("/lost 3", .attention)
                try editor.checkInk("/notacommand", nil)
                guard skyDraft == editor.string, board.current?.id == 1, events.count == 4 else { throw Problem("Preview caused a change") }
                let long = (1...50).map { "/pause \($0) >\($0 + 1) " + String(repeating: "📎", count: 230) }.joined(separator: "\n")
                let spans = CommandInk.spans(in: long)
                guard spans.count == 100, spans.last?.ink == .focus, spans.last.map({ NSMaxRange($0.range) }) == long.utf16.count,
                      CommandInk.spans(in: long + String(repeating: "x", count: 4096)).isEmpty else { throw Problem("Sky highlighting limits") }
                editor.selectAll(nil)
                editor.insertText("", replacementRange: editor.selectedRange())
                print("✓ Sky colors on paste, theme change, handoff, emoji, aliases and literal notes")
            },
            { [self] in
                try skyText("/to Sam Should not appear")
                try skyEvent(36, shift: true)
                guard let editor = skyEditor, skyDraft.last == "\n", board.items.count == 3 else { throw Problem("Shift+Enter") }
                editor.insertText("/assign 55 Alex", replacementRange: editor.selectedRange())
            },
            { [self] in try press("submit") },
            { [self] in
                guard inputIsActive, board.items.count == 3, events.count == 4, !skyDraft.isEmpty,
                    warning?.contains("Line 2") == true else { throw Problem("Sky partial batch or lost input \(warning ?? "-")") }
                try snapshot("sky-error")
                try skyEvent(53)
            },
            { [self] in
                guard !skyMode, !skyDraft.isEmpty else { throw Problem("Esc should preserve Sky draft") }
                try press("sky.toggle")
            },
            { [self] in
                guard skyMode, inputIsActive, let editor = skyEditor, editor.string == skyDraft else { throw Problem("restore Sky draft") }
                try editor.checkInk("/to Sam", .people)
                editor.selectAll(nil)
                editor.insertText("/undo", replacementRange: editor.selectedRange())
                try skyEvent()
                guard board.items.count == 1, board.current?.note == "", events.last?.cancels == events[1].batch else { throw Problem("Sky batch undo") }
                try skyText("/summary")
                try skyEvent()
                guard page == .meeting else { throw Problem("Sky → recap") }
            },
            { [self] in try press("back") },
            { [self] in
                try skyText("=Before reset")
                try press("clear")
            },
            { [self] in try press("clear.confirm") },
            { [self] in
                guard skyDraft.isEmpty, clearUndo, board.items.isEmpty else { throw Problem("Sky draft after clear") }
                try press("clear.undo")
            },
            { [self] in
                guard skyDraft == "=Before reset", board.items.count == 1 else { throw Problem("Sky restore clear") }
                try dispatchHotkey(1)
            },
            { [self] in
                try skyEvent()
                guard board.current?.note == "Before reset" else { throw Problem("Sky restored note") }
                try skyText("+ Second item")
                try skyEvent()
                try skyText("=Another topic")
                let last = board.items.last!.id
                _ = try request(Request(method: "run", text: "#\(last)", id: nil, limit: nil))
                try skyEvent()
                guard warning?.contains("Focus changed") == true, board.current?.note == "" else { throw Problem("Sky stale focus") }
                skyEditor?.selectAll(nil)
                skyEditor?.insertText("/end", replacementRange: skyEditor!.selectedRange())
                try skyEvent()
                guard !skyMode, !panel.isVisible, board == personal, draft == "Quick draft" else { throw Problem("restore personal board") }
                draftChanged("")
                try dispatchHotkey(2)
                guard privacyCover, guidePanel == nil else { throw Problem("post-meeting protection") }
            },
            { [self] in
                try press("personal.reveal")
                try dispatchHotkey(2)
            },
            { [self] in
                try press("guide.context")
                let handoff = board.handoff(weekly: store.week, journal: events)
                guard guideContextDone, clipboard.string(forType: .string) == handoff,
                      handoff.hasPrefix(board.skyContext()), !board.today(events).isEmpty,
                      handoff.contains(board.today(events)) else { throw Problem("guide context with today") }
                try press("instructions")
                guard !guideContextDone, instructions.contains("/context"), instructions.contains("Shift+Enter"),
                      instructions.contains("/sky off"), instructions.contains("/defer"), clipboard.string(forType: .string) == instructions else {
                    throw Problem("complete command guide")
                }
                try press("guide.sky")
            },
            { [self] in
                guard skyMode, inputIsActive, guidePanel == nil else { throw Problem("Guide → Sky") }
                try skyText("/plan . Next step ;; =Note")
                let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                    characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
                guard panel.performKeyEquivalent(with: enter), compact, !skyMode, !inputIsActive,
                      board.current?.note == "Note", board.current?.plan == "Plan · Next step" else { throw Problem("Cmd+Enter") }
            },
            { [self] in
                try snapshot("strip")
                guard controls()["strip.receipt"] != nil else { throw Problem("visible receipt") }
                try press("sky.toggle")
            },
            { [self] in
                try skyText("/sky off")
                try skyEvent()
                guard !skyMode else { throw Problem("exit Sky via typed command") }
                print("✓ Sky native paste, focus retention, Shift+Enter, batch failure and undo, Esc, context and instructions")
            }
        ]
    }
}
