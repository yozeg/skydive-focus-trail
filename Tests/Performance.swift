// Run with Tools/swift-build -O Tests/Performance.swift -o .build/performance
// No database or personal state. Build with -D PREVIOUS_CORE against the previous core.
import Foundation

@main struct Performance {
    static func measure(_ name: String, iterations: Int = 31, _ work: (Int) -> Int) {
        var samples = [Double]()
        var check = 0
        for tick in -4..<iterations {
            let start = DispatchTime.now().uptimeNanoseconds
            check &+= work(tick)
            let duration = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            if tick >= 0 { samples.append(duration) }
        }
        samples.sort()
        print(name, String(format: "median %.3f ms, p95 %.3f ms", samples[iterations / 2], samples[iterations * 95 / 100]), "check", check)
    }

    static func main() {
        let date = Date(timeIntervalSince1970: 1_750_000_000)
        for n in [40, 2500] {
            var b = Board()
            for id in 1...n {
                b.items.append(Item(id:id, title:"Topic \(id)", phase:id == 1 ? .focus : .lost,
                                    since:date.addingTimeInterval(Double(id*37 % n)), switchedTo:"Topic 1"))
            }
            b.nextID = n + 1
            measure("Context \(n)", iterations: n > 100 ? 13 : 41) { _ in b.skyContext().utf8.count }
            measure("Single task \(n)") { _ in b.skyContext(task:n).utf8.count }
            // Alternate unseen suggestions and linked tasks near the end of the list.
            let stamp = Int(date.timeIntervalSince1970)
            let cards = (0..<24).map { index -> Weekly.Card in
                let task = index.isMultiple(of: 2) ? nil : n - index
                return Weekly.Card(id: "sample-\(index)", title: "Review \(index)", status: .check, at: stamp,
                                   summary: "Review", next: "Check feedback", refs: ["Sample"],
                                   task: task, original: task.map { "Topic \($0)" })
            }
            let week = Weekly(through: stamp, coverage: "Synthetic", cards: cards)
            measure("Weekly brief \(n)", iterations: 13) { _ in week.context(b, now: stamp).utf8.count }
            for i in b.items.indices where i > n/5 { b.items[i].phase = .done }
            measure("List partitions \(n)") { _ in
                #if PREVIOUS_CORE
                let lost = b.ordered.filter { $0.phase == .lost }
                let rest = b.ordered.filter { ![.done, .lost, .focus].contains($0.phase) }
                #else
                let active = b.orderedOpen
                let lost = active.filter { $0.phase == .lost }
                let rest = active.filter { ![.lost, .focus].contains($0.phase) }
                #endif
                return lost.count + rest.count + (lost.last?.id ?? 0)
            }
        }
        var records = [WorkSession]()
        for i in 0..<1500 {
            var r = WorkSession(start:date.addingTimeInterval(-Double(i*600)))
            for j in 0..<24 { r.totals.tasks[(i+j)%120] = TaskTime(seconds:15) }
            records.append(r)
        }
        var report = SessionReport(records, liveID:records[0].id)
        measure("Session tick 1500 x 24") { i in
            var live = records[0]
            live.totals.tasks[0]!.seconds += Double(i+4)
            #if PREVIOUS_CORE
            var next = report.sessions
            next[0] = live
            report = SessionReport(next, liveID:live.id)
            #else
            report = report.updating(live)
            #endif
            return Int(report.summary.seconds) + report.count
        }
    }
}
