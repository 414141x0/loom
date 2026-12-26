// LoomDocuments/Colouring.swift
// Colours for programs.

public import Loom

/// The colours of the words of a program. All of them can be read as well as the rest of it.
struct CodeColors {
    let word: Color, text: Color, number: Color, type: Color, comment: Color, added: Color, removed: Color
    static let dark = CodeColors(word: Color(0xFF9BCB), text: Color(0xFFB994), number: Color(0xA9C8FF), type: Color(0x86DDD2), comment: Color(0xB1B6C2), added: Color(0x8CDDA0), removed: Color(0xFFA39E))
    static let light = CodeColors(word: Color(0x9A1B73), text: Color(0x9C3410), number: Color(0x1D4FA8), type: Color(0x0B5F63), comment: Color(0x565C69), added: Color(0x11632B), removed: Color(0xA32020))
}

/// Colours a program without knowing its language well: words that most languages have, texts, numbers and comments look the same in all of them.
struct Colouring {
    private let s: [UInt8], colors: CodeColors
    private var out = RichText(), i = 0, plain = 0

    static func color(_ code: String, language: String, _ colors: CodeColors) -> RichText {
        let name = language.lowercased()
        if name == "text" || name == "txt" || name == "plain" || name == "markdown" || name == "md" { return RichText(code) }
        var c = Colouring(s: Array(code.utf8), colors: colors)
        if name == "diff" || name == "patch" { c.differences() } else { c.read(hashes: hashes.contains(name), dashes: dashes.contains(name)) }
        return c.out
    }
    private init(s: [UInt8], colors: CodeColors) { self.s = s; self.colors = colors }

    /// Languages in which a comment begins with `#`, or with `--`.
    private static let hashes: Set<String> = ["python", "py", "ruby", "rb", "sh", "bash", "zsh", "shell", "console", "yaml", "yml", "toml", "make", "makefile", "dockerfile", "perl", "r", "elixir", "nix", "cmake", ""]
    private static let dashes: Set<String> = ["sql", "lua", "haskell", "hs", "ada", "elm"]
    private static let words: Set<String> = [
        "let", "var", "const", "func", "function", "fn", "def", "class", "struct", "enum", "protocol", "interface", "trait", "impl", "extension", "type", "typealias",
        "if", "else", "elif", "for", "while", "do", "done", "then", "fi", "switch", "case", "match", "default", "break", "continue", "return", "yield", "guard", "in", "of", "where", "is", "as", "repeat", "loop",
        "import", "export", "from", "package", "module", "use", "using", "namespace", "include", "public", "private", "internal", "protected", "static", "final", "override", "open", "mut", "mutating", "inout",
        "async", "await", "throw", "throws", "try", "catch", "except", "finally", "defer", "with", "new", "delete", "self", "this", "super", "init", "true", "false", "nil", "null", "None", "True", "False", "not", "and", "or",
        "lambda", "pass", "raise", "global", "del", "some", "any", "actor", "extends", "implements", "typeof", "instanceof", "void", "int", "float", "double", "bool", "char", "unsigned", "long", "select", "insert", "update", "echo",
        "SELECT", "FROM", "WHERE", "INSERT", "INTO", "UPDATE", "DELETE", "CREATE", "TABLE", "JOIN", "LEFT", "ON", "GROUP", "ORDER", "BY", "AND", "OR", "NOT", "NULL", "AS", "VALUES", "SET", "LIMIT",
    ]

    private mutating func flush() { if plain < i { out.append(String(decoding: s[plain..<i], as: UTF8.self)); plain = i } }
    /// Adds what goes from here to `end` in a colour.
    private mutating func take(to end: Int, _ c: Color, _ t: RichText.Traits = []) {
        flush()
        out.append(String(decoding: s[i..<end], as: UTF8.self), t, color: c)
        i = end; plain = end
    }
    private func lineEnd(_ from: Int) -> Int { s[from...].firstIndex(of: 10) ?? s.count }
    private func has(_ a: UInt8, _ b: UInt8) -> Bool { i + 1 < s.count && s[i] == a && s[i + 1] == b }

    private mutating func read(hashes: Bool, dashes: Bool) {
        func isLetter(_ c: UInt8) -> Bool { c >= 128 || c == 95 || c | 32 >= 97 && c | 32 < 123 }
        func isDigit(_ c: UInt8) -> Bool { c >= 48 && c < 58 }
        while i < s.count {
            let c = s[i]
            if has(47, 47) && (i == 0 || s[i - 1] != 58) || dashes && has(45, 45) || hashes && c == 35 && (i == 0 || s[i - 1] <= 32) { take(to: lineEnd(i), colors.comment, .italic) }
            else if has(47, 42) {
                var e = i + 2
                while e < s.count, !(s[e] == 47 && s[e - 1] == 42 && e > i + 2) { e += 1 }
                take(to: min(e + 1, s.count), colors.comment, .italic)
            } else if c == 34 || c == 39 || c == 96 {
                // `'` is also a sign in names and lifetimes: without a second one on the line, it begins nothing.
                let isLong = i + 2 < s.count && s[i + 1] == c && s[i + 2] == c
                var e = i + (isLong ? 3 : 1)
                while e < s.count {
                    if s[e] == 92 { e += 2; continue }
                    if isLong ? s[e] == c && e + 2 < s.count && s[e + 1] == c && s[e + 2] == c : s[e] == c || s[e] == 10 && c != 96 { break }
                    e += 1
                }
                if c == 39, e >= s.count || s[e] == 10 { i += 1; continue }
                take(to: min(e < s.count && s[e] == 10 ? e : e + (isLong ? 3 : 1), s.count), colors.text)
            } else if isDigit(c) {
                var e = i
                while e < s.count, isDigit(s[e]) || isLetter(s[e]) || s[e] == 46 && e + 1 < s.count && isDigit(s[e + 1]) { e += 1 }
                take(to: e, colors.number)
            } else if isLetter(c) {
                var e = i
                while e < s.count, isLetter(s[e]) || isDigit(s[e]) { e += 1 }
                if Self.words.contains(String(decoding: s[i..<e], as: UTF8.self)) { take(to: e, colors.word, .bold) }
                else if c >= 65, c < 91, e - i > 1 { take(to: e, colors.type) } else { i = e }
            } else { i += 1 }
        }
        flush()
    }
    private mutating func differences() {
        while i < s.count {
            let e = min(lineEnd(i) + 1, s.count)
            switch s[i] {
            case 43: take(to: e, colors.added)
            case 45: take(to: e, colors.removed)
            case 64: take(to: e, colors.comment, .bold)
            default: i = e
            }
        }
        flush()
    }
}
