import Foundation

/// User-facing text uses this language. Service payloads, SwiftUI IDs,
/// vehicle names and user input are intentionally never translation keys.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, de, en, fr, es, it, nl, pt
    var id: String { rawValue }
    static let key = "sf.language.v1"
    static var saved: Self {
        #if LOCAL_VERIFICATION
        return .de
        #else
        return Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
        #endif
    }
    static func match(_ preference: String) -> Self {
        guard let base = preference.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first,
            let choice = Self(rawValue: String(base)), choice != .system
        else { return .en }
        return choice
    }
    var language: Self {
        self == .system ? Self.match(Locale.preferredLanguages.first ?? "en") : self
    }
    var label: String {
        switch self {
        case .system: return L("Gerätesprache")
        case .de: return "Deutsch"
        case .en: return "English"
        case .fr: return "Français"
        case .es: return "Español"
        case .it: return "Italiano"
        case .nl: return "Nederlands"
        case .pt: return "Português"
        }
    }
    var region: String {
        if Locale.current.language.languageCode?.identifier == language.rawValue,
            let current = Locale.current.region?.identifier, current.count == 2
        {
            return current
        }
        switch language {
        case .de: return "DE"
        case .fr: return "FR"
        case .es: return "ES"
        case .it: return "IT"
        case .nl: return "NL"
        case .pt: return "PT"
        default: return "US"
        }
    }
    var locale: Locale {
        let code = language.rawValue
        if Locale.current.language.languageCode?.identifier == code { return Locale.current }
        return Locale(identifier: code + "_" + region)
    }
    var localeTag: String { language.rawValue + "-" + region }
}

final class Strings: @unchecked Sendable {
    static let shared = Strings()
    private let lock = NSLock()
    private let bundles: [AppLanguage: Bundle]
    private var selected = AppLanguage.saved.language
    private init() {
        var items: [AppLanguage: Bundle] = [:]
        for choice in AppLanguage.allCases where choice != .system {
            guard let url = Bundle.main.url(forResource: choice.rawValue, withExtension: "lproj"),
                let bundle = Bundle(url: url)
            else { continue }
            items[choice] = bundle
        }
        bundles = items
    }
    var active: AppLanguage {
        get { lock.withLock { selected } }
        set {
            let code = newValue.language
            lock.withLock { selected = code }
        }
    }
    func label(_ key: String, in lang: AppLanguage) -> String {
        let choice = lang.language
        if choice == .de { return key }
        let missing = "\u{1D}"
        if let text = bundles[choice]?.localizedString(forKey: key, value: missing, table: "Localizable"),
            text != missing
        {
            return text
        }
        return bundles[.en]?.localizedString(forKey: key, value: key, table: "Localizable") ?? key
    }
    /// Exact, transient messages may still be on screen after a language change.
    /// No lookup is performed on values supplied by the user or a remote service.
    func translatedNotice(_ text: String, from old: AppLanguage) -> String {
        guard !text.isEmpty,
            let path = bundles[old]?.url(forResource: "Localizable", withExtension: "strings"),
            let data = try? Data(contentsOf: path),
            let entries = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String],
            let key = entries.first(where: { $0.value == text })?.key
        else { return text }
        return label(key, in: active)
    }
}

func L(_ key: String, _ values: Any...) -> String {
    let store = Strings.shared
    let format = store.label(key, in: store.active)
    if values.isEmpty { return format }
    // Insert at most once per slot, so a user-provided name with braces or
    // percent signs cannot act as a placeholder or format directive.
    var result = ""
    var tail = format[...]
    while let open = tail.firstIndex(of: "{"), let close = tail[open...].firstIndex(of: "}") {
        result += tail[..<open]
        if let index = Int(tail[tail.index(after: open)..<close]), values.indices.contains(index) {
            result += String(describing: values[index])
        } else {
            result += tail[open...close]
        }
        tail = tail[tail.index(after: close)...]
    }
    return result + tail
}
