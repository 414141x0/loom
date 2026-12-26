// LoomFoundation/Storage.swift
// Collections for data that is addressed by number.

extension UniqueArray where Element: ~Copyable {
    /// The element with a 32-bit number, as graphs and trees in flat arrays use them for links.
    ///
    /// It is accessed in place. Nobody else can hold the storage, so no write has to ask whether to copy it.
    @inlinable @inline(__always)
    public subscript(_ i: Int32) -> Element {
        _read { yield self[Int(i)] }
        _modify { yield &self[Int(i)] }
    }
}

/// Values with numbers that stay theirs. The numbers of removed values are given out again.
@frozen public struct Slots<Element>: ~Copyable {
    @usableFromInline var values = UniqueArray<Element?>()
    @usableFromInline var free: [Int32] = []

    @inlinable public init() {}

    /// How many values there are.
    @inlinable public var count: Int { values.count &- free.count }
    /// All numbers are less than this.
    @inlinable public var limit: Int32 { Int32(truncatingIfNeeded: values.count) }

    /// The value with a number, or `nil` if it was removed.
    @inlinable @inline(__always)
    public subscript(_ i: Int32) -> Element? {
        _read { yield values[i] }
        _modify { yield &values[i] }
    }

    /// Keeps a value, and returns its number.
    @inlinable public mutating func insert(_ value: Element) -> Int32 {
        if let i = free.popLast() { values[i] = value; return i }
        values.append(value)
        return limit &- 1
    }
    /// Forgets a value. Its number may be another one's from now on.
    @inlinable public mutating func remove(_ i: Int32) { values[i] = nil; free.append(i) }
}

/// Values that some of the elements of a tree have: a column of a table in which most rows are empty.
///
///     var texts = Attached<Text>()
///     texts[node] = Text("Hello")      // attaches one
///     texts[node]?.color = .red        // changes it in place
///     texts[node] = nil                // takes it away
///
/// The values are close together in slots, so that going through all of them doesn't touch the elements that have none.
/// A kind of value that nobody uses costs nothing.
@frozen public struct Attached<Value>: ~Copyable {
    @usableFromInline var slots = Slots<Value>()
    /// The element of each slot, or -1.
    @usableFromInline var elements = UniqueArray<Int32>()
    /// The slot of each element, or -1. As long as it has to be.
    @usableFromInline var places = UniqueArray<Int32>()

    @inlinable public init() {}

    /// How many elements have a value.
    @inlinable public var count: Int { slots.count }
    @inlinable public var isEmpty: Bool { slots.count == 0 }

    @inlinable public subscript(_ element: Int32) -> Value? {
        get { let s = slot(of: element); return s < 0 ? nil : slots[s] }
        _modify {
            let s = slot(of: element)
            if s >= 0 {
                yield &slots[s]
                if slots[s] == nil { slots.remove(s); elements[s] = -1; places[element] = -1 }
            } else {
                var new: Value?
                yield &new
                if let new { attach(new, to: element) }
            }
        }
    }
    /// Whether an element has a value.
    @inlinable public func has(_ element: Int32) -> Bool { slot(of: element) >= 0 }

    @usableFromInline mutating func attach(_ value: Value, to element: Int32) {
        while places.count <= Int(element) { places.append(-1) }
        let s = slots.insert(value)
        if Int(s) == elements.count { elements.append(element) } else { elements[s] = element }
        places[element] = s
    }

    // MARK: Slots

    /// All slots, also those that are free.
    @inlinable public var allSlots: Range<Int32> { 0..<slots.limit }
    /// Where the value of an element is, or -1. It stays there as long as it is attached.
    @inlinable @inline(__always)
    public func slot(of element: Int32) -> Int32 { Int(element) < places.count ? places[element] : -1 }
    /// Whose value is in a slot, or -1 if it is free.
    @inlinable public func element(at slot: Int32) -> Int32 { elements[slot] }
    @inlinable public subscript(slot s: Int32) -> Value? {
        _read { yield slots[s] }
        _modify { yield &slots[s] }
    }
}
