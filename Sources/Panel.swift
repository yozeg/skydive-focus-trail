import SwiftUI
import AppKit

struct PanelView: View {
    @ObservedObject var app: Driver
    var pageTitle: String {
        switch app.page {
        case .board: return app.board.isMeeting ? tr("Meeting") : tr("My tasks")
        case .meeting: return app.board.isMeeting ? tr("Meeting recap") : tr("Meeting")
        case .history(let id): return id.map { tr("Notes and activity · #{0}", $0) } ?? tr("Activity")
        case .archive: return tr("Completed")
        }
    }

    var body: some View {
        Group {
            if app.privacyCover {
                VStack(spacing: 10) {
                    Label(tr("Meeting ended"), systemImage: "lock.shield").font(.headline)
                    Text(tr("Your personal list is hidden while sharing.")).foregroundStyle(Color.muted)
                    HStack {
                        NativeAction(glyph: "eye", label: tr("Show personal list"), id: "personal.reveal", color: .mintAccent) {
                            app.revealPersonal()
                        }.frame(width: 172, height: 30)
                        NativeAction(glyph: "eye.slash", label: tr("Hide"), id: "personal.hide") { app.hide() }
                            .frame(width: 98, height: 30)
                    }
                }
            } else if app.compact { strip }
            else {
                VStack(spacing: 0) {
                    header
                    if app.ready {
                        switch app.page {
                        case .board:
                            if app.board.isMeeting { MeetingBar(app: app) } else { suggestion }
                            list
                        case .meeting: MeetingHub(app: app)
                        case .history(let id): TimelinePanel(app: app, id: id)
                        case .archive:
                            if app.board.isMeeting { MeetingBar(app: app) }
                            archive
                        }
                        if app.page != .meeting { composer.id(app.board.meetingID) }
                    } else { startup }
                }
            }
        }.frame(width: app.width, height: app.height)
            .disabled(app.dialog != nil)
            .accessibilityHidden(app.dialog != nil)
            .background(Color.ink)
            .overlay {
                if let dialog = app.dialog { Confirmation(app: app, dialog: dialog) }
            }
            .clipShape(RoundedRectangle(cornerRadius: CGFloat(app.appearance.radius), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: CGFloat(app.appearance.radius), style: .continuous).strokeBorder(Color.panelText.opacity(0.15), lineWidth: 1))
            .preferredColorScheme(app.appearance.light ? .light : .dark).foregroundStyle(Color.panelText)
            .tint(.mintAccent).font(.system(size: 13))
            .scaleEffect(app.panelScale)
            .frame(width: app.width * app.panelScale, height: app.height * app.panelScale)
            .onChange(of: app.compact && app.hasStripExtras) { _, _ in
                if app.compact { app.layout() }
            }
    }

    private var shieldButton: some View {
        let on = app.appearance.shield
        return IconButton(on ? "lock.shield.fill" : "shield", on ? tr("Privacy Shield · Check the shared screen") : tr("Privacy Shield"),
                          color: on ? .mintAccent : .muted, id: "shield", selected: on) { app.toggleShield() }
    }

    private var skydiveBadge: some View {
        let listening = app.skydiveStatus == .listening
        let seconds = app.skydiveListeningSeconds
        let color = app.skydiveSilentAlert ? Color.coral : Color.amber
        let label = listening ? String(format: "%d:%02d", seconds / 60, seconds % 60) : "Skydive"
        let help = (listening ? tr("Skydive listening") : tr("Skydive working")) + " · " + tr("Stop Skydive")
        return Button { app.stopSkydiveNow() } label: {
            HStack(spacing: 4) {
                Image(systemName: listening ? "mic.fill" : "waveform")
                    .symbolEffect(.pulse, options: .nonRepeating, value: app.skydiveSilentAlert)
                Text(verbatim: label).monospacedDigit()
                Image(systemName: "stop.fill").font(.system(size: 8))
            }.font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, 6).frame(height: 18).foregroundStyle(color)
                .background(color.opacity(0.12), in: Capsule())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help).accessibilityValue(label)
            .accessibilityIdentifier("threadbar.skydive.stop")
    }

    var header: some View {
        HStack(spacing: 2) {
            if app.page != .board {
                IconButton("chevron.left", tr("Tasks"), id: "back") {
                    if app.page == .meeting { app.leaveMeetingHub() } else { app.navigate(.board) }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if app.page == .board && !app.showSkydiveBadge {
                        if app.board.isMeeting { Image(systemName: "person.2.fill").foregroundStyle(Color.mintAccent) }
                        else { ThreadMark() }
                    }
                    Text(pageTitle).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }.frame(height: app.showSkydiveBadge ? 18 : 40).overlay(DragArea()).help(tr("Drag the title to move the panel"))
                if app.showSkydiveBadge { skydiveBadge }
            }
            shieldButton
            if app.ready && app.page != .meeting {
                if app.page == .board {
                    if app.board.isMeeting {
                        NativeAction(glyph: "list.clipboard", label: tr("Recap"), id: "meeting", color: .mintAccent) { app.meetingHub() }
                            .frame(width: 80, height: 27)
                            .background(Color.mintAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                    } else {
                        IconButton("person.2.fill", tr("Meeting for 2–3 people · ") + app.key.meetingShortcut, color: .mintAccent,
                                   size: 15, id: "meeting") { app.meetingHub() }
                    }
                }
                IconButton("slider.horizontal.3", tr("Appearance"), id: "appearance") { app.openSettings() }
                IconButton(app.showTools ? "eye.fill" : "eye", app.showTools ? tr("Show icons on hover") : tr("Show all icons"),
                           color: app.showTools ? .mintAccent : .muted, id: "tools") { app.toggleTools() }
                IconButton("trash", app.board.isMeeting ? tr("Clear this meeting…") : tr("Clear personal list…"), color: .coral, size: 14, id: "clear") { app.askClear() }
                    .disabled(!app.canClear)
                if !app.board.isMeeting {
                    IconButton("calendar.badge.clock", tr("Weekly brief"), color: app.weekError == nil ? .mintAccent : .amber, id: "week") { app.openWeek() }
                }
                IconButton("chart.bar.fill", tr("Sessions"), id: "stats") { app.openSessions() }
                IconButton("clock.arrow.circlepath", tr("All history"), id: "history") { app.navigate(.history(nil)) }
                IconButton("chevron.up", tr("Collapse to status strip"), size: 12) { app.shrink() }
            }
            IconButton("xmark", app.page == .meeting || !app.ready ? tr("Hide") : tr("Close panel and keep strip"), size: 12) {
                if app.page == .meeting || !app.ready { app.hide() }
                else { app.navigate(.board); app.shrink() }
            }
        }.frame(height: 48).padding(.leading, 15).padding(.trailing, 10)
    }

    var startup: some View {
        VStack(spacing: 12) {
            Spacer()
            if let warning = app.warning {
                ScrollView { Text(warning).font(.system(size: 12)).foregroundStyle(Color.coral).textSelection(.enabled) }
                HStack {
                    Button(tr("Retry")) { app.launch() }
                    Button(tr("Finish")) { app.quit() }
                }
            } else {
                ProgressView().controlSize(.small)
                Text(tr("Opening tasks…")).foregroundStyle(Color.muted)
            }
            Spacer()
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var guideButton: some View {
        let suffix = app.guideShortcut.isEmpty ? "" : " · " + app.guideShortcut
        return IconButton("questionmark.circle", tr("Skydive guide and settings") + suffix, size: 16, id: "help") {
            app.openGuide()
        }
    }

    @ViewBuilder private var suggestion: some View {
        if let id = app.suggestion, let item = app.board.items.first(where: { $0.id == id }) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                Text(tr("Switch to #{0} · {1}?", id, item.title)).lineLimit(1)
                Spacer(minLength: 0)
                IconButton("checkmark", tr("Switch to #{0}", id), color: .mintAccent, id: "suggestion.accept") { app.acceptSuggestion() }
                IconButton("xmark", tr("Dismiss"), size: 11, id: "suggestion.dismiss") { app.suggestion = nil }
            }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.mintAccent)
                .padding(.horizontal, 10).background(Color.mintAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    var strip: some View {
        let ordered = app.board.orderedOpen
        let lost = ordered.prefix { $0.phase == .lost }
        let current = app.board.current
        let scope = app.board.isMeeting ? tr("Meeting") : tr("Personal")
        let missed = lost.prefix(3).map { tr("#{0}", $0.id) }.joined(separator: " ")
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 2) {
                if app.appearance.shield { shieldButton }
                else { ThreadMark().overlay { if !app.appearance.notch { DragArea() } } }
                StatusLabel(value: "\(scope) · r\(app.revision)", id: "strip.scope", color: .mintAccent, bold: true)
                    .frame(maxWidth: 93, alignment: .leading)
                    .overlay { if !app.appearance.notch { DragArea() } }
                if !lost.isEmpty {
                    StatusLabel(value: "↩ \(missed)" + (lost.count > 3 ? " +\(lost.count - 3)" : ""),
                                id: "strip.lost", color: .coral, bold: true)
                }
                Spacer(minLength: 0)
                if app.codex.stripSummary == nil {
                    IconButton("cpu", app.codex.label, color:.mintAccent, id:"codex") { app.openCodex() }
                }
                IconButton("bolt.fill", tr("Sky input · ") + app.skyKeys, color: .mintAccent, id: "sky.toggle") { app.activateSky() }
                IconButton("person.2.fill", app.board.isMeeting ? tr("Meeting recap") : tr("Meeting"), id: "meeting") { app.meetingHub() }
                if !app.board.isMeeting {
                    IconButton("calendar.badge.clock", tr("Weekly brief"), color: app.weekError == nil ? .mintAccent : .amber, id: "week") { app.openWeek() }
                }
                IconButton("chart.bar.fill", tr("Sessions"), id: "stats") { app.openSessions() }
                guideButton
                IconButton("square.and.pencil", tr("Capture a thought"), color: .mintAccent, id: "quickInput") { app.quickInput() }
                IconButton("xmark", tr("Hide strip"), size: 11, id: "strip.hide") { app.hide() }
            }
            Button { app.navigate(.board) } label: {
                HStack(spacing: 5) {
                    Text(current.map { tr("#{0}  {1}", $0.id, $0.title) } ?? tr("Choose a task"))
                        .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let current {
                        if current.idleFrom != nil {
                            Label(tr("Break"), systemImage: "pause.fill").foregroundStyle(Color.amber)
                        } else {
                            Text(intervalLabel(app.now.timeIntervalSince(current.since))).monospacedDigit().foregroundStyle(Color.muted)
                        }
                    }
                    Image(systemName: "chevron.down").foregroundStyle(Color.muted)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("threadbar.strip.expand")
            if app.hasStripExtras {
                HStack(spacing: 5) {
                    if let step = app.stripReturn {
                        StatusLabel(value: step, id: "strip.return", color: .coral, bold: true)
                    }
                    Spacer(minLength: 0)
                    if let summary = app.codex.stripSummary {
                        Button { app.openCodex() } label: {
                            Text(verbatim: summary).fontWeight(.semibold).lineLimit(1)
                                .padding(.horizontal, 7).frame(height: 18).foregroundStyle(Color.mintAccent)
                                .background(Color.mintAccent.opacity(0.12), in: Capsule())
                        }.buttonStyle(.plain).accessibilityIdentifier("threadbar.codex").fixedSize()
                    }
                    if app.showSkydiveBadge { skydiveBadge.fixedSize() }
                }.frame(height: 18)
            }
            if app.suggestion != nil { suggestion }
            else {
                if !app.hideNotes, let item = current, !item.note.isEmpty, item.note != item.plan {
                    StatusLabel(value: L10n.note(item.note.oneLine), id: "strip.note", color: .muted)
                }
                HStack(spacing: 4) {
                    if !app.hideNotes, let plan = current?.plan {
                        StatusLabel(value: L10n.note(plan.oneLine), id: "strip.plan", color: .panelText)
                    } else if app.lastReceipt.isEmpty {
                        let otherIDs = ordered.lazy.filter { $0.phase != .focus }.prefix(5).map { "#\($0.id)" }
                        Text("Sky · \(app.skyKeys)").foregroundStyle(Color.muted)
                        if !otherIDs.isEmpty {
                            StatusLabel(value: " · " + tr("Tasks") + " " + otherIDs.joined(separator: " "),
                                        id: "strip.tasks", color: .panelText)
                        }
                    }
                    Spacer(minLength: 0)
                    if !app.lastReceipt.isEmpty {
                        StatusLabel(value: "✓ " + app.lastReceipt, id: "strip.receipt", color: .mintAccent)
                            .frame(maxWidth: 205, alignment: .trailing).layoutPriority(1)
                    }
                }
            }
        }.font(.system(size: 11.5)).padding(.horizontal, 13)
    }

    var list: some View {
        let ordered = app.board.orderedOpen
        let lost = ordered.prefix { $0.phase == .lost }
        let others = ordered.filter {
            $0.phase != .lost && $0.phase != .focus && (app.memberFilter == nil || $0.owner == app.memberFilter)
        }
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 1).id("start")
                    if lost.count > 2 {
                        subhead(tr("Return"), tr("{0} · scroll", lost.count))
                        ScrollView {
                            VStack(spacing: 0) { ForEach(lost) { item in reminder(item) } }
                        }.frame(height: min(app.height * 0.36, 222))
                    } else {
                        ForEach(lost) { item in reminder(item) }
                    }
                    if let current = app.board.current { focusCard(current) }
                    else {
                        Button { app.quickInput() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "scope").font(.system(size: 22)).foregroundStyle(Color.mintAccent)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(app.board.isMeeting ? tr("What are we discussing?") : tr("What are you working on?")).font(.system(size: 15, weight: .semibold))
                                    Text(app.board.isMeeting ? tr("! topic · Start a discussion") : (others.isEmpty ? tr("Enter a task below and press Enter") : tr("Pick a row or enter a task"))).foregroundStyle(Color.muted).font(.system(size: 12))
                                }
                                Spacer()
                            }.padding(13).background(Color.panelText.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).padding(.bottom, 5)
                    }
                    if let member = app.memberFilter, others.isEmpty {
                        Text(tr("No other assignments · {0}", member)).font(.caption).foregroundStyle(Color.muted).padding(.top, 15)
                    }
                    if !others.isEmpty {
                        let live = others.filter { $0.snapshot == nil }
                        let past = others.filter { $0.snapshot != nil }
                        if !live.isEmpty {
                            subhead(app.memberFilter ?? (app.board.isMeeting ? tr("Assignments and topics") : tr("Tasks")), "\(live.count)")
                            ForEach(live) { item in TaskRow(app: app, item: item) }
                        }
                        if !past.isEmpty {
                            subhead(tr("From notes · {0}", past[0].snapshot ?? ""), tr("unconfirmed status"))
                            ForEach(past) { item in TaskRow(app: app, item: item) }
                        }
                    }
                }.padding(.horizontal, 12).padding(.bottom, 7)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: app.board.current?.id) { _,_ in proxy.scrollTo("start", anchor: .top) }
            .onChange(of: app.memberFilter) { _,_ in proxy.scrollTo("start", anchor: .top) }
            .onChange(of: lost.count) { _,_ in proxy.scrollTo("start", anchor: .top) }
        }
    }

    func subhead(_ name: String, _ detail: String) -> some View {
        HStack {
            Text(name.uppercased()).tracking(0.6).font(.system(size: 10.5, weight: .semibold))
            Spacer()
            Text(detail).font(.system(size: 11))
        }.foregroundStyle(Color.muted).padding(.horizontal, 7).padding(.top, 13).padding(.bottom, 6)
    }

    func reminder(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Button { app.setPhase(item, .focus) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward")
                        Text(tr("RETURN · #{0}", item.id)).tracking(0.5)
                        Spacer()
                        Text(intervalLabel(app.now.timeIntervalSince(item.left ?? item.since)))
                    }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.coral).contentShape(Rectangle())
                }.buttonStyle(.plain).help(tr("Refocus · {0}", item.title))
                if !app.board.isMeeting && item.window != nil {
                    IconButton("arrow.up.forward.app", tr("Return & Open"), color: .coral,
                               id: "task.\(item.id).returnOpen") { app.returnAndOpen(item) }
                }
                TaskMeta(app: app, item: item)
            }
            Button { app.setPhase(item, .focus) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if !app.hideNotes, let step = item.plan ?? (item.note.isEmpty ? nil : item.note) {
                        Text(L10n.note(step.oneLine)).font(.system(size: 12)).foregroundStyle(Color.panelText).lineLimit(2)
                    }
                    if let dest = item.switchedTo {
                        Text(tr("Switched to “{0}”", dest)).font(.system(size: 11.5)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(app.hideNotes ? tr("Refocus") : tr("Refocus · {0}", L10n.note(item.note)))
            TaskBadges(app: app, item: item, canClear: true)
            TaskTools(app: app, item: item).padding(.top, 3)
        }.padding(.horizontal, 9).padding(.vertical, 6)
            .background(Color.coral.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.coral.opacity(0.36)))
            .padding(.bottom, 7)
    }

    func focusCard(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "scope").font(.system(size: 13, weight: .semibold))
                Text((app.board.isMeeting ? tr("SHARED FOCUS · #") : tr("IN FOCUS · #")) + String(item.id)).tracking(0.3).lineLimit(1).minimumScaleFactor(0.82)
                if !(app.board.switchTrail ?? []).isEmpty {
                    IconButton("arrow.uturn.left", tr("Back"), color: .mintAccent, size: 13, id: "focus.back") {
                        app.act(.back(nil))
                    }
                }
                Spacer()
                if item.idleFrom != nil {
                    Button(tr("Break · I’m back")) { app.setPhase(item, .focus) }
                        .buttonStyle(.plain).underline().help(tr("Confirm focus after a break"))
                } else {
                    Text(intervalLabel(app.now.timeIntervalSince(item.since))).monospacedDigit()
                }
                TaskMeta(app: app, item: item)
            }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.mintAccent)
            Button { app.navigate(.history(item.id)) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 17, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    if !app.hideNotes && !item.note.isEmpty {
                        Text(L10n.note(item.note)).font(.system(size: 13)).lineSpacing(1.5).foregroundStyle(Color.muted)
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(tr("All notes and history · {0}", item.title))
            TaskBadges(app: app, item: item, canClear: true)
            if !app.hideNotes, let lesson = item.lesson { TaskRule(lesson: lesson) }
            TaskTools(app: app, item: item).padding(.top, 5)
        }.padding(.horizontal, 9).padding(.top, 7).padding(.bottom, 9)
            .background(Color.focusFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.mintAccent.opacity(0.35)))
    }

    var archive: some View {
        let done = app.board.items.filter { $0.phase == .done && (app.memberFilter == nil || app.memberFilter == $0.owner) }.sorted(by: Board.precedes)
        return ScrollView {
            if done.isEmpty { Text(tr("Completed tasks will appear here")).foregroundStyle(Color.muted).padding(.top, 36) }
            else { ForEach(done) { TaskRow(app: app, item: $0) } }
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var receipt: some View {
        HStack(spacing: 7) {
            if let issue = app.warning, app.dialog == nil {
                Image(systemName: "exclamationmark.circle.fill")
                Text(issue).font(.system(size: 12.5, weight: .medium)).lineLimit(3).help(issue)
                    .accessibilityIdentifier("threadbar.error")
                Spacer(minLength: 0)
                IconButton("xmark", tr("Dismiss error"), size: 11, id: "dismissError") { app.warning = nil }
            } else if !app.feedback.isEmpty {
                Image(systemName: "checkmark.circle.fill")
                StatusLabel(value: app.feedback, id: "receipt", color: .mintAccent, bold: true).help(app.feedback)
                Spacer(minLength: 0)
            } else if app.skyMode {
                Image(systemName: "text.alignleft")
                Text(app.skyCount > 0 ? tr("Commands · {0}", app.skyCount) : tr("Batch input")).fontWeight(.semibold)
                Spacer(minLength: 0)
                Text(tr("⇧↵ line    ↵ save    ⌘↵ exit")).font(.system(size: 11.5))
            } else {
                Image(systemName: "keyboard")
                Text(app.inputDestination.map { tr("Input · #{0}", $0) } ?? (app.combo.isEmpty ? tr("Quick input") : app.combo)).fontWeight(.medium)
                if app.pendingCount > 0 { Text(tr("Drafts · {0}", app.pendingCount)) }
                Spacer(minLength: 0)
                Text(app.skyDraft.isEmpty ? "Sky · \(app.skyKeys)" : tr("Sky draft"))
            }
        }
        .foregroundStyle(app.warning != nil ? Color.coral : app.feedback.isEmpty ? Color.muted : Color.mintAccent)
        .padding(.horizontal, 8).frame(minHeight: 30)
        .background((app.warning == nil ? Color.mintAccent : Color.coral)
            .opacity(app.warning != nil || !app.feedback.isEmpty ? 0.11 : 0), in: RoundedRectangle(cornerRadius: 8))
    }

    private var skyInput: some View {
        HStack(alignment: .center, spacing: 2) {
            SkyField(app: app).frame(height: 78)
                .overlay(alignment: .topLeading) {
                    if app.skyDraft.isEmpty {
                        Text(app.board.isMeeting ? tr("Assignments and notes\nOne command per line") : tr("Enter or paste commands\nOne command per line"))
                            .font(.system(size: 13.5)).lineSpacing(4)
                            .padding(.leading, 7).padding(.top, 6).foregroundStyle(Color.muted).allowsHitTesting(false)
                    }
                }
            VStack(spacing: 0) {
                IconButton("text.append", tr("New line · Shift + Enter"), color: .panelText, size: 15, id: "sky.line") {
                    if let editor = app.skyEditor {
                        app.panel.makeKeyAndOrderFront(nil)
                        app.panel.makeFirstResponder(editor)
                        editor.addLine()
                    }
                }
                IconButton("arrow.up.circle.fill", tr("Save commands · Enter"), color: .mintAccent, size: 21, id: "submit") {
                    app.submit()
                }.disabled(app.skyDraft.trimmed.isEmpty)
                IconButton("return.left", tr("Save and return · ⌘Enter"), color: .mintAccent, size: 15, id: "sky.yield") {
                    app.submit(yield: true)
                }.disabled(app.skyDraft.trimmed.isEmpty)
            }.padding(.trailing, 7)
        }.padding(.vertical, 4).padding(.leading, 3)
            .background(Color.mintAccent.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.mintAccent.opacity(0.55)))
    }

    private var toolbar: some View {
        HStack(spacing: 1.5) {
            NativeAction(glyph: app.skyMode ? "bolt.fill" : "bolt", label: "Sky", id: "sky.toggle",
                         color: app.skyMode ? .ink : .mintAccent, size: 13) {
                if app.skyMode { app.exitSky() } else { app.activateSky() }
            }.frame(width: 64, height: 28)
                .background(app.skyMode ? Color.mintAccent : Color.mintAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                .help(tr("Sky mode · ") + app.skyKeys)
            NativeAction(glyph:"cpu", label:"Codex", id:"codex", color:.mintAccent, size:12.5) {
                app.openCodex()
            }.frame(width:75, height:28)
                .background(Color.mintAccent.opacity(0.10), in:RoundedRectangle(cornerRadius:8))
                .help(app.codex.label)
            NativeAction(glyph: "doc.on.clipboard", label: tr("Context"), id: "context", color: .panelText, size: 12.5) {
                app.copyContext()
            }.frame(width: app.hasDraft && !app.skyMode ? 78 : 98, height: 28)
                .background(Color.panelText.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
                .help(tr("Copy tasks and weekly brief"))
            Spacer(minLength: 0)
            if app.hasDraft && !app.skyMode { IconButton("doc.text", tr("Restore draft")) { app.recoverDraft() } }
            IconButton("keyboard", tr("Quick input · ") + app.combo, size: 14, id: "quickInput") { app.quickInput() }
            IconButton("timer", tr("Reminder delay in seconds"), size: 14, id: "delay") { app.compose(.delay, text: String(app.board.delay)) }
            IconButton("arrow.uturn.backward", app.clearUndo ? tr("Undo clear") : tr("Undo edit or entire batch"), size: 13, id: "undo") { app.act(.undo) }.disabled(!app.canUndo)
            IconButton("archivebox", tr("Completed"), size: 13, id: "archive") { app.navigate(.archive) }
            guideButton
        }
    }

    var composer: some View {
        VStack(spacing: 6) {
            Rectangle().fill(Color.line).frame(height: 1)
            if app.clearUndo {
                HStack {
                    Text(tr("Empty list")).fontWeight(.medium)
                    Spacer()
                    NativeAction(glyph: "arrow.uturn.backward", label: tr("Undo clear"), id: "clear.undo", color: .mintAccent) {
                        app.act(.undo)
                    }.frame(width: 171, height: 26)
                }.padding(.horizontal, 5)
            }
            if app.skyMode {
                receipt
                skyInput
            } else {
                if let mode = app.inputMode {
                    if app.warning != nil || !app.feedback.isEmpty { receipt }
                    HStack {
                        Label(mode.label, systemImage: mode.glyph).foregroundStyle(Color.mintAccent)
                        Spacer()
                        IconButton("xmark", tr("Cancel input"), size: 11, id: "input.cancel") { app.escape() }
                    }.font(.system(size: 12, weight: .medium)).padding(.leading, 7)
                } else { receipt }
                HStack(spacing: 5) {
                    IconButton("plus.circle.fill", tr("Create and focus"), color: .mintAccent, size: 16, id: "new") { app.compose(.create(true)) }
                    IconButton("plus", tr("Add to list"), size: 15, id: "add") { app.compose(.create(false)) }
                    Rectangle().fill(Color.line).frame(width: 1, height: 19)
                    QuickField(app: app).frame(height: 19)
                    IconButton("return", tr("Save"), color: .mintAccent, size: 14, id: "submit") { app.submit() }
                        .disabled(app.draft.trimmed.isEmpty)
                }.padding(.horizontal, 6).frame(height: 40)
                    .background(Color.panelText.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.panelText.opacity(0.12)))
            }
            toolbar
        }.padding(.horizontal, 13).padding(.bottom, 9)
    }
}
