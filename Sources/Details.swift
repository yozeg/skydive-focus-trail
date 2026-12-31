import SwiftUI
import AppKit

struct TimelinePanel: View {
    @ObservedObject var app: Driver
    let id: Int?
    var item: Item? { app.board.items.first { $0.id == id } }
    var entries: [Entry] { id == nil ? Array(app.events.reversed()) : (app.taskHistory ?? []) }
    var cancelled: Set<UUID> { Set((app.events + (app.taskHistory ?? [])).compactMap(\.cancels)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let item {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(3)
                        Text(item.phase.label + (item.snapshot.map { tr(" · snapshot {0}", $0) } ?? ""))
                            .font(.system(size: 12)).foregroundStyle(item.phase.color)
                    }
                    Spacer()
                    TaskMeta(app: app, item: item)
                }
                if !app.hideNotes, let lesson = item.lesson { TaskRule(lesson: lesson) }
                TaskTools(app: app, item: item).padding(.vertical, 7)
            }
            let undone = cancelled
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { event in
                        entryView(event, undone: undone.contains(event.batch))
                    }
                    if entries.isEmpty { Text(tr("Task switches will appear here")).foregroundStyle(Color.muted).padding(.vertical, 30) }
                }
            }
        }.padding(.horizontal, 18).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    func entryView(_ event: Entry, undone: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(event.time, format: .dateTime.day().month(.abbreviated).hour().minute().locale(L10n.locale))
                Spacer()
                Text(undone ? tr("Undone") : event.displaySource)
            }.font(.system(size: 11)).foregroundStyle(Color.muted)
            if id == nil, let number = event.item {
                Button { app.navigate(.history(number)) } label: {
                    Text("#\(number)  \(event.title)").font(.system(size: 13.5, weight: .semibold)).multilineTextAlignment(.leading)
                }.buttonStyle(.plain)
            }
            Text(event.displayAction).font(.system(size: 12, weight: .medium))
                .foregroundStyle(["Lost focus","Left after a break"].contains(event.actionKey) ? Color.coral : Color.mintAccent)
            if !event.detail.isEmpty {
                Text(event.displayDetail).textSelection(.enabled).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            Rectangle().fill(Color.line).frame(height: 1).padding(.top, 7)
        }.padding(.top, 11).frame(maxWidth: .infinity, alignment: .leading).opacity(undone ? 0.55 : 1)
    }
}
