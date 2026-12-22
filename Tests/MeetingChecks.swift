import AppKit

extension Driver {
    func meetingSteps() -> [() throws -> Void] {
        var original = Board()
        var originalIDs = [UUID]()
        var room = UUID()
        return [
            { [self] in
                original = board
                originalIDs = events.map(\.id)
                draftChanged("Private draft")
                hide()
                try dispatchHotkey(3)
            },
            { [self] in
                guard panel.isVisible, page == .meeting, controls()["submit"] == nil else { throw Problem("meeting setup") }
                try snapshot("meeting-start")
                try press("meeting.start")
            },
            { [self] in
                guard board.participants == MeetingCommand.defaults, let id = board.meetingID, board.items.isEmpty, events.isEmpty,
                      draft.isEmpty, !hasDraft, !canUndo else { throw Problem("room isolation") }
                room = id
                draftChanged("! New version launch")
                submit()
                try press("team.to.2")
            },
            { [self] in
                guard inputMode == .delegate("Sam") else { throw Problem("delegate field") }
                draftChanged("Check the design on the phone")
                submit()
                guard board.items.last?.owner == "Sam", board.current?.id == 1 else { throw Problem("assigned task disturbed focus") }
                draftChanged("/to Alex Agree on a deadline")
                submit()
                try press("team.join")
            },
            { [self] in
                guard inputMode == .join else { throw Problem("join field") }
                draftChanged("Mia")
                submit()
                draftChanged("+ Prepare prototype")
                submit()
            },
            { [self] in
                guard board.participants.last == "Mia" else { throw Problem("third member") }
                try press("task.4.owner")
            },
            { [self] in
                try snapshot("meeting-assign")
                guard controls()["owner.unknown"] != nil else { throw Problem("unknown owner button") }
                try press("owner.3")
                guard board.items.last?.owner == "Mia", dialog == nil else { throw Problem("owner selection") }
            },
            { [self] in
                guard controls()["team.to.unknown"] != nil, controls()["team.by.unknown"] != nil else { throw Problem("unknown person buttons") }
                try press("team.filter.2")
            },
            { [self] in
                guard memberFilter == "Sam", controls()["task.3.owner"] == nil, controls()["task.2.owner"] != nil,
                      controls()["task.1.owner"] != nil else { throw Problem("member filter") }
                try snapshot("meeting-filter")
                try press("team.by")
            },
            { [self] in
                guard inputMode == .attributed(1, "Sam") else { throw Problem("author") }
                draftChanged("Check on a small screen first.")
                submit()
                guard board.current?.note.hasPrefix("Sam ·") == true else { throw Problem("named note") }
                try press("team.all")
            },
            { [self] in
                try snapshot("meeting")
                try press("help")
            },
            { [self] in
                try snapshot("meeting-guide")
                guard instructions.contains("/by Sam"), instructions.contains("/to Sam"), !instructions.contains("Private draft") else { throw Problem("team instructions") }
                let rows = controls().keys.filter { $0.hasPrefix("guide.command.") }
                guard rows.count == 38 && rows.contains("guide.command.Codex") && rows.contains("guide.command./stats") && rows.contains("guide.command./assign 3 Sam") else { throw Problem("meeting guide rows") }
                try press("instructions")
                guard clipboard.string(forType: .string) == instructions, clipboard.name != NSPasteboard.general.name else { throw Problem("QA instructions pasteboard") }
                try press("guide.close")
            },
            { [self] in
                try press("meeting")
            },
            { [self] in
                try snapshot("meeting-summary")
                guard controls()["meeting.copy"] != nil && board.meetingSummary?.contains("Mia\n• #4") == true else { throw Problem("recap") }
                try press("meeting.copy")
                guard clipboard.string(forType: .string) == recap else { throw Problem("recap pasteboard") }
                try press("meeting.end")
                guard !panel.isVisible, board == original, originalIDs == events.map(\.id),
                      draft == "Private draft" else { throw Problem("restore hidden personal board") }
                try dispatchHotkey(3)
            },
            { [self] in try press("meeting.recent") },
            { [self] in
                try snapshot("meeting-past")
                try press("meeting.resume.\(room.uuidString)")
                guard board.meetingID == room, board.items.count == 4, draft.isEmpty else { throw Problem("resume via AX") }
                draftChanged("/end")
                submit()
                guard board == original, draft == "Private draft", !panel.isVisible else { throw Problem("typed end") }
                draftChanged("")
                show()
                guard privacyCover else { throw Problem("private list shown prematurely") }
                revealPersonal()
                print("✓ meetings · direct shortcut, owners, filters, speaker, recap, restore, resume, private draft isolation")
            }
        ]
    }
}
