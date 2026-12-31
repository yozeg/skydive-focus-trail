import AppKit
import AVFoundation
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

// Shared by the headless session store and the AppKit Accessibility watcher.
enum SkydiveStatus: String, Codable, Equatable {
    case off, idle, listening, working
}

// Share only the bounded traversal. Observing status never needs an editor's
// value, a window title, selected text, a clipboard or a microphone.
private struct SkydiveAX {
    static let bundle = "com.openai.sky.dive"
    static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first { !$0.isTerminated }
    }

    private let deadline: TimeInterval
    init(timeout: TimeInterval) { deadline = ProcessInfo.processInfo.systemUptime + timeout }

    func prepare(_ element: AXUIElement) -> Bool {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        return remaining > 0 && AXUIElementSetMessagingTimeout(element, Float(remaining)) == .success
    }

    func string(_ element: AXUIElement, _ key: String) -> String? {
        var raw: CFTypeRef?
        guard prepare(element), AXUIElementCopyAttributeValue(element, key as CFString, &raw) == .success else { return nil }
        return raw as? String
    }

    func walk(_ app: NSRunningApplication, limit: Int, visit: (AXUIElement, String, AXUIElement) -> Void) {
        func elements(_ element: AXUIElement, _ key: String, _ count: Int) -> [AXUIElement] {
            var raw: CFArray?
            guard count > 0, prepare(element),
                  AXUIElementCopyAttributeValues(element, key as CFString, 0, count, &raw) == .success else { return [] }
            return raw as? [AXUIElement] ?? []
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        var queue = elements(root, kAXWindowsAttribute, limit).map { ($0, $0) }
        var index = 0
        while index < queue.count && ProcessInfo.processInfo.systemUptime < deadline {
            let (element, window) = queue[index]
            index += 1
            var pid: pid_t = 0
            guard AXUIElementGetPid(element, &pid) == .success, pid == app.processIdentifier,
                  let role = string(element, kAXRoleAttribute) else { continue }
            visit(element, role, window)
            if [kAXTextAreaRole, kAXTextFieldRole, kAXStaticTextRole, kAXButtonRole].contains(role) { continue }
            for child in elements(element, kAXChildrenAttribute, limit - queue.count) {
                queue.append((child, window))
            }
        }
    }
}

final class SkydiveWatcher {
    private(set) var status: SkydiveStatus = .off
    private(set) var listeningSince: Date?
    private(set) var silentListeningSeconds: TimeInterval = 0
    private var previous: Date?
    private var process: pid_t?
    private var lastStop = Date.distantPast
    private var autoStopped = false
    private var enabled = false

    func reset() {
        enabled = false
        process = nil
        status = .off
        previous = nil
        listeningSince = nil
        silentListeningSeconds = 0
        autoStopped = false
    }

    // Match control labels, never substrings of arbitrary UI text. In
    // particular, "Start listening" and "Resume" are not active states.
    private func inspect(_ app: NSRunningApplication) -> (SkydiveStatus, AXUIElement?) {
        let ax = SkydiveAX(timeout: 0.12)
        var result = SkydiveStatus.idle
        var stops = [AXUIElement]()
        ax.walk(app, limit: 60) { element, role, _ in
            let button = role == kAXButtonRole
            guard button || [kAXBusyIndicatorRole, kAXProgressIndicatorRole, kAXValueIndicatorRole,
                             kAXLevelIndicatorRole].contains(role) else { return }
            var stop = false
            for key in [kAXDescriptionAttribute, kAXTitleAttribute, kAXSubroleAttribute] {
                guard let value = ax.string(element, key) else { continue }
                switch value.trimmed.lowercased().trimmingCharacters(in: .punctuationCharacters)
                    .replacingOccurrences(of: "-", with: " ") {
                case "stop listening", "pause listening", "stop recording", "mute microphone", "mute mic",
                     "dejar de escuchar", "arrêter l’écoute", "zuhören beenden", "interrompi ascolto",
                     "остановить прослушивание":
                    result = .listening
                    stop = true
                case "listening", "recording", "mic active", "microphone active", "active mic", "active microphone",
                     "mic on", "microphone on", "axlistening", "axmicrophoneactive",
                     "escuchando", "à l’écoute", "hört zu", "in ascolto", "слушаю":
                    result = .listening
                case "pause":
                    stop = true
                case "working", "running", "thinking", "stop", "stop action", "stop working", "stop generating",
                     "stop running", "stop thinking", "axrunning", "axthinking",
                     "pensando", "réflexion en cours", "denkt nach", "sto pensando", "думаю":
                    if result != .listening { result = .working }
                default: break
                }
            }
            if button && stop { stops.append(element) }
        }
        return (result, result == .listening && stops.count == 1 ? stops.first : nil)
    }

    func update(enabled: Bool, at now: Date, idle: TimeInterval, idleStopThreshold: Int) {
        guard enabled, AXIsProcessTrusted(), let app = SkydiveAX.running else { reset(); return }
        let elapsed = now.timeIntervalSince(previous ?? now)
        if process != app.processIdentifier || elapsed > 5 || elapsed < 0 { reset() }
        self.enabled = true
        process = app.processIdentifier
        previous = now
        let (observed, stop) = inspect(app)
        status = observed
        guard status == .listening else {
            listeningSince = nil
            silentListeningSeconds = 0
            autoStopped = false
            return
        }
        if listeningSince == nil { listeningSince = now }
        else if idle >= 30 { silentListeningSeconds += min(elapsed, idle - 30) }
        if idle < 30 { silentListeningSeconds = 0 }
        let threshold = Double(idleStopThreshold)
        guard threshold > 0, !autoStopped, idle >= threshold, silentListeningSeconds >= threshold,
              now.timeIntervalSince(lastStop) >= 30, WindowTracker.idle >= threshold else { return }
        autoStopped = true
        _ = stopListening(app, button: stop)
    }

    // The manual button rechecks the target. Automatic stops use the exact
    // scan that established the idle condition, at most once per episode.
    func stopListening() -> Bool {
        guard enabled, AXIsProcessTrusted(), let app = SkydiveAX.running, app.processIdentifier == process else { return false }
        let (observed, stop) = inspect(app)
        guard observed == status, observed == .listening || observed == .working else { return false }
        return stopListening(app, button: stop)
    }

    private func stopListening(_ app: NSRunningApplication, button: AXUIElement?) -> Bool {
        guard !app.isTerminated, app.bundleIdentifier == SkydiveAX.bundle else { return false }
        lastStop = Date()
        if let button {
            AXUIElementSetMessagingTimeout(button, 0.12)
            if AXUIElementPerformAction(button, kAXPressAction as CFString) == .success { return true }
        }
        // Address both key pairs to this process. Never type into the front app.
        func escape() -> Bool {
            guard !app.isTerminated, app.bundleIdentifier == SkydiveAX.bundle,
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: false) else { return false }
            down.flags = []
            up.flags = []
            down.postToPid(app.processIdentifier)
            up.postToPid(app.processIdentifier)
            return true
        }
        guard escape() else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self] in
            guard let self, self.enabled, self.process == app.processIdentifier, AXIsProcessTrusted() else { return }
            _ = escape()
        }
        return true
    }
}

enum SkydiveComposer {
    // Only user-initiated draft buttons call this path. No pasteboard, keyboard
    // events or submission. Fail closed on ambiguous or unreadable fields.
    static func draft(_ text: String) throws {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            throw Problem(tr("Allow Threadbar in Accessibility, then try again."))
        }
        guard let app = SkydiveAX.running else { throw Problem(tr("Open Skydive first.")) }
        let problem = Problem(tr("Open Skydive’s input field and try again."))
        let ax = SkydiveAX(timeout: 0.15)
        var fields = [(editor: AXUIElement, window: AXUIElement, focused: Bool)]()
        ax.walk(app, limit: 120) { element, role, window in
            guard role == kAXTextAreaRole || role == kAXTextFieldRole else { return }
            let subrole = ax.string(element, kAXSubroleAttribute)
            var writable = DarwinBoolean(false)
            guard subrole != kAXSecureTextFieldSubrole, subrole != kAXSearchFieldSubrole, ax.prepare(element),
                  AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &writable) == .success,
                  writable.boolValue else { return }
            var raw: CFTypeRef?
            let focused = ax.prepare(element) &&
                AXUIElementCopyAttributeValue(element, kAXFocusedAttribute as CFString, &raw) == .success && raw as? Bool == true
            fields.append((element, window, focused))
        }
        let candidates = fields.count > 1 ? fields.filter(\.focused) : fields
        guard candidates.count == 1, let field = candidates.first,
              let value = ax.string(field.editor, kAXValueAttribute) else { throw problem }
        guard value.trimmed.isEmpty else { throw Problem(tr("Skydive already has a draft. Clear it first.")) }
        guard !app.isTerminated, ax.prepare(field.editor),
              AXUIElementSetAttributeValue(field.editor, kAXValueAttribute as CFString, text as CFString) == .success else {
            throw problem
        }
        AXUIElementSetAttributeValue(field.editor, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetMessagingTimeout(field.window, 0.15)
        AXUIElementPerformAction(field.window, kAXRaiseAction as CFString)
        app.activate(options: [])
    }
}

final class VoiceCues {
    private var synthesizer: AVSpeechSynthesizer?
    private var lastCue = -TimeInterval.infinity

    func silence() { synthesizer?.stopSpeaking(at: .immediate) }

    func speak(_ phrase: String, language: Language, allowed: Bool) {
        guard allowed else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastCue >= 10 else { return }
        let synthesizer = self.synthesizer ?? AVSpeechSynthesizer()
        if synthesizer.isSpeaking { return }
        let locale: String
        switch language {
        case .en: locale = "en-US"
        case .es: locale = "es-ES"
        case .fr: locale = "fr-FR"
        case .de: locale = "de-DE"
        case .it: locale = "it-IT"
        case .ru: locale = "ru-RU"
        }
        // Use only a voice already installed locally. No download or cloud fallback.
        guard let voice = AVSpeechSynthesisVoice.speechVoices().first(where: {
            $0.language == locale && $0.identifier.hasPrefix("com.apple.") && $0.voiceTraits.isEmpty
        }) else { return }
        let cue = AVSpeechUtterance(string: phrase)
        cue.voice = voice
        cue.volume = 0.4
        lastCue = now
        self.synthesizer = synthesizer
        synthesizer.speak(cue)
    }
}
