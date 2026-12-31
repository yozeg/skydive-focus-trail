import Foundation

struct Appearance: Equatable, Codable {
    enum Theme: String, Codable, CaseIterable {
        case graphite, ocean, plum, paper
        var colors: [String] {
            switch self {
            case .graphite: return ["#17191D", "#F4F5F7", "#68E6AD", "#FF8181"]
            case .ocean: return ["#101B2B", "#F0F7FF", "#7DD3FC", "#FFA185"]
            case .plum: return ["#21192D", "#F7F0FF", "#D5ADFF", "#FFA499"]
            case .paper: return ["#F5F6F8", "#202631", "#006348", "#AE283D"]
            }
        }
        var title: String {
            switch self {
            case .graphite: return tr("Graphite")
            case .ocean: return tr("Ocean")
            case .plum: return tr("Plum")
            case .paper: return tr("Paper")
            }
        }
    }
    static let widthRange = 408...720
    static let sizeRange = 85...135
    static let opacityRange = 70...100
    static let radiusRange = 0...30
    var language = Language.en
    var background = Theme.graphite.colors[0]
    var text = Theme.graphite.colors[1]
    var accent = Theme.graphite.colors[2]
    var alert = Theme.graphite.colors[3]
    var width = 408
    var size = 100
    var opacity = 100
    var radius = 18
    var allIcons = false
    var showNotes = true
    var hints = true
    var shield = false
    var notch = false
    var voice = false
    var skyWatch = false
    var skyIdleStop = 0

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        language = try values.decodeIfPresent(Language.self, forKey: .language) ?? language
        background = try values.decodeIfPresent(String.self, forKey: .background) ?? background
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? text
        accent = try values.decodeIfPresent(String.self, forKey: .accent) ?? accent
        alert = try values.decodeIfPresent(String.self, forKey: .alert) ?? alert
        width = try values.decodeIfPresent(Int.self, forKey: .width) ?? width
        size = try values.decodeIfPresent(Int.self, forKey: .size) ?? size
        opacity = try values.decodeIfPresent(Int.self, forKey: .opacity) ?? opacity
        radius = try values.decodeIfPresent(Int.self, forKey: .radius) ?? radius
        allIcons = try values.decodeIfPresent(Bool.self, forKey: .allIcons) ?? allIcons
        showNotes = try values.decodeIfPresent(Bool.self, forKey: .showNotes) ?? showNotes
        hints = try values.decodeIfPresent(Bool.self, forKey: .hints) ?? hints
        shield = try values.decodeIfPresent(Bool.self, forKey: .shield) ?? shield
        notch = try values.decodeIfPresent(Bool.self, forKey: .notch) ?? notch
        voice = try values.decodeIfPresent(Bool.self, forKey: .voice) ?? voice
        skyWatch = try values.decodeIfPresent(Bool.self, forKey: .skyWatch) ?? skyWatch
        skyIdleStop = try values.decodeIfPresent(Int.self, forKey: .skyIdleStop) ?? skyIdleStop
    }

    var theme: Theme? { Theme.allCases.first { $0.colors == [background, text, accent, alert] } }
    var light: Bool { Self.luminance(background) > Self.luminance(text) }
    static func luminance(_ hex: String) -> Double {
        let value = Int(hex.dropFirst(), radix:16) ?? 0
        func channel(_ shift: Int) -> Double {
            let n = Double((value >> shift) & 255) / 255
            return n <= 0.04045 ? n / 12.92 : pow((n + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
    func contrast(_ hex: String) -> Double {
        let base = Self.luminance(background)
        let value = Self.luminance(hex)
        return (max(value, base) + 0.05) / (min(value, base) + 0.05)
    }

    func validate() throws {
        guard skyIdleStop == 0 || (60...900).contains(skyIdleStop) else {
            throw Problem(tr("Use 0 or 60–900 seconds for idle stop."))
        }
        guard Self.widthRange.contains(width), Self.sizeRange.contains(size),
              Self.opacityRange.contains(opacity), Self.radiusRange.contains(radius) else {
            throw Problem(tr("Check the size limits in Appearance."))
        }
        guard [background,text,accent,alert].allSatisfy({ $0.count == 7 && $0.first == "#" && $0.dropFirst().allSatisfy(\.isHexDigit) }) else {
            throw Problem(tr("Use a six-digit color such as #7DD3FC."))
        }
        guard contrast(text) >= 4.5, contrast(accent) >= 3, contrast(alert) >= 3 else {
            throw Problem(tr("Choose colors with more contrast against the background."))
        }
    }

    // Parse and validate a copy first. UI commands never enter task history or undo.
    func applying(_ input: String) throws -> Self {
        let line = input.trimmed
        let invalid = Problem(tr("Invalid appearance command. Try ;settings for examples."))
        guard line.hasPrefix(";"), line.utf8.count <= 4096, !line.contains(where: \.isNewline) else { throw invalid }
        let commands = line.dropFirst().split(separator:";", omittingEmptySubsequences:false)
        guard commands.count <= 24 else { throw invalid }
        var next = self
        for raw in commands {
            var parts = raw.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "=" }).map(String.init)
            if parts.first == "ui" { parts.removeFirst() }
            if parts == ["reset"] {
                let lang = next.language
                next = Self()
                next.language = lang
                continue
            }
            guard parts.count == 2 else { throw invalid }
            let key = parts[0], value = parts[1]
            func number() throws -> Int {
                guard let n = Int(value) else { throw invalid }
                return n
            }
            func toggle(_ yes: String, _ no: String) throws -> Bool {
                guard [yes,no].contains(value) else { throw invalid }
                return value == yes
            }
            switch key {
            case "language","lang":
                guard let lang = Language(rawValue:value) else { throw Problem(tr("Use en, es, fr, de, it or ru.")) }
                next.language = lang
            case "theme":
                guard let preset = Theme(rawValue:value) else { throw invalid }
                let colors = preset.colors
                (next.background,next.text,next.accent,next.alert) = (colors[0],colors[1],colors[2],colors[3])
            case "accent","color": next.accent = value.uppercased()
            case "alert": next.alert = value.uppercased()
            case "text": next.text = value.uppercased()
            case "background","bg": next.background = value.uppercased()
            case "width": next.width = try number()
            case "scale","size": next.size = try number()
            case "opacity": next.opacity = try number()
            case "radius": next.radius = try number()
            case "icons": next.allIcons = try toggle("all","hover")
            case "notes": next.showNotes = try toggle("show","hide")
            case "hints": next.hints = try toggle("on","off")
            case "shield": next.shield = try toggle("on","off")
            case "notch": next.notch = try toggle("on","off")
            case "voice": next.voice = try toggle("on","off")
            case "skywatch": next.skyWatch = try toggle("on","off")
            case "skyidle": next.skyIdleStop = try number()
            default: throw invalid
            }
        }
        try next.validate()
        return next
    }
    var command: String {
        ";language \(language.rawValue); background \(background); text \(text); accent \(accent); alert \(alert)" +
        "; width \(width); size \(size); opacity \(opacity); radius \(radius); icons \(allIcons ? "all" : "hover")" +
        "; notes \(showNotes ? "show" : "hide"); hints \(hints ? "on" : "off"); shield \(shield ? "on" : "off")" +
        "; notch \(notch ? "on" : "off"); voice \(voice ? "on" : "off"); skywatch \(skyWatch ? "on" : "off"); skyidle \(skyIdleStop)"
    }

    private static let key = "threadbar.appearance.v1"
    static func load(_ defaults: UserDefaults) -> Self {
        if let data = defaults.data(forKey:key), let saved = try? JSONDecoder().decode(Self.self, from:data),
           (try? saved.validate()) != nil { return saved }
        var fresh = Self()
        fresh.allIcons = defaults.bool(forKey:"alwaysShowActions")
        fresh.showNotes = !defaults.bool(forKey:"hideNotes")
        fresh.hints = !defaults.bool(forKey:"hintsDisabled")
        return fresh
    }
    func save(_ defaults: UserDefaults) throws {
        try validate()
        defaults.set(try JSONEncoder().encode(self), forKey:Self.key)
    }
}
