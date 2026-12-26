// LoomAgents/Request.swift
// What agents say.

public import Loom
import LoomFlow

/// A line from an agent.
///
///     look                      the windows and what is in them
///     look @12 depth 3          more of one element
///     find "save" button        elements with a text
///     changes 41                what is new since epoch 41
///     press @12                 does what a click does; with `confirm` if it can't be taken back
///     set @7 "Ada"              gives a field, toggle or slider a value
///     do @7 "rename"            something the program has added
///     focus @7
///     show @9 500               brings row 500 of a list into sight
///     rows @9 500 10            describes rows without showing them
///     undo                      takes back the last step, if it was yours
///     notes                     what people have said about elements
///     note @12 "too small"      says something about one
///     done @12                  takes a note away, once what it asks for is done
///     watch                     tells what is new, as it happens
///     windows                   what `in 2 look` can be about
///     picture "/tmp/a.png"      what can be seen, as a PNG file
///     why                       what was made again since it was asked first, and because of what
///
/// `seen 41` after a command lets it fail if the element has changed since epoch 41.
public enum Request: Equatable, Sendable {
    case look(NodeID?, depth: Int)
    case find(String, Role?)
    case changes(since: UInt32)
    case rows(NodeID, from: Int, count: Int)
    case act(NodeID, Command.Action, seen: UInt32?, isConfirmed: Bool)
    case undo
    /// What people have said about elements.
    case notes
    /// Tells of changes as they come, until the connection ends.
    case watch
    /// Which windows there are.
    case windows
    /// What can be seen, written to a file.
    case picture(String)
    /// Why parts of the interface were made again.
    case why
    /// Writes down what it knows, and ends. Only programs that `loom run` has started do that.
    case rest
    case help

    public struct Mistake: Error, Equatable, Sendable { public let text: String }

    public init(_ line: String) throws(Mistake) {
        var words = try Self.words(line)
        guard let verb = words.first else { self = .help; return }
        words.removeFirst()
        func next() -> Word? { words.isEmpty ? nil : words.removeFirst() }
        func target() throws(Mistake) -> NodeID {
            guard let w = next(), let id = NodeID(w.text) else { throw Mistake(text: "\(verb.text) needs an element, such as @12") }
            return id
        }
        func number(_ what: String) throws(Mistake) -> Int {
            guard let w = next(), let n = Int(w.text), n >= 0 else { throw Mistake(text: "\(verb.text) needs \(what)") }
            return n
        }
        func act(_ id: NodeID, _ a: Command.Action) throws(Mistake) -> Request {
            var seen: UInt32?, isConfirmed = false
            while let w = next() {
                switch w.text {
                case "confirm": isConfirmed = true
                case "seen": seen = UInt32(clamping: try number("an epoch after `seen`"))
                default: throw Mistake(text: "what is \(w.text)?")
                }
            }
            return .act(id, a, seen: seen, isConfirmed: isConfirmed)
        }
        switch verb.text {
        case "look":
            var id: NodeID?, depth = 2
            while let w = next() {
                if w.text == "depth" { depth = try number("a number after `depth`"); continue }
                guard let i = NodeID(w.text) else { throw Mistake(text: "what is \(w.text)?") }
                id = i
            }
            self = .look(id, depth: depth)
        case "find":
            guard let t = next() else { throw Mistake(text: "find needs a text") }
            var role: Role?
            if let r = next() { guard let known = Role(rawValue: r.text) else { throw Mistake(text: "there is no role \(r.text)") }; role = known }
            self = .find(t.text, role)
        case "changes": self = .changes(since: UInt32(clamping: try number("an epoch")))
        case "rows": self = .rows(try target(), from: try number("the first row"), count: min(try number("how many rows"), 1000))
        case "press": self = try act(try target(), .press)
        case "focus": self = try act(try target(), .focus)
        case "set", "do":
            let id = try target()
            guard let v = next() else { throw Mistake(text: "\(verb.text) needs a text") }
            self = try act(id, verb.text == "set" ? .set(v.text) : .perform(v.text))
        case "show": let id = try target(); self = try act(id, .show(row: try number("a row")))
        case "undo": self = .undo
        case "notes": self = .notes
        case "note":
            let id = try target()
            guard let v = next() else { throw Mistake(text: "note needs a text") }
            self = try act(id, .note(v.text))
        case "done": self = try act(try target(), .note(nil))
        case "watch": self = .watch
        case "windows": self = .windows
        case "picture":
            guard let w = next() else { throw Mistake(text: "picture needs a path") }
            self = .picture(w.text)
        case "why": self = .why
        case "rest": self = .rest
        case "help": self = .help
        default: throw Mistake(text: "there is no \(verb.text); try help")
        }
    }

    private struct Word { var text: String }

    /// Splits a line at spaces. Texts with spaces are in quotes, with \" \\ and \n in them.
    private static func words(_ line: String) throws(Mistake) -> [Word] {
        var list: [Word] = [], current = "", isInside = false, isQuoted = false, isEscaped = false
        for c in line.unicodeScalars {
            if isEscaped { current.unicodeScalars.append(c == "n" ? "\n" : c); isEscaped = false; continue }
            if isQuoted {
                if c == "\\" { isEscaped = true } else if c == "\"" { isQuoted = false } else { current.unicodeScalars.append(c) }
                continue
            }
            if c == "\"" { isQuoted = true; isInside = true } else if c == " " || c == "\t" || c == "\r" || c == "\n" {
                if isInside { list.append(Word(text: current)); current = ""; isInside = false }
            } else { current.unicodeScalars.append(c); isInside = true }
        }
        if isQuoted { throw Mistake(text: "a quote isn't closed") }
        if isInside { list.append(Word(text: current)) }
        return list
    }

    public static let manual = """
    look [@id] [depth n]      what there is
    find "text" [role]        elements with a text
    changes epoch             what is new since then
    press @id [confirm]       does what a click does
    set @id "value"           fields, toggles (on, off), sliders
    do @id "name"             other actions, as they are listed in [ ]
    focus @id
    show @id row              brings a row into sight, counted from 1
    rows @id first count      describes rows without showing them
    undo                      takes back your last step
    notes                     what people have said about elements
    note @id "text"           says something about one
    done @id                  takes a note away, once what it asks for is done
    watch                     tells what is new from now on, as it happens
    windows                   which windows there are
    picture "path"            what can be seen, as a PNG file
    why                       what was made again since it was asked first, and because of what
    After a command, `seen epoch` lets it fail if the element has changed since.
    """
}

extension NodeID {
    /// "@12", or "@12.3" for the third element with that number.
    public init?(_ text: String) {
        var numbers: [UInt32] = [], n: UInt32?, isFirst = true
        for c in text.utf8 {
            if isFirst { guard c == 0x40 else { return nil }; isFirst = false; continue }
            if c == 0x2E { guard let v = n, numbers.isEmpty else { return nil }; numbers.append(v); n = nil; continue }
            guard c &- 0x30 < 10, (n ?? 0) < 200_000_000 else { return nil }
            n = (n ?? 0) &* 10 &+ UInt32(c &- 0x30)
        }
        guard let last = n else { return nil }
        numbers.append(last)
        self.init(index: Int32(numbers[0]), generation: numbers.count == 2 ? numbers[1] : 0)
    }
    public var text: String { generation == 0 ? "@\(index)" : "@\(index).\(generation)" }
}
