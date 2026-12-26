// LoomFlow/Part.swift
// Where a part of a value is.

/// The way from a value to a part of it, to read it and to change it where it is.
///
/// It is what a key path is, made of a closure, because Embedded Swift 6.4 has no key paths. The closure says where the part is, once, and
/// both reading and writing go through it:
///
///     extension Part<User, String> { static var name: Self { Part { $0(&$1.name) } } }
///
///     TextField("Name", text: $user[.name])
///
/// Parts of parts follow each other: `.address.appending(.city)`. Where there are key paths, `Part(\.name)` is one as well.
public struct Part<Root, Value> {
    private let visit: ((inout Value) -> Void, inout Root) -> Void
    /// What tells it from others. Two with the same lead to the same place.
    public let id: UInt64

    /// - Parameters:
    ///   - id: What else it depends on, such as the number of an element. The place where it is written tells it from all others.
    ///   - visit: Calls its first argument with the part, as in `{ $0(&$1.name) }`.
    public init(
        id: some Hashable = 0, file: StaticString = #fileID, line: UInt32 = #line, column: UInt32 = #column,
        _ visit: @escaping ((inout Value) -> Void, inout Root) -> Void
    ) {
        self.visit = visit
        var h = Hasher()
        h.combine("\(file)"); h.combine(line); h.combine(column); h.combine(id)
        self.id = UInt64(bitPattern: Int64(h.finalize()))
    }
    private init(number: UInt64, _ visit: @escaping ((inout Value) -> Void, inout Root) -> Void) { id = number; self.visit = visit }

    public func get(_ root: Root) -> Value {
        var root = root, found: Value?
        visit({ found = $0 }, &root)
        guard let found else { fatalError("A part has to call what it is given") }
        return found
    }
    /// Changes it where it is, without a copy of anything.
    public func change(_ root: inout Root, _ body: (inout Value) -> Void) {
        withoutActuallyEscaping(body) { visit($0, &root) }
    }
    public func set(_ root: inout Root, _ value: Value) { change(&root) { $0 = value } }

    public func appending<Next>(_ next: Part<Value, Next>) -> Part<Root, Next> {
        Part<Root, Next>(number: (id &* 0x9E37_79B9_7F4A_7C15) ^ next.id) { body, root in visit({ next.visit(body, &$0) }, &root) }
    }
}

extension Part where Root: MutableCollection, Root.Index: Hashable, Value == Root.Element {
    /// An element of a collection.
    public static func at(_ i: Root.Index) -> Part { Part(id: i) { $0(&$1[i]) } }
}

#if !hasFeature(Embedded)
extension Part {
    public init(_ path: WritableKeyPath<Root, Value>) { self.init(id: path) { $0(&$1[keyPath: path]) } }
}
#endif
