import AppKit
import SwiftUI

func teamColor(_ index: Int) -> Color {
    if Palette.style.light { return [Color(hex:0x175993),Color(hex:0x7A318C),Color(hex:0x915300)][index % 3] }
    return [Color(hex: 0x99caff), Color(hex: 0xe6b4ff), Color(hex: 0xffc080)][index % 3]
}

struct OwnerButton: View {
    @ObservedObject var app: Driver
    let item: Item

    var body: some View {
        let name = item.owner
        let color: Color = item.needsOwner == true ? Color.amber : name.flatMap { app.board.participants.firstIndex(of: $0) }.map(teamColor) ?? .muted
        let label = item.ownerLabel + tr(" · Assign owner · #{0}", item.id)
        HStack(spacing: 4) {
            Image(systemName: name == nil ? "person.badge.plus" : "person.fill").font(.system(size: 11))
            if name != nil || item.needsOwner == true { Text(item.ownerLabel).font(.system(size: 11.5, weight: .semibold)).lineLimit(1) }
        }.foregroundStyle(color).padding(.horizontal, 7).frame(height: 24)
            .frame(maxWidth: name == nil && item.needsOwner != true ? 31 : 92)
            .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
            .accessibilityHidden(true)
            .overlay {
                NativeAction(glyph: "", label: label, id: "task.\(item.id).owner", color: color, showsTitle: false) {
                    app.askOwner(item)
                }
            }
    }
}

struct MeetingBar: View {
    @ObservedObject var app: Driver

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                let all = app.memberFilter == nil
                NativeAction(glyph: "", label: tr("All"), id: "team.all",
                             color: all ? .ink : .panelText, size: 12) { app.memberFilter = nil }
                    .frame(width: 40, height: 31)
                    .background(all ? Color.mintAccent : Color.panelText.opacity(0.075), in: RoundedRectangle(cornerRadius: 8))
                ForEach(Array(app.board.participants.enumerated()), id: \.element) { index, person in
                    chip(person, index)
                }
                if app.board.participants.count == 2 {
                    IconButton("person.badge.plus", tr("Add third participant"), size: 14, id: "team.join") {
                        app.navigate(.board)
                        app.compose(.join)
                    }
                }
            }
            HStack(spacing: 3) {
                if let name = app.memberFilter {
                    let number = app.board.items.filter { $0.owner == name && $0.phase != .done }.count
                    Text(tr("Open · {0}", number)).fontWeight(.medium)
                    Spacer()
                    if let current = app.board.current {
                        NativeAction(glyph: "quote.bubble", label: tr("Note · {0} → #{1}", name, current.id),
                                     id: "team.by", color: .mintAccent, size: 12) {
                            app.navigate(.board)
                            app.compose(.attributed(current.id, name))
                        }.frame(maxWidth: 229).frame(height: 23)
                    }
                } else {
                    Text(tr("Name to filter · + to assign"))
                    Spacer()
                    Text(tr("Unknown")).foregroundStyle(Color.amber)
                    IconButton("person.crop.circle.badge.questionmark", tr("Task with no assignee"), color: .amber,
                               id: "team.to.unknown") {
                        app.navigate(.board)
                        app.compose(.delegate("?"))
                    }
                    IconButton("quote.bubble", tr("Comment with no speaker"), color: .amber, id: "team.by.unknown") {
                        guard let current = app.board.current else { return }
                        app.navigate(.board)
                        app.compose(.attributed(current.id, "?"))
                    }.disabled(app.board.current == nil)
                }
            }.font(.system(size: 11.5)).lineLimit(1).foregroundStyle(Color.muted)
                .padding(.horizontal, 4).frame(height: 23)
        }.padding(.horizontal, 13).padding(.bottom, 7)
    }

    func chip(_ person: String, _ index: Int) -> some View {
        let color = teamColor(index)
        let selected = app.memberFilter == person
        return HStack(spacing: 1) {
            NativeAction(glyph: "", label: person, id: "team.filter.\(index+1)",
                         color: selected ? .ink : color, size: 12.5) {
                app.memberFilter = selected ? nil : person
            }.frame(maxWidth: .infinity)
            Rectangle().fill((selected ? Color.ink : color).opacity(0.26)).frame(width: 1, height: 15)
            IconButton("plus", tr("Assign to · {0}", person), color: selected ? .ink : color,
                       size: 12, id: "team.to.\(index+1)") {
                app.navigate(.board)
                app.compose(.delegate(person))
            }
        }.padding(.leading, 3).padding(.trailing, 2).frame(maxWidth: .infinity).frame(height: 31)
            .background(selected ? color : color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct MeetingHub: View {
    @ObservedObject var app: Driver
    @State private var names = MeetingCommand.defaults + [""]
    @State private var showRecent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if app.board.isMeeting { summary } else { setup }
            if let warning = app.warning {
                Text(warning).font(.system(size: 12)).foregroundStyle(Color.coral)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.horizontal, 17).padding(.bottom, 17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func start() {
        app.beginMeeting(names[2].trimmed.isEmpty ? Array(names.prefix(2)) : names)
    }

    private var setup: some View {
        Group {
            HStack(spacing: 10) {
                Image(systemName: "person.2.fill").font(.system(size: 21)).foregroundStyle(Color.mintAccent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("One shared focus")).font(.system(size: 16, weight: .semibold))
                    Text(tr("2–3 people and one Skydive")).foregroundStyle(Color.muted)
                }
                Spacer()
            }.padding(13).background(Color.focusFill, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 9) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 8) {
                        Image(systemName: "\(i+1).circle.fill").font(.system(size: 17)).foregroundStyle(teamColor(i))
                        TextField(i == 2 ? tr("Optional third person") : tr("Participant name"), text: $names[i])
                            .textFieldStyle(.plain).font(.system(size: 14))
                            .accessibilityLabel(tr("Participant {0}", i+1)).accessibilityIdentifier("threadbar.team.name.\(i+1)")
                            .onSubmit { start() }
                    }.padding(.horizontal, 11).frame(height: 35)
                        .background(Color.panelText.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            NativeAction(glyph: "play.fill", label: tr("Start meeting"), id: "meeting.start", color: .ink, size: 14) {
                start()
            }.frame(maxWidth: .infinity).frame(height: 38)
                .background(Color.mintAccent, in: RoundedRectangle(cornerRadius: 9))
            Label(tr("Separate list and history. Personal tasks stay hidden. End the meeting to save it and hide the panel."),
                  systemImage: "rectangle.on.rectangle").font(.system(size: 12)).lineSpacing(2)
                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            if !app.recents.isEmpty {
                NativeAction(glyph: showRecent ? "chevron.up" : "clock.arrow.circlepath",
                             label: tr("Past meetings · {0}", app.recents.count), id: "meeting.recent", color: .mintAccent) {
                    showRecent.toggle()
                }.frame(height: 28)
                if showRecent {
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            ForEach(app.recents) { meeting in recent(meeting) }
                        }
                    }
                }
            }
            if !showRecent {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Ask Skydive")).font(.headline)
                    Text(tr("“Start a meeting with Alex and Sam about the launch. Assign the mockup to Sam.”"))
                        .font(.system(size: 13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    Text(tr("Name the assignee explicitly. Threadbar doesn’t record Zoom audio."))
                        .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.panelText.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            }
            Spacer(minLength: 0)
        }
    }

    private func recent(_ meeting: MeetingInfo) -> some View {
        let stamp = Date(timeIntervalSince1970: meeting.created).formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(L10n.locale))
        let title = meeting.topic ?? tr("Untitled")
        let members = meeting.members.joined(separator: ", ")
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.semibold).lineLimit(1)
                Text("\(stamp)  ·  \(members)").font(.caption).foregroundStyle(Color.muted).lineLimit(1)
            }
            Spacer()
            Image(systemName: "arrow.up.right").foregroundStyle(Color.mintAccent)
        }.padding(10).background(Color.panelText.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
            .overlay {
                NativeAction(glyph: "", label: tr("Resume · {0} · {1} · {2}", title, members, stamp),
                             id: "meeting.resume.\(meeting.id.uuidString)", showsTitle: false) {
                    app.resumeMeeting(meeting.id)
                }
            }
    }

    private var summary: some View {
        Group {
            if let task = app.board.current {
                HStack {
                    Image(systemName: "scope")
                    Text(tr("#{0} · ", task.id) + task.title).lineLimit(2).fontWeight(.semibold)
                    Spacer()
                }.foregroundStyle(Color.mintAccent).padding(12)
                    .background(Color.focusFill, in: RoundedRectangle(cornerRadius: 10))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if app.board.items.contains(where: { $0.needsOwner == true }) { group("?", color: Color.amber) }
                    ForEach(Array(app.board.participants.enumerated()), id: \.offset) { i, member in
                        group(member, color: teamColor(i))
                    }
                    if app.board.items.contains(where: { $0.owner == nil && $0.needsOwner != true }) { group(nil, color: .mintAccent) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            NativeAction(glyph: app.summaryCopied ? "checkmark" : "doc.on.doc",
                         label: app.summaryCopied ? tr("Copied") : tr("Copy recap"), id: "meeting.copy",
                         color: .ink, size: 14) { app.copySummary() }
                .frame(maxWidth: .infinity).frame(height: 36)
                .background(Color.mintAccent, in: RoundedRectangle(cornerRadius: 9))
            NativeAction(glyph: "phone.down.fill", label: tr("End and hide"), id: "meeting.end", color: .coral, size: 14) {
                app.finishMeeting()
            }.frame(maxWidth: .infinity).frame(height: 34)
                .background(Color.coral.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
            Text(tr("The list and history stay in past meetings. The recap stays on this Mac."))
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func group(_ member: String?, color: Color) -> some View {
        let tasks = app.board.ordered.filter { ($0.needsOwner == true ? "?" : $0.owner) == member }
        return VStack(alignment: .leading, spacing: 7) {
            Label(member == "?" ? tr("Confirm assignee") : member ?? tr("Shared tasks"), systemImage: member == nil ? "person.2.fill" : "person.fill")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
            if tasks.isEmpty { Text(tr("No assignments")).font(.caption).foregroundStyle(Color.muted) }
            ForEach(tasks) { item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(tr("#{0}", item.id)).foregroundStyle(Color.muted).monospacedDigit()
                    Text(item.title).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 2)
                    Text(item.phase.label).font(.caption).foregroundStyle(item.phase.color).fixedSize()
                }
                ForEach(Array(app.summaryLines(item).enumerated()), id: \.offset) { _, note in
                    Text(L10n.note(note)).font(.caption).foregroundStyle(Color.muted).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(11).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.panelText.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }
}
