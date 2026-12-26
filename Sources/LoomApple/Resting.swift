// LoomApple/Resting.swift
// Lets a program go on where the one before it has ended, while somebody works on it. See `loom run`.

import Foundation
import Loom
import LoomFlow
import LoomFoundation
import LoomLight
import LoomViews

/// What a program knew when it ended: the state of its views, how far they were scrolled, and where its windows were.
///
/// Values can be written down if they are `Codable`, or an enumeration that is `CaseIterable`. Others begin anew, as does what is in objects.
struct Rest: Codable {
    /// Lets places have the same names each time, before anything is made.
    @MainActor static func begin() {
        guard path != nil else { return }
        var known: [ObjectIdentifier: Identity] = [:]
        Scope.kind = { t in
            if let k = known[ObjectIdentifier(t)] { return k }
            let new = Identity(String(reflecting: t))
            known[ObjectIdentifier(t)] = new
            return new
        }
    }

    /// Where it is written. Without that, nothing is.
    static let path = ProcessInfo.processInfo.environment["LOOM_STATE"]
    static let previous: Rest? = path.flatMap { p in
        defer { try? FileManager.default.removeItem(atPath: p) }
        return FileManager.default.contents(atPath: p).flatMap { try? JSONDecoder().decode(Rest.self, from: $0) }
    }

    /// What was in a cell, and the line in which that is declared.
    struct Value: Codable {
        var type: String, line: Int
        /// `nil` if it can't be written down.
        var text: String?

        init?(_ o: AnyObject) {
            guard let c = o as? any AnyCell else { return nil }
            type = String(reflecting: c.type); line = c.line
            switch c.anything {
            case let v as any Codable: text = (try? JSONEncoder().encode(v)).map { String(decoding: $0, as: UTF8.self) }
            case let v as any CaseIterable: text = "\(v)"
            default: break
            }
        }
        /// Gives it to a cell of the same type.
        func restore(_ o: AnyObject) {
            guard let c = o as? any AnyCell, let text, String(reflecting: c.type) == type else { return }
            func read<T: Decodable>(_ t: T.Type) -> Any? { try? JSONDecoder().decode(t, from: Data(text.utf8)) }
            func find<T: CaseIterable>(_ t: T.Type) -> Any? { t.allCases.first { "\($0)" == text } }
            let v: Any? = if let t = c.type as? any Codable.Type { read(t) } else if let t = ((c.type as? any Maybe.Type)?.wrapped ?? c.type) as? any CaseIterable.Type { find(t) } else { nil }
            if let v { c.set(anything: v) }
        }
    }

    struct Window: Codable {
        var frame: String?
        private var values: [UInt64: Value] = [:], states: [UInt64: [Value]] = [:], scrolls: [UInt64: [Double]] = [:]

        init(_ ui: borrowing UI, frame: String?) {
            self.frame = frame
            var values: [UInt64: Value] = [:], states: [UInt64: [Value]] = [:]
            ui.eachKept { path, o in
                if let s = o as? Store {
                    states[path.rawValue] = s.cells.compactMap { Value($0) }
                } else { values[path.rawValue] = Value(o) }
            }
            self.values = values; self.states = states.filter { !$0.value.isEmpty }
            for (p, s) in ui.scrolls { scrolls[p.rawValue] = [s.x, s.y] }
        }

        /// Gives back what was there, as soon as there is something that can have it.
        @MainActor var recall: (Identity, AnyObject) -> Void {
            { path, o in
                guard let s = o as? Store else { values[path.rawValue]?.restore(o); return }
                guard var left = states[path.rawValue] else { return }
                var shift: Int?
                s.recall = { o in
                    guard let new = Value(o) else { return }
                    // A line more above a view moves all that is declared in it, and the first one tells how far. If that finds nothing, it is the
                    // next one of the same type.
                    let same = left.indices.filter { left[$0].type == new.type }
                    guard let i = same.first(where: { left[$0].line + (shift ?? .max / 2) == new.line }) ?? same.first else { return }
                    let old = left.remove(at: i)
                    if shift == nil { shift = new.line - old.line }
                    old.restore(o)
                }
            }
        }
        /// How far it was scrolled.
        var places: [Identity: SIMD2<Double>] {
            Dictionary(uniqueKeysWithValues: scrolls.compactMap { $1.count == 2 ? (Identity(rawValue: $0), SIMD2($1[0], $1[1])) : nil })
        }
    }
    var appearance: Value?, windows: [Int: Window] = [:]
    @MainActor init(appearance: Cell<Appearance>) { self.appearance = Value(appearance) }

    func save() {
        guard let path = Self.path, let d = try? JSONEncoder().encode(self) else { return }
        FileManager.default.createFile(atPath: path, contents: d, attributes: [.posixPermissions: 0o600])
    }
}

private protocol Maybe { static var wrapped: Any.Type { get } }
extension Optional: Maybe { static var wrapped: Any.Type { Wrapped.self } }
