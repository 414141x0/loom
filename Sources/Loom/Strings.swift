// Loom/Strings.swift
// Languages: what texts are, and which way they run.

import FontShaper
import LoomFlow
import LoomFoundation
import LoomLayout
public import LocaleKit

/// A language, and how it writes numbers, dates and lists. `import LocaleKit` for days, calendars and orders.
public typealias Locale = LocaleKit.Locale

extension Locale {
    /// Whether a text has another one in it, as somebody expects who types into a search field: accents and capitals don't matter unless they
    /// make another letter in the language. An empty one finds everything.
    public func finds(_ search: String, in text: String) -> Bool { search.isEmpty || Collator(self, kind: .search, strength: .primary).contains(search, in: text) }
}

/// Texts of an interface in several languages. The text in the program is the key, so that nothing is missing in its own language.
///
///     catalog.add("de", "{n} files", [.one: "{n} Datei", .other: "{n} Dateien"])
public struct Catalog: Sendable {
    private var entries: [String: [String: [Locale.Plural: String]]] = [:]
    public init() {}

    public mutating func add(_ language: String, _ key: String, _ text: String) { entries[language, default: [:]][key] = [.other: text] }
    public mutating func add(_ language: String, _ key: String, _ forms: [Locale.Plural: String]) {
        entries[language, default: [:]][key] = forms
    }

    /// The text for a key, in the language or its base. `{n}` becomes the count, and `{0}`, `{1}`… the values.
    public func text(_ key: String, _ locale: Locale, count: Int? = nil, _ values: [String] = []) -> String {
        let forms = entries[locale.language]?[key] ?? entries[locale.base]?[key]
        let pattern = forms.flatMap { f in count.flatMap { f[locale.plural($0)] } ?? f[.other] } ?? key
        guard count != nil || !values.isEmpty else { return pattern }
        var out = "", name: String?
        for c in pattern.unicodeScalars {
            if c == "{" { name = "" } else if c == "}", let n = name {
                if n == "n", let count { out += locale.text(count) }
                else if let i = Int(n), values.indices.contains(i) { out += values[i] }
                else { out += "{" + n + "}" }
                name = nil
            } else if name != nil { name?.unicodeScalars.append(c) } else { out.unicodeScalars.append(c) }
        }
        return out + (name.map { "{" + $0 } ?? "")
    }
}

extension UI {
    public var locale: Locale { mutating get { flow[currentLocale] } }
    /// Turns the interface to another language, and around if that one runs the other way.
    public mutating func setLocale(_ l: Locale) {
        if l == currentLocale.value { return }
        let cell = currentLocale
        edit { $0[cell] = l }
        setter.language = LanguageTag([UInt8](l.language.utf8).span)
        surroundings.isMirrored = l.isRightToLeft
        for slot in tree.parts.allSlots {
            tree.parts[slot: slot]?.surroundings.isMirrored = l.isRightToLeft
            // It has to run, whatever it was made from.
            tree.parts[slot: slot]?.input = nil
        }
        tree.boxes.setStyle(tree.root, tree.boxes[tree.root].style, mirrored: l.isRightToLeft)
        if let p = tree.parts[tree.root] { flow.stale(p.observer) }
    }
    /// The day that it is where the interface is, as far as the platform has said so.
    public var today: Day? { mutating get { flow[currentDay] } }
    public mutating func setToday(_ d: Day) { let c = currentDay; if c.value != d { edit { $0[c] = d } } }
    /// A text in the language of the interface.
    public mutating func string(_ key: String, count: Int? = nil, _ values: String...) -> String {
        catalog.text(key, locale, count: count, values)
    }
}
