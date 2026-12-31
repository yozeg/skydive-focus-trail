import Foundation

enum Brand {
    static let name = "Focus Trail for SkyDive"
    static let short = "Focus Trail"
}

enum Language: String, Codable, CaseIterable {
    case en, es, fr, de, it, ru

    var nativeName: String {
        switch self {
        case .en: return "English"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .it: return "Italiano"
        case .ru: return Russian.nativeName
        }
    }
}

// English source strings double as keys. The active language is explicit so a
// new install is always English, regardless of the system's preferred languages.
enum L10n {
    private static let lock = NSLock()
    private static var active = Language.en
    static var language: Language {
        get { lock.lock(); defer { lock.unlock() }; return active }
        set { lock.lock(); defer { lock.unlock() }; active = newValue }
    }
    static var locale: Locale { Locale(identifier: language.rawValue) }
    static let resources: URL = {
        if Bundle.main.bundleURL.pathExtension == "app", let base = Bundle.main.resourceURL {
            return base
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources")
    }()
    static let catalogs: [Language: [String:String]] = {
        var result = [Language: [String:String]]()
        for language in Language.allCases {
            let path = resources.appendingPathComponent("Languages/" + language.rawValue + ".json")
            if let data = try? Data(contentsOf: path),
               let strings = try? JSONDecoder().decode([String:String].self, from:data) {
                result[language] = strings
            }
        }
        return result
    }()

    static func value(_ key: String, in lang: Language) -> String {
        lang == .en ? key : catalogs[lang]?[key] ?? key
    }

    // Substitute only placeholders in the template, never ones in user input.
    static func render(_ template: String, _ values: [String]) -> String {
        guard !values.isEmpty else { return template }
        var rest = template[...]
        var output = ""
        while let start = rest.firstIndex(of: "{"), let end = rest[start...].firstIndex(of: "}") {
            output += rest[..<start]
            if let i = Int(rest[rest.index(after:start)..<end]), values.indices.contains(i) {
                output += values[i]
            } else { output += rest[start...end] }
            rest = rest[rest.index(after:end)...]
        }
        output += rest
        return output
    }

    // Only the application's known metadata can be translated. Never run a
    // translation or a command parser over a task title or free-form note.
    static func note(_ value: String) -> String {
        for key in ["Plan","Agent report","Verified","Confirm speaker"] {
            for prefix in [key, Self.value(key,in:.ru)] where value.hasPrefix(prefix + " · ") {
                return tr(key) + value.dropFirst(prefix.count)
            }
        }
        return value
    }
}

func tr(_ key: String, _ args: Any...) -> String {
    let template = L10n.value(key, in: L10n.language)
    return L10n.render(key.contains("Threadbar") ? template.replacingOccurrences(of: "Threadbar", with: Brand.short) : template,
                       args.map { String(describing:$0) })
}

// Keep new machine-readable events stable across display languages.
func recordText(_ key: String, _ args: Any...) -> String {
    L10n.render(key, args.map { String(describing:$0) })
}

extension Entry {
    var actionKey: String {
        let keys = Phase.allCases.map(\.key) + ["Lost focus", "Action undone", "New task", "Confirm assignee",
            "Shared task", "New participant", "Renamed", "Window unlinked", "Window linked",
            "Reminder changed", "Note", "Left after a break", "Switched tasks", "Focus confirmed",
            "Needs input", "Question cleared", "Corrected", "Rule saved", "Rule cleared",
            "Codex active", "Codex interrupted", "Codex ready", "Subagent done", "Codex finished"]
        return keys.first { action == L10n.value($0, in:.ru) } ?? action
    }
    var displayAction: String {
        for prefix in ["Assigned to ", L10n.value("Assigned to ",in:.ru)] where action.hasPrefix(prefix) {
            return tr("Assigned to {0}", String(action.dropFirst(prefix.count)))
        }
        for prefix in ["Snapshot · ", Russian.snapshotPrefix] where action.hasPrefix(prefix) {
            for phase in Phase.allCases {
                for suffix in [" · " + phase.key, " · " + L10n.value(phase.key, in:.ru)] where action.hasSuffix(suffix) {
                    return tr("Snapshot · {0} · {1}", String(action.dropFirst(prefix.count).dropLast(suffix.count)), phase.label)
                }
            }
        }
        return tr(actionKey)
    }
    var displaySource: String {
        for key in ["Startup","Panel","Timer","Hook"] where source == key || source == L10n.value(key,in:.ru) { return tr(key) }
        return source
    }
    var displayDetail: String {
        if actionKey == "Note" || actionKey == "Corrected" { return L10n.note(detail) }
        if let message { return message.render(L10n.language) }
        guard action != actionKey || action.hasPrefix(L10n.value("Assigned to ",in:.ru)) else { return detail }
        return Russian.history(detail, action:actionKey) ?? detail
    }
}

// Store structured metadata alongside the English history API. Old entries
// without this field are still readable, and no user text is rewritten.
enum HistoryMessage: Codable {
    case idle(Double)
    case focused(Double, String?)
    case away(Double, String?)
    case lost(String?, Double)
    case renamed(String)
    case owner(String)
    case delay(Double)

    func render(_ language: Language) -> String {
        func format(_ key: String, _ values: String...) -> String {
            L10n.render(L10n.value(key, in:language), values)
        }
        func span(_ interval: Double) -> String {
            let s = max(0,Int(interval))
            if s < 60 { return format("{0}s",String(s)) }
            if s < 3600 { return format("{0} min",String(s/60)) }
            return format("{0}h {1}m",String(s/3600),String(s/60%60))
        }
        switch self {
        case .idle(let t): return format("No input for {0}. Focus retained.",span(t))
        case .lost(let title,let t): return format("{1} since switching to “{0}”.", title ?? format("another task"), span(t))
        case .focused(let t,let title):
            if let title { return format("In focus {0} → {1}",span(t),title) }
            return format("In focus {0}",span(t))
        case .away(let t,let next):
            return format("Away for {0}",span(t)) + (next.map { format(" · switched to “{0}”",$0) } ?? "")
        case .renamed(let name): return format("Previously “{0}”",name)
        case .owner(let name): return format("Previously assigned to ") + name
        case .delay(let seconds): return span(seconds)
        }
    }
}
