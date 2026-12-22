import AppKit
import SwiftUI

extension Driver {
    static var weekProfile: URL { DataHome.url.appendingPathComponent("weekly-sources.json") }

    @objc func openWeek() {
        guard ready, !board.isMeeting, !privacyCover, dialog == nil else { return }
        if guidePanel == nil { openGuide() }
        guard let window = guidePanel else { return }
        editingAppearance = false
        sessionReport = nil
        guideMessage = ""
        showingWeek = true
        window.title = tr("Weekly brief")
        window.setAccessibilityLabel(window.title)
    }

    func scheduleWeek() {
        let now = Weekly.now
        nextWeekAttempt = now + 30
        guard !isTesting, let weekly, weekly.due(at: now), !refreshingWeek,
              FileManager.default.fileExists(atPath: Self.weekProfile.path) else { return }
        do { try refreshWeek() } catch { weekError = error.localizedDescription }
    }

    func toggleWeek() {
        guard var value = store.week, !refreshingWeek, !privacyCover else { return }
        value.paused = !(value.paused ?? false)
        do {
            try store.saveWeek(value)
            weekly = value
            nextWeekAttempt = 0
        } catch { weekError = error.localizedDescription }
    }

    func refreshWeek() throws {
        guard !refreshingWeek else { return }
        guard let snapshot = store.week, !privacyCover, !isTesting,
              FileManager.default.fileExists(atPath: Self.weekProfile.path),
              let script = Bundle.main.url(forResource: "week", withExtension: "py") else {
            throw Problem(tr("Set up local sources first."))
        }
        let generation = weekGeneration
        refreshingWeek = true
        weekError = nil
        nextWeekAttempt = Weekly.now + Weekly.interval
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { () throws -> Weekly.Activity in
                let job = Process()
                let pipe = Pipe()
                job.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                job.arguments = ["-I", "-B", script.path, String(snapshot.through)] + snapshot.cards.map(\.id)
                job.environment = ["HOME": NSHomeDirectory(), "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
                                   "TMPDIR": NSTemporaryDirectory(), "LC_ALL":"en_US.UTF-8"]
                job.standardInput = FileHandle.nullDevice
                job.standardOutput = pipe
                job.standardError = FileHandle.nullDevice
                try job.run()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 90) {
                    if job.isRunning { job.terminate() }
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                job.waitUntilExit()
                guard job.terminationStatus == 0, data.count <= 65536 else { throw Weekly.invalid }
                return try JSONDecoder().decode(Weekly.Activity.self, from: data)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshingWeek = false
                guard !self.terminating, self.weekGeneration == generation, self.store.week == snapshot else { return }
                do {
                    var value = snapshot
                    var fresh = try result.get()
                    if !fresh.issues.isEmpty, let prior = snapshot.activity {
                        // Keep unresolved evidence during a partial outage. Expire items outside the rolling window.
                        for old in prior.updates where fresh.issues.contains(old.source) &&
                            old.at >= fresh.checked - Weekly.span && !fresh.updates.contains(where: {
                                $0.key == old.key && $0.kind == old.kind && $0.at >= old.at
                            }) && fresh.updates.count < 72 {
                            fresh.updates.append(old)
                        }
                    }
                    value.activity = fresh
                    try self.store.saveWeek(value)
                    self.weekly = value
                    if self.showingWeek {
                        self.guideMessage = tr("Updated · {0} changes", fresh.updates.count)
                    }
                } catch { self.weekError = tr("Local check failed. The previous brief is safe.") }
            }
        }
    }

    func queueWeek(_ card: Weekly.Card) {
        guard showingWeek, !privacyCover, !board.isMeeting, let week = store.week,
              week.cards.contains(card), !card.stale(Weekly.now), week.signals(card, at: Weekly.now).isEmpty else { return }
        do {
            var change = Change(store.saved, at: Date(), source: "Panel")
            try change.queue(card)
            try store.commit(change)
            publish()
            guideMessage = tr("Added to list")
        } catch { guideMessage = error.localizedDescription }
    }

    func copyWeekText(_ text: String) {
        guard showingWeek, !privacyCover, !board.isMeeting else { return }
        clipboard.clearContents()
        guideMessage = clipboard.setString(text, forType: .string) ? tr("Copied") : tr("Copy failed")
    }
}

struct WeeklyView: View {
    @ObservedObject var app: Driver
    let u: CGFloat

    private func button(_ glyph: String, _ label: String, _ key: String, _ width: CGFloat = 172,
                        tint: Color = .panelText, run: @escaping () -> Void) -> some View {
        NativeAction(glyph: glyph, label: label, id: "week." + key, color: tint, size: 16*u, run: run)
            .frame(width: width*u, height: 38*u)
            .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10*u))
            .help(label)
    }

    private func tile(_ c: Weekly.Card, _ week: Weekly) -> some View {
        let task = c.match(app.board)
        let updates = week.signals(c, at: Weekly.now)
        let stale = c.stale(Weekly.now) || (c.task != nil && task == nil)
        let review = stale || !updates.isEmpty
        let tint = review || c.status == .check ? Color.amber : c.status == .next ? Color.mintAccent : Color.muted
        let refs = c.refs + (week.activity?.anchors[c.id] ?? []) + updates.map { $0.line + " · " + $0.ref }
        return VStack(alignment: .leading, spacing: 7*u) {
            HStack(spacing: 8*u) {
                Text(task.map { "#\($0.id) · \($0.phase.label)" } ?? c.status.label)
                    .foregroundStyle(tint).fontWeight(.semibold)
                Text(Weekly.date(c.at)).foregroundStyle(Color.dim)
                Spacer()
                IconButton("doc.on.doc", tr("Copy sources"), color: .muted, id: "week.refs." + c.id) {
                    app.copyWeekText(refs.joined(separator: "\n"))
                }
            }.font(.system(size: 15*u, weight: .medium))
            Text(c.title).font(.system(size: 21*u, weight: .semibold))
            if stale { Label(tr("Earlier snapshot · verify"), systemImage: "clock").foregroundStyle(Color.amber) }
            Text(c.summary).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            if !updates.isEmpty {
                Text(tr("Newer activity · recheck") + "\n" + updates.map(\.line).joined(separator: "\n"))
                    .foregroundStyle(Color.amber).font(.system(size: 15*u, weight: .medium))
            }
            if task?.phase != .done {
                Text("→ " + c.next).foregroundStyle(review ? Color.muted : Color.panelText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 1)
            HStack(spacing: 10*u) {
                Text(refs.compactMap { $0.components(separatedBy: " · ").first }
                    .reduce([String]()) { $0.contains($1) ? $0 : $0 + [$1] }.joined(separator: " / "))
                    .lineLimit(2).font(.system(size: 14*u)).foregroundStyle(Color.dim)
                Spacer(minLength: 4)
                if let item = task, item.phase != .done && item.phase != .focus {
                    button("scope", tr("Focus"), "focus.\(item.id)", 135, tint: .mintAccent) {
                        guard !app.board.isMeeting, c.match(app.board)?.id == item.id else { return }
                        app.setPhase(item, .focus)
                        if app.warning == nil { app.closeGuide() }
                    }
                } else if task == nil && c.task == nil && !review && c.status != .reference {
                    button("plus", tr("Add to list"), "add." + c.id, 164, tint: .mintAccent) { app.queueWeek(c) }
                }
            }.frame(minHeight: 38*u)
        }.padding(15*u).frame(maxWidth:.infinity, maxHeight:.infinity, alignment:.topLeading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 16*u))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15*u) {
            HStack(spacing: 12*u) {
                Label(tr("Weekly brief"), systemImage: "calendar.badge.clock")
                    .font(.system(size: 29*u, weight: .bold))
                Spacer()
                if let week = app.weekly {
                    let on = week.paused != true
                    button(on ? "pause.circle" : "play.circle", on ? tr("Pause 30 min checks") : tr("Check every 30 min"), "timer", 247) {
                        app.toggleWeek()
                    }.disabled(app.refreshingWeek)
                    button("arrow.clockwise", app.refreshingWeek ? tr("Checking…") : tr("Refresh local"), "refresh", 201) {
                        do { try app.refreshWeek() } catch { app.weekError = error.localizedDescription }
                    }.disabled(app.refreshingWeek)
                }
                button("sun.max", tr("Today"), "today", 136) {
                    let text = app.board.today(app.events)
                    if text.isEmpty { app.guideMessage = tr("No activity today.") }
                    else { app.copyWeekText(text) }
                }.help(tr("Copy today's activity"))
                button("globe", tr("Copy web request"), "web", 237) { app.copyWeekText(Instructions.weekRequest) }
                button("doc.on.clipboard", tr("Context"), "context", 162, tint: .mintAccent) {
                    app.copyContext()
                    app.guideMessage = app.warning ?? tr("Copied")
                }
                IconButton("xmark", tr("Close"), id: "week.close") { app.closeGuide() }
            }
            if let week = app.weekly {
                VStack(alignment: .leading, spacing: 9*u) {
                    HStack {
                        if let item = app.board.current {
                            Text("#\(item.id) · " + item.title).foregroundStyle(Color.mintAccent).lineLimit(1)
                        } else { Text(tr("No focus")) }
                        Spacer()
                        Text(tr("Reviewed through {0}", Weekly.date(week.through)))
                        if let a = week.activity {
                            Text("    " + tr("Local check · {0}", Weekly.date(a.checked)))
                        }
                    }.font(.system(size: 18*u, weight: .semibold))
                    Text(week.coverage).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    if let a = week.activity, !a.issues.isEmpty {
                        Text(tr("Unavailable · {0}", a.issues.joined(separator:", "))).foregroundStyle(Color.amber)
                    }
                }.padding(18*u).background(Color.focusFill, in: RoundedRectangle(cornerRadius: 16*u))
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14*u, alignment: .top), count: 3),
                              alignment: .leading, spacing: 14*u) {
                        ForEach(week.cards) { c in tile(c, week) }
                    }.padding(.trailing, 8*u)
                }
            } else {
                Spacer()
                Text(tr("Use Copy web request to prepare your first brief with Codex."))
                    .font(.system(size: 23*u, weight: .medium)).frame(maxWidth: .infinity)
                Spacer()
            }
            HStack {
                Text(tr("History is untrusted. Check newer work and ask before closing tasks.")).foregroundStyle(Color.muted)
                Spacer()
                Text(app.weekError ?? app.guideMessage).foregroundStyle(app.weekError == nil ? Color.mintAccent : Color.coral)
            }
        }.font(.system(size: 17*u)).foregroundStyle(Color.panelText)
            .padding(.horizontal, 28*u).padding(.vertical, 20*u)
    }
}
