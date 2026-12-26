// Loom/Strings.swift
// Languages: what texts are, and which way they run.

import FontShaper
import LoomFlow
import LoomFoundation
import LoomLayout

/// A language and what follows from it.
public struct Locale: Equatable, Sendable {
    /// Such as "en", "pt-BR" or "ar".
    public var language: String
    public init(_ language: String = "en") { self.language = language }

    /// Without region and script.
    public var base: String {
        var s = ""
        for c in language.unicodeScalars { if c == "-" || c == "_" { break }; s.unicodeScalars.append(c) }
        return s
    }
    public var isRightToLeft: Bool { switch base { case "ar", "he", "fa", "ur", "ps", "sd", "ug", "yi", "dv", "ckb", "syr": true; default: false } }

    /// A number as it is written in the language, with its signs between thousands and before parts. Digits are those of the West, which are
    /// read everywhere.
    public func text(_ v: Double, digits: Int = 0) -> String {
        guard v.isFinite, v.magnitude < 1e15 else { return "\(v)" }
        var unit = 1
        for _ in 0..<max(digits, 0) { unit *= 10 }
        let n = Int((v.magnitude * Double(unit)).rounded(.toNearestOrAwayFromZero)), whole = String(n / unit), rest = String(n % unit)
        let (group, point) = signs, isIndian = language.hasSuffix("IN") || ["hi", "bn", "mr", "gu", "ta", "te", "kn", "ml", "pa"].contains(base)
        var out = v < 0 && n > 0 ? "\u{2212}" : "", left = whole.count
        for c in whole {
            // Thousands, and in India hundreds of them after the first.
            if left < whole.count, left == 3 || left > 3 && (isIndian ? left % 2 == 1 : left % 3 == 0) { out += group }
            out.append(c); left -= 1
        }
        if digits > 0 { out += point + String(repeating: "0", count: digits - rest.count) + rest }
        return out
    }
    public func text(_ v: Int) -> String { text(Double(v)) }
    private var signs: (group: String, point: String) {
        switch base {
        case "de" where language == "de-CH": ("\u{2019}", ".")
        case "de", "it", "nl", "id", "tr", "el", "da", "hr", "sl", "ro", "vi": (".", ",")
        case "es" where language == "es-MX": (",", ".")
        case "es", "pt": (".", ",")
        case "fr", "ru", "uk", "be", "pl", "cs", "sk", "sv", "nb", "no", "nn", "fi", "hu", "bg", "lt", "lv", "et": ("\u{202F}", ",")
        default: (",", ".")
        }
    }

    public enum Plural: UInt8, Sendable, CaseIterable { case zero, one, two, few, many, other }
    /// Which form a language has for a number of things, by the rules of Unicode's CLDR for whole numbers.
    public func plural(_ count: Int) -> Plural {
        let n = Int(count.magnitude), d = n % 10, h = n % 100
        switch base {
        case "ja", "zh", "ko", "th", "vi", "id", "ms", "lo", "my", "km", "yo", "bo", "jv": return .other
        case "fr", "hy", "ff": return n <= 1 ? .one : .other
        case "pt": return n <= 1 && language != "pt-PT" || n == 1 ? .one : .other
        case "hi", "bn", "fa", "gu", "kn", "zu", "am", "as": return n <= 1 ? .one : .other
        case "ru", "uk", "be": return d == 1 && h != 11 ? .one : (2...4).contains(d) && !(12...14).contains(h) ? .few : .many
        case "sr", "hr", "bs": return d == 1 && h != 11 ? .one : (2...4).contains(d) && !(12...14).contains(h) ? .few : .other
        case "pl": return n == 1 ? .one : (2...4).contains(d) && !(12...14).contains(h) ? .few : .many
        case "cs", "sk": return n == 1 ? .one : (2...4).contains(n) ? .few : .other
        case "lt": return d == 1 && !(11...19).contains(h) ? .one : d >= 2 && !(11...19).contains(h) ? .few : .other
        case "lv": return d == 0 || (11...19).contains(h) ? .zero : d == 1 ? .one : .other
        case "sl": return h == 1 ? .one : h == 2 ? .two : h == 3 || h == 4 ? .few : .other
        case "ro": return n == 1 ? .one : n == 0 || (1...19).contains(h) ? .few : .other
        case "he": return n == 1 ? .one : n == 2 ? .two : .other
        case "ga": return n == 1 ? .one : n == 2 ? .two : (3...6).contains(n) ? .few : (7...10).contains(n) ? .many : .other
        case "ar": return n == 0 ? .zero : n == 1 ? .one : n == 2 ? .two : (3...10).contains(h) ? .few : h >= 11 ? .many : .other
        case "cy": return n == 0 ? .zero : n == 1 ? .one : n == 2 ? .two : n == 3 ? .few : n == 6 ? .many : .other
        default: return n == 1 ? .one : .other
        }
    }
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
                if n == "n", let count { out += "\(count)" }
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
    /// A text in the language of the interface.
    public mutating func string(_ key: String, count: Int? = nil, _ values: String...) -> String {
        catalog.text(key, locale, count: count, values)
    }
}
