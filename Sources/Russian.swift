import Foundation

// Backward compatibility with commands and event labels from the first releases.
enum Russian {
    static let nativeName = "Русский"
    static let snapshotPrefix = "Снимок · "
    static let noteAction = "Мысль"
    static let aliases = [
        "вернуться": "lost",
        "взять": "ready",
        "вопрос": "ask",
        "встреча": "meet",
        "готово": "done",
        "добавить": "add",
        "ждать": "wait",
        "ждём": "wait",
        "завершитьвстречу": "end",
        "имя": "rename",
        "инструкция": "help",
        "интервал": "delay",
        "исправить": "correct",
        "итоги": "summary",
        "кому": "to",
        "контекст": "context",
        "мысль": "note",
        "назад": "back",
        "назначить": "assign",
        "от": "by",
        "отложить": "defer",
        "отмена": "undo",
        "очередь": "queue",
        "очистить": "clear",
        "пауза": "pause",
        "продолжить": "resume",
        "сброс": "clear",
        "создать": "new",
        "справка": "help",
        "урок": "lesson",
        "участник": "join",
        "фокус": "focus",
    ]
    // Decode only the old app-generated event formats. Never process note
    // contents, speaker names or task titles as commands or as format strings.
    static func history(_ detail: String, action: String) -> String? {
        func match(_ pattern: String, _ value: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern:"^(?:" + pattern + ")$"),
                  let found = regex.firstMatch(in:value, range:NSRange(value.startIndex..., in:value)) else { return nil }
            return (1..<found.numberOfRanges).map { i in
                Range(found.range(at:i),in:value).map { String(value[$0]) } ?? ""
            }
        }
        func duration(_ s: String) -> Double? {
            if let groups = match(#"(\d+) (с|мин)"#, s), let value = Double(groups[0]) {
                return min(value, 1e12) * (groups[1] == "с" ? 1 : 60)
            }
            if let groups = match(#"(\d+) ч (\d+) мин"#, s), let h = Double(groups[0]), let m = Double(groups[1]) {
                return min(h, 1e12) * 3600 + min(m, 1e12) * 60
            }
            return nil
        }
        guard !detail.isEmpty, L10n.language != .ru else { return nil }
        let msg: HistoryMessage
        if action == "Reminder changed", let n = duration(detail) { msg = .delay(n) }
        else if action == "Renamed", let m = match("Было «(.*)»",detail) { msg = .renamed(m[0]) }
        else if detail.hasPrefix("Прежний ответственный · "), action.hasPrefix("Поручено · ") || ["Confirm assignee","Shared task"].contains(action) {
            msg = .owner(String(detail.dropFirst("Прежний ответственный · ".count)))
        } else if action == "Break", let m = match(#"Нет ввода (.+)\. Фокус сохранён\."#,detail), let n = duration(m[0]) {
            msg = .idle(n)
        } else if action == "Lost focus", let m = match(#"После перехода к «(.*)» прошло (.+)\."#, detail), let n = duration(m[1]) {
            msg = .lost(m[0] == "другой задаче" ? nil : m[0],n)
        } else {
            guard Phase.allCases.contains(where:{$0.key == action}) ||
                    ["Left after a break","Switched tasks","Focus confirmed"].contains(action) else { return nil }
            if let m = match("В фокусе (.+?)(?: → (.*))?",detail), let n = duration(m[0]) {
                msg = .focused(n,m[1].isEmpty ? nil : m[1])
            } else if let m = match("Вне фокуса (.+?)(?: · переход к «(.*)»)?",detail), let n = duration(m[0]) {
                msg = .away(n,m[1].isEmpty ? nil : m[1])
            } else { return nil }
        }
        return msg.render(L10n.language)
    }
    static func matches(_ name: String, _ input: String) -> Bool {
        forms(name).contains(input.replacingOccurrences(of: "ё", with: "е"))
    }
    // Generate forms only from the roster. Do not guess arbitrary names by edit distance.
    static func forms(_ name: String) -> Set<String> {
        let key = name.lowercased().replacingOccurrences(of: "ё", with: "е")
        guard key.count >= 3, key.allSatisfy({ ("а"..."я").contains($0) }), let last = key.last else { return [key] }
        let stem = String(key.dropLast())
        let suffixes: [String]
        switch last {
        case "й", "ь": suffixes = ["я","ю","ем","е","и"]
        case "а": suffixes = ["у","ы","и","е","ой","ою","ей"]
        case "я": suffixes = ["ю","и","е","ей","ею"]
        case "и","е","у","ы","о","ю","э": return [key]
        default: return [key, key+"у", key+"а", key+"ом", key+"е"]
        }
        return Set([key] + suffixes.map { stem + $0 })
    }

}
