#if QA
import AppKit

// Separate binary, separate socket, synthetic meeting, no reference to DataHome.url.
extension Driver {
    @objc private func endTrial() {
        let file = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/trial.stop")
        FileManager.default.createFile(atPath:file.path,contents:nil)
    }

    func runChecks() {
        let fm = FileManager.default
        let path = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(".build")
        let signal = path.appendingPathComponent("trial.stop")
        let out = path.appendingPathComponent("trial.path")
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "local.zn.threadbar").isEmpty,
              !fm.fileExists(atPath: signal.path), board.items.isEmpty,
              Driver.qaFolder.path.hasPrefix("/private/tmp/tbui-") else { NSApp.terminate(nil); return }
        key.run = { [weak self] in self?.quickInput() }
        key.sky = { [weak self] in self?.toggleSky() }
        key.help = { [weak self] in self?.toggleGuide() }
        key.meeting = { [weak self] in self?.meetingHub() }
        combo = key.register()
        guard key.skyShortcut == "Ctrl+Shift+S" else { print("Sky shortcut busy"); NSApp.terminate(nil); return }
        do {
            for line in ["/meet Alex Sam", "! TEST · Release", "+ Design", "+ Deadlines"] {
                _ = try request(Request(method:"run", text:line, id:nil, limit:nil))
            }
            guard board.isMeeting, board.current?.id == 1, board.items.count == 3 else { throw Problem("fixture") }
            let masks = NSScreen.screens.map { display -> NSWindow in
                let win = NSWindow(contentRect: display.frame, styleMask: .borderless, backing: .buffered, defer:false)
                win.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
                win.backgroundColor = NSColor(calibratedRed:0.066, green:0.09, blue:0.11, alpha:1)
                win.isReleasedWhenClosed = false
                let title = NSTextField(labelWithString: "\(Brand.short)   /   TEST\n\nPractice meeting     ·     Alex and Sam")
                title.textColor = .lightGray
                title.font = .systemFont(ofSize:22, weight:.medium)
                title.sizeToFit()
                title.setFrameOrigin(NSPoint(x:60,y:display.frame.height/2))
                win.contentView?.addSubview(title)
                let stop = NSButton(title:"Finish the review",target:self,action:#selector(endTrial))
                stop.sizeToFit()
                stop.setFrameOrigin(NSPoint(x:60,y:display.frame.height/2-60))
                win.contentView?.addSubview(stop)
                win.orderFrontRegardless()
                return win
            }
            panel.title = "\(Brand.short) · TEST"
            panel.setAccessibilityLabel(panel.title)
            panel.orderFrontRegardless()
            try Driver.qaFolder.path.write(to:out, atomically:true, encoding:.utf8)
            let start = Date()
            var seen = events.count
            let timer = Timer(timeInterval:0.05,repeats:true) { [self] clock in
                if events.count != seen {
                    seen = events.count
                    print("trial",Date().timeIntervalSince1970,seen,board.current?.id ?? -1,board.items.count)
                    fflush(stdout)
                }
                if fm.fileExists(atPath: signal.path) || Date().timeIntervalSince(start)>360 {
                    clock.invalidate()
                    for w in masks { w.orderOut(nil) }
                    hide()
                    server.stop()
                    store.stop()
                    try? fm.removeItem(at:Driver.qaFolder)
                    exit(0)
                }
            }
            RunLoop.main.add(timer,forMode:.common)
        } catch { print(error);NSApp.terminate(nil) }
    }
}
#endif
