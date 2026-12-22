import Foundation

// Build this against either release with Tools/swift-build. No live sockets, display or clipboard.
@main struct SkyLatency {
    static func main() throws {
        let folder = URL(fileURLWithPath:"/private/tmp/tb-bench-\(UUID().uuidString)")
        let store = Store(home:folder)
        defer {
            store.stop()
            try? FileManager.default.removeItem(at:folder)
        }
        try store.start(seeds:[])
        try store.startMeeting(["Alex","Sam"])
        func save(_ input: String) throws {
            var change = Change(store.saved,at:Date(),source:"Sky")
            try change.apply(SkyBatch(input))
            try store.commit(change)
        }
        try save("! TEST · Release\n+ Design\n+ Deadlines")
        var durations = [Double]()
        var missed = 0
        var wrong = 0
        for i in 0..<55 {
            let packet = "#2 Design \(i)\n@1 Deploy \(i)\n#3 Date \(i)\n/by Sam Send file \(i)"
            let before = store.journal.count
            let start = DispatchTime.now().uptimeNanoseconds
            try save(packet)
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            let events = store.journal.dropFirst(before)
            let focus = events.filter { $0.action == "In focus" }.compactMap(\.item)
            let notes = events.filter { $0.action == "Note" }
            if focus != [2,3] || store.saved.board.current?.id != 3 { missed += 1 }
            if notes.compactMap(\.item) != [2,1,3,3] ||
                notes.map(\.detail) != ["Design \(i)","Deploy \(i)","Date \(i)","Sam · Send file \(i)"] { wrong += 1 }
            if i >= 5 { durations.append(elapsed) }
        }
        durations.sort()
        print("n",durations.count,"median ms",(durations[24]+durations[25])/2,"p95",durations[47],
              "bad switch packets", missed, "bad note packets",wrong)
        if missed != 0 || wrong != 0 { throw Problem("Unexpected sequences") }
    }
}
