// Loom/Delivery.swift
// What goes from the thread that makes an interface to the one that paints it.

/// What is new in an interface, on its way to a renderer.
///
/// Nobody waits for anybody: whoever makes the interface puts in what is new, as often as there is something, and whoever paints takes out
/// all of it at once. Only what has changed is copied.
///
///     ui.display.hand(over: &delivery)              // on the main actor
///     try renderer.take(&delivery, with: &gpu)      // on another thread
public struct Delivery: Sendable {
    /// A part of a picture of letters or symbols that is another one than before.
    public struct Patch: Sendable {
        public let page: Int, isColor: Bool, x: Int, y: Int, width: Int, height: Int
        /// Row by row, one byte per pixel, or four with colours.
        public let pixels: [UInt8]
    }
    /// How wide and high those pictures are, in pixels.
    public internal(set) var pageSize = 0
    public internal(set) var patches: [Patch] = []
    var composition = Composition(), changed: Range<Int>?, isOther = false

    public init() {}

    public var isEmpty: Bool { changed == nil && !isOther && patches.isEmpty }

    /// Whether everything is about to change at once, so that the picture before is needed once more.
    public func wipes(_ c: Composition) -> Bool { composition.wipe != nil && composition.wipe != c.wipe }
    /// Brings a composition up to date. Returns which of its instances are others than before.
    public mutating func take(into c: inout Composition) -> Range<Int>? {
        defer { changed = nil; isOther = false }
        c.follow(composition, changed: changed, isOther: isOther)
        return changed
    }
    /// Takes out the pictures.
    public mutating func takePatches() -> [Patch] { defer { patches = [] }; return patches }
}

extension Composition {
    /// Becomes the same as another one, of which only some instances differ from its own.
    mutating func follow(_ other: Composition, changed: Range<Int>?, isOther: Bool) {
        let count = other.instances.count
        if instances.count > count { instances.removeLast(instances.count &- count) }
        let known = instances.count
        if let r = changed?.clamped(to: 0..<known), !r.isEmpty { instances.replaceSubrange(r, with: other.instances[r]) }
        if known < count { instances.append(contentsOf: other.instances[known...]) }
        guard isOther else { return }
        // Everything else is small.
        var all = other
        swap(&all.instances, &instances)
        self = all
    }
}

extension Range<Int>? {
    func union(_ r: Range<Int>) -> Range<Int> { map { min($0.lowerBound, r.lowerBound)..<max($0.upperBound, r.upperBound) } ?? r }
}
