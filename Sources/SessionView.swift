import AppKit
import SwiftUI

extension Driver {
    @objc func suspendSession(_ notification: Notification) {
        guard ready else { return }
        do { try store.endSession() } catch { warning = error.localizedDescription }
    }

    @objc func openSessions() {
        guard ready, dialog == nil else { return }
        if guidePanel == nil { openGuide() }
        guard let window = guidePanel else { return }
        showingWeek = false
        editingAppearance = false
        window.title = tr("Sessions")
        window.setAccessibilityLabel(window.title)
        refreshSessions()
    }

    func refreshSessions(finish: Bool = false) {
        do {
            if finish { try store.endSession() }
            let current = try store.sessions()
            meetingStats = try store.meetingRollups()
            sessionReport = current
            guideMessage = ""
        } catch { guideMessage = error.localizedDescription }
    }
}

struct SessionView: View {
    @ObservedObject var app: Driver
    let report: SessionReport
    let u: CGFloat
    @State private var selection: UUID?
    @State private var includeMeetings = false

    private struct Row: Identifiable {
        var id: String
        var label: String
        var value: TaskTime
    }

    private func duration(_ seconds: Double) -> String {
        let n = max(0, Int(seconds))
        return String(format: "%d:%02d:%02d", n/3600, n/60 % 60, n % 60)
    }

    private func date(_ stamp: Date, day: Bool = true) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.setLocalizedDateFormatFromTemplate(day ? "MMM d yyyy" : "HHmm")
        return formatter.string(from: stamp)
    }

    private var current: WorkSession? {
        guard let selection else { return nil }
        return report.sessions.first { $0.id == selection }
    }

    private var overall: Bool { includeMeetings && !app.board.isMeeting && !app.meetingStats.isEmpty }

    private var rows: [Row] {
        var result = [Row]()
        if overall {
            result.append(Row(id: "personal", label: tr("Personal list"), value: report.summary))
            for group in app.meetingStats {
                let title = tr("Meeting") + " · " + date(group.date) + " · " + date(group.date, day: false)
                result.append(Row(id: group.id, label: title, value: group.totals.total))
            }
        } else {
            let titles = Dictionary(uniqueKeysWithValues: app.board.items.map { ($0.id, $0.title) })
            for (id, task) in (current?.totals ?? report.totals).tasks {
                result.append(Row(id: String(id), label: "#\(id)   " + (titles[id] ?? tr("Removed task")), value: task))
            }
        }
        return result.sorted { $0.value.seconds == $1.value.seconds ? $0.label < $1.label : $0.value.seconds > $1.value.seconds }
    }

    private var total: TaskTime {
        if overall {
            return app.meetingStats.reduce(into: report.summary) { $0.add($1.totals.total) }
        }
        return current?.totals.total ?? report.summary
    }

    private func metric(_ value: String, _ title: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 14*u) {
            Label(title, systemImage: icon).foregroundStyle(color)
                .font(.system(size: 18*u, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.68)
            Text(value).font(.system(size: 38*u, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.64)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(22*u)
            .background(color.opacity(0.085), in: RoundedRectangle(cornerRadius: 17*u))
    }

    @ViewBuilder private var skydiveMetrics: some View {
        let totals = current?.totals ?? report.totals
        let meetings = overall ? app.meetingStats : []
        let active = meetings.reduce(totals.skydiveActive) { $0 + $1.totals.skydiveActive }
        let idle = meetings.reduce(totals.skydiveIdle) { $0 + $1.totals.skydiveIdle }
        if app.appearance.skyWatch || active + idle > 0 {
            VStack(alignment: .leading, spacing: 7*u) {
                HStack(spacing: 15*u) {
                    Label(tr("Skydive active"), systemImage: "waveform").foregroundStyle(Color.mintAccent)
                    Text(duration(active))
                    Divider().frame(height: 20*u)
                    Label(tr("Idle listening"), systemImage: "mic.fill").foregroundStyle(Color.amber)
                    Text(duration(idle))
                }.font(.system(size: 18*u, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                Text(tr("Skydive time reflects optional local status observation only.")).foregroundStyle(Color.muted)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22*u).padding(.vertical, 13*u)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 15*u))
        }
    }

    private func picker(_ id: String, title: String, detail: String, active: Bool, icon: String, run: @escaping () -> Void) -> some View {
        ZStack {
            HStack(spacing: 14*u) {
                Image(systemName: icon).font(.system(size: 19*u)).frame(width: 26*u)
                    .foregroundStyle(active ? Color.mintAccent : Color.muted)
                VStack(alignment: .leading, spacing: 5*u) {
                    Text(title).font(.system(size: 18*u, weight: .semibold))
                    Text(detail).font(.system(size: 15*u)).monospacedDigit().foregroundStyle(Color.muted)
                }.lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 2)
                if active { Image(systemName: "chevron.right").foregroundStyle(Color.mintAccent) }
            }.padding(.horizontal, 16*u).frame(height: 78*u)
                .background(active ? Color.focusFill : .clear, in: RoundedRectangle(cornerRadius: 13*u))
                .accessibilityHidden(true)
            NativeAction(glyph: "", label: title + " · " + detail, id: "stats." + id, showsTitle: false, run: run)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.frame(height: 78*u)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 5*u) {
            if !app.meetingStats.isEmpty {
                picker("overall", title: tr("All work"), detail: tr("Personal and meetings"),
                       active: overall, icon: "square.grid.2x2") { includeMeetings = true; selection = nil }
            }
            picker("all", title: tr("All sessions"), detail: app.board.isMeeting ? tr("Meeting") : tr("Personal list"),
                   active: !overall && current == nil, icon: "chart.bar.fill") { selection = nil; includeMeetings = false }
            Divider().padding(.vertical, 10*u)
            Text(tr("Session history")).font(.system(size: 15*u, weight: .semibold)).foregroundStyle(Color.muted)
                .padding(.leading, 16*u).padding(.bottom, 6*u)
            ScrollView {
                LazyVStack(spacing: 2*u) {
                    ForEach(report.sessions) { session in
                        let live = session.id == report.liveID
                        let period = date(session.start, day: false) + " – " + (live ? tr("Live") : date(session.through, day: false))
                        picker(session.id.uuidString, title: date(session.start),
                               detail: period + "  ·  " + duration(session.totals.total.seconds),
                               active: !overall && selection == session.id, icon: live ? "waveform" : "clock") {
                            selection = session.id
                            includeMeetings = false
                        }
                    }
                }
            }
        }.padding(14*u).frame(width: 338*u)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20*u))
    }

    private func table(_ entries: [Row]) -> some View {
        let maximum = max(1, entries.first?.value.seconds ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12*u) {
                Text(overall ? tr("Lists") : tr("Tasks")).frame(maxWidth: .infinity, alignment: .leading)
                Text(tr("Focus time")).frame(width: 120*u, alignment: .trailing)
                Text(tr("Sky focus")).frame(width: 120*u, alignment: .trailing)
                Text(tr("Switches")).frame(width: 110*u, alignment: .trailing)
                Text(tr("Returns")).frame(width: 101*u, alignment: .trailing)
                Text(tr("Sky commands")).frame(width: 136*u, alignment: .trailing)
            }.font(.system(size: 16*u, weight: .medium)).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.68)
                .frame(height: 52*u)
            Divider()
            if entries.isEmpty {
                VStack(spacing: 13*u) {
                    Image(systemName: "chart.bar").font(.system(size: 42*u)).foregroundStyle(Color.mintAccent)
                    Text(tr("Your first task action starts a session.")).font(.system(size: 21*u, weight: .medium))
                    Text(tr("Earlier activity stays in History.")).foregroundStyle(Color.muted)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { row in
                            HStack(spacing: 12*u) {
                                VStack(alignment: .leading, spacing: 10*u) {
                                    Text(row.label).lineLimit(1).truncationMode(.middle).help(row.label)
                                    GeometryReader { area in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.line)
                                            Capsule().fill(Color.mintAccent.opacity(0.68))
                                                .frame(width: area.size.width * row.value.seconds / maximum)
                                        }
                                    }.frame(height: 5*u)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Text(duration(row.value.seconds)).frame(width: 120*u, alignment: .trailing)
                                Text(duration(row.value.skySeconds)).foregroundStyle(Color.mintAccent)
                                    .frame(width: 120*u, alignment: .trailing)
                                Text("\(row.value.switches)").frame(width: 110*u, alignment: .trailing)
                                Text("\(row.value.returns)").frame(width: 101*u, alignment: .trailing)
                                Text("\(row.value.skyCommands)").frame(width: 136*u, alignment: .trailing)
                            }.font(.system(size: 18*u, weight: .medium)).monospacedDigit().frame(height: 75*u)
                            Divider()
                        }
                    }
                }
            }
        }.padding(.horizontal, 24*u).padding(.bottom, 8*u)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 18*u))
    }

    var body: some View {
        let summary = total
        let extra = overall ? app.meetingStats.reduce(0) { $0 + $1.count } : 0
        let count = current == nil ? report.count + extra : 1
        let sky = (current?.totals ?? report.totals).skyCommands + (overall ? app.meetingStats.reduce(0) { $0 + $1.totals.skyCommands } : 0)
        return VStack(spacing: 22*u) {
            HStack(spacing: 15*u) {
                ThreadMark().scaleEffect(1.25*u).frame(width: 34*u)
                Text(Brand.name).font(.system(size: 25*u, weight: .bold))
                Text(" / ").foregroundStyle(Color.dim)
                Text(tr("Sessions")).font(.system(size: 24*u, weight: .semibold))
                Spacer()
                if report.liveID != nil && (selection == nil || selection == report.liveID) {
                    NativeAction(glyph: "stop.circle", label: tr("End session"), id: "stats.finish", color: .mintAccent, size: 16*u) {
                        app.refreshSessions(finish: true)
                    }.frame(width: 210*u, height: 45*u).background(Color.focusFill, in: RoundedRectangle(cornerRadius: 10*u))
                }
                NativeAction(glyph: "arrow.clockwise", label: tr("Refresh"), id: "stats.refresh", size: 17*u, showsTitle: false) {
                    app.refreshSessions()
                }.frame(width: 45*u, height: 45*u).background(Color.card, in: RoundedRectangle(cornerRadius: 10*u))
                NativeAction(glyph: "xmark", label: "Esc", id: "stats.close", size: 16*u) {
                    app.closeGuide()
                }.frame(width: 94*u, height: 45*u).background(Color.card, in: RoundedRectangle(cornerRadius: 10*u))
            }
            HStack(alignment: .top, spacing: 28*u) {
                history
                VStack(alignment: .leading, spacing: 18*u) {
                    HStack {
                        Text(current.map { date($0.start) + "   " + date($0.start, day: false) + " – " +
                            ($0.id == report.liveID ? tr("Live") : date($0.through, day: false)) }
                            ?? (overall ? tr("All work") : tr("All sessions")))
                            .font(.system(size: 32*u, weight: .semibold))
                        Spacer()
                        Text(tr("Sessions") + "   \(count)").foregroundStyle(Color.muted).monospacedDigit()
                    }.padding(.top, 8*u)
                    HStack(spacing: 12*u) {
                        metric(duration(summary.seconds), tr("Focus time"), "scope", .mintAccent)
                        metric("\(summary.switches)", tr("Switches"), "arrow.left.arrow.right", CommandInk.wait.color)
                        metric("\(summary.returns)", tr("Returns"), "arrow.uturn.backward", .amber)
                        metric("\(sky)", tr("Sky commands"), "bolt.fill", CommandInk.note.color)
                    }
                    skydiveMetrics
                    table(rows)
                    if !app.guideMessage.isEmpty { Text(app.guideMessage).foregroundStyle(Color.coral) }
                    Text(tr("Sky focus counts time after a task is selected in the Sky editor. Anyone can use that editor."))
                    Text(tr("A new session starts with the next task action. Ending a session keeps your tasks and focus."))
                }.font(.system(size: 16*u)).foregroundStyle(Color.panelText)
            }
        }.padding(.horizontal, 36*u).padding(.vertical, 28*u)
    }
}
