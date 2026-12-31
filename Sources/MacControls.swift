import AppKit
import Carbon.HIToolbox

final class HotKey {
    private var ref: EventHotKeyRef?
    private var callback: EventHandlerRef?
    private var meetingRef: EventHotKeyRef?
    private var skyRef: EventHotKeyRef?
    var sky: (() -> Void)?
    private(set) var skyShortcut = ""
    var meeting: (() -> Void)?
    private(set) var meetingShortcut = ""
    private var helpRef: EventHotKeyRef?
    var help: (() -> Void)?
    private(set) var helpShortcut = ""
    var run: (() -> Void)?

    func register() -> String {
        var signature = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, user in
            guard let user, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x54484252 else { return OSStatus(eventNotHandledErr) }
            let handler = Unmanaged<HotKey>.fromOpaque(user).takeUnretainedValue()
            switch id.id {
            case 1: handler.run?()
            case 2: handler.help?()
            case 3: handler.meeting?()
            case 4: handler.sky?()
            default: return OSStatus(eventNotHandledErr)
            }
            return noErr
        }, 1, &signature, Unmanaged.passUnretained(self).toOpaque(), &callback)
        if result == noErr {
            let skyID = EventHotKeyID(signature: 0x54484252, id: 4)
            if RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey | shiftKey), skyID,
                                   GetApplicationEventTarget(), 0, &skyRef) == noErr {
                skyShortcut = "Ctrl+Shift+S"
            }
            let teamID = EventHotKeyID(signature: 0x54484252, id: 3)
            if RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | shiftKey), teamID,
                                   GetApplicationEventTarget(), 0, &meetingRef) == noErr {
                meetingShortcut = "Ctrl+Shift+M"
            }
            let helpID = EventHotKeyID(signature: 0x54484252, id: 2)
            if RegisterEventHotKey(UInt32(kVK_ANSI_Slash), UInt32(controlKey | shiftKey), helpID,
                                   GetApplicationEventTarget(), 0, &helpRef) == noErr {
                helpShortcut = "⌃⇧/"
            }
            let combos = [(controlKey | shiftKey, "⌃⇧Space"), (cmdKey | shiftKey | controlKey, "⌃⇧⌘Space")]
            for (mods, text) in combos {
                let id = EventHotKeyID(signature: 0x54484252, id: 1)
                if RegisterEventHotKey(UInt32(kVK_Space), UInt32(mods), id, GetApplicationEventTarget(), 0, &ref) == noErr {
                    return text
                }
            }
        }
        return ""
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let meetingRef { UnregisterEventHotKey(meetingRef) }
        if let skyRef { UnregisterEventHotKey(skyRef) }
        if let helpRef { UnregisterEventHotKey(helpRef) }
        if let callback { RemoveEventHandler(callback) }
    }
}

final class WindowTracker {
    private var candidate: WindowLink?
    private var handled: WindowLink?
    private var seenAt = Date.distantPast
    private var matchedID: Int?
    func stillMatches(_ id: Int) -> Bool { matchedID == id }
    func reset() { handled = nil; candidate = nil; matchedID = nil; seenAt = .distantPast }

    static var idle: TimeInterval {
        guard let anyInput = CGEventType(rawValue: UInt32.max) else { return 0 }
        let seconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        return seconds.isFinite && seconds >= 0 && seconds < 1e9 ? seconds : 0
    }

    // Called only for an explicit link request or an app with an existing opt-in link.
    private func activeWindow(_ app: NSRunningApplication) -> WindowLink? {
        guard let bundle = app.bundleIdentifier, AXIsProcessTrusted() else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.15)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let element = window as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.15)
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title) == .success,
              let text = title as? String, !text.trimmed.isEmpty else { return nil }
        return WindowLink(bundle: bundle, title: text)
    }

    func bindFront() throws -> WindowLink {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            throw Problem(tr("Allow Threadbar in Accessibility, then try linking again."))
        }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              let link = activeWindow(app) else {
            throw Problem(tr("Bring the target window to the front and retry."))
        }
        handled = link
        return link
    }

    // Only the leading document/project segment is stable. An app suffix
    // ("… — Safari") can be shared by many unrelated windows.
    private func sameDocument(_ title: String, as linked: String) -> Bool {
        guard let key = linked.components(separatedBy: " — ").first?.trimmed, key.count >= 5 else { return false }
        return title.components(separatedBy: " — ").first?.trimmed.caseInsensitiveCompare(key) == .orderedSame
    }

    func openLinkedWindow(_ link: WindowLink) -> Bool {
        guard AXIsProcessTrusted(), !link.bundle.isEmpty, !link.title.trimmed.isEmpty else { return false }
        typealias Match = (app: NSRunningApplication, window: AXUIElement)
        var exact = [Match](), fallback = [Match]()
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: link.bundle) {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.15)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                  let windows = value as? [AXUIElement] else { continue }
            for window in windows {
                AXUIElementSetMessagingTimeout(window, 0.15)
                var raw: CFTypeRef?
                guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &raw) == .success,
                      let title = raw as? String else { continue }
                if title == link.title { exact.append((app, window)) }
                else if sameDocument(title, as: link.title) { fallback.append((app, window)) }
            }
        }
        let matches = exact.isEmpty ? fallback : exact
        guard matches.count == 1, let match = matches.first,
              AXUIElementPerformAction(match.window, kAXRaiseAction as CFString) == .success else { return false }
        return match.app.activate(options: [])
    }

    func update(_ board: Board, at now: Date) -> Int? {
        guard board.items.contains(where: { $0.window != nil }),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid(),
              board.items.contains(where: { $0.window?.bundle == app.bundleIdentifier && $0.window != nil }),
              Self.idle < 60, let next = activeWindow(app) else {
            return sample(nil, board, at: now)
        }
        return sample(next, board, at: now)
    }

    func sample(_ window: WindowLink?, _ board: Board, at now: Date) -> Int? {
        let linked = board.items.filter { $0.window != nil && $0.window?.bundle == window?.bundle }
        let exact = linked.filter { $0.window == window }
        let matches = exact.isEmpty ? linked.filter { item in
            guard let title = window?.title, let old = item.window?.title else { return false }
            return sameDocument(title, as: old)
        } : exact
        guard matches.count == 1, let item = matches.first, let next = item.window else {
            matchedID = nil
            candidate = nil
            handled = nil
            return nil
        }
        matchedID = item.id
        if candidate != next { candidate = next; seenAt = now }
        guard now.timeIntervalSince(seenAt) >= 60, next != handled else { return nil }
        handled = next
        return [.ready, .lost, .away].contains(item.phase) ? item.id : nil
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var dismissInput: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { dismissInput?() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let key = event.charactersIgnoringModifiers?.lowercased(),
           let editor = firstResponder as? NSTextView {
            if [36, 76].contains(event.keyCode), let sky = editor as? SkyEditor {
                if !event.isARepeat, !sky.hasMarkedText() { sky.driver?.submit(yield: true) }
                return true
            }
            switch key {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "v": editor.pasteAsPlainText(nil)
            case "x": editor.cut(nil)
            case "z": editor.undoManager?.undo()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
