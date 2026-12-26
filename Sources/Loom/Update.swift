// Loom/Update.swift
// From what has changed to what is on the screen.

import LoomFlow
import LoomFoundation
import LoomLayout

extension UI {
    /// How large the window is, in points, and how many pixels there are in one.
    public var width: Float { display.view.width }
    public var height: Float { display.view.height }
    public var scale: Float { display.view.scale }
    /// When what was painted last is seen.
    public var time: Double { display.view.time }
    /// Counts the times that something could be told about has changed.
    public var epoch: UInt32 { tree.epoch }
    /// Whether something moves by itself, so that there has to be another frame.
    public var isMoving: Bool { display.isMoving }

    /// Brings everything up to date: parts, then layout, then the display.
    /// - Parameters:
    ///   - scale: Pixels in a point.
    ///   - time: When what comes out of this will be seen, in seconds from any start.
    /// - Returns: Whether there is something else to show than before.
    @discardableResult
    public mutating func update(width: Float, height: Float, scale: Float, time: Double) -> Bool {
        work = Work()
        let old = display.view
        display.view = Viewport(width: width, height: height, scale: scale, time: time)
        if scale != old.scale { tree.repaintAll() }
        if width != old.width || height != old.height {
            // The sky is as large as the window.
            tree.needsPaint = true
            let cell = currentNarrow
            if cell.value != (width < 560) { edit { $0[cell] = width < 560 } }
        }
        // Rows and readers are made when it is known how much room there is, which may change how much there is.
        for _ in 0..<8 {
            runParts()
            arrange()
            let isMore = updateLists()
            if !tellSizes(), !isMore { break }
        }
        turn()
        placeOverlays()
        let isOther = display.update(&tree)
        work.painted = display.painted; work.copied = display.copied
        if tree.nodes[tree.root].inner > tree.epoch { tree.epoch &+= 1 }
        return isOther
    }

    /// Whether there is something to do for `update`.
    public var needsUpdate: Bool {
        flow.hasWaiting || tree.needsPaint || tree.needsSpaces || !tree.repaints.isEmpty || display.isMoving || display.glazier.isStale
            || tree.boxes.needsLayout(tree.root, width: width, height: height)
    }

    // MARK: - Layout

    private mutating func arrange() {
        if tree.boxes.needsLayout(tree.root, width: width, height: height) { arrange(tree.root, width: width, height: height) }
        for o in tree.overlays where tree.boxes.needsLayout(o, width: tree.boxes[o].size.x, height: tree.boxes[o].size.y) {
            arrange(o, width: nil, height: nil)
        }
    }
    /// - Parameter width: The width it has, or `nil` for as wide as it would like to be, as long as it fits into the window.
    private mutating func arrange(_ n: Int32, width: Float?, height: Float?) {
        tree.boxes.solveWidths(of: n, width: width, limit: max(self.width - 16, 0))
        measure()
        tree.boxes.solveHeights(of: n, height: height, limit: max(self.height - 16, 0))
        work.boxes &+= tree.boxes.visits
    }

    /// Breaks texts into lines for the widths that they have got.
    private mutating func measure() {
        for n in tree.boxes.measures {
            let pad = tree.boxes[n].style.padding, width = max(tree.boxes[n].size.x - pad.start - pad.end, 0)
            if let f = tree.fields[n] { tree.boxes.setHeight(n, fit(f, width: width)); continue }
            guard let size = setter.fit(&tree.texts[n], width: width) else { continue }
            tree.boxes.setHeight(n, size.height, baseline: size.baseline)
            work.texts &+= 1
        }
    }

    /// Tells those who want to know how large they are. Returns whether that is news.
    private mutating func tellSizes() -> Bool {
        var isNews = false
        for slot in tree.readers.allSlots {
            guard let cell = tree.readers[slot: slot] else { continue }
            let b = tree.boxes[tree.readers.element(at: slot)], pad = b.style.padding
            let size = pointwiseMax(b.size - SIMD2(pad.start + pad.end, pad.top + pad.bottom), .zero)
            if cell.value != size { edit { $0[cell] = size }; isNews = true }
        }
        return isNews
    }

    /// Shows what was kept, and puts away what is kept from now on.
    private mutating func turn() {
        if tree.boxes.turned.isEmpty, tree.turned.isEmpty { return }
        for all in [tree.boxes.turned, tree.turned] {
            for n in all where tree.boxes.isUsed(n) { tree.repaintAll(in: n); tree.touch(n); tree.needsSpaces = true }
        }
        tree.boxes.forgetTurned(); tree.turned.removeAll(keepingCapacity: true)
        if tree.isAlive(focus), !tree.isShown(focus.index) { focus(on: -1) }
    }

    /// Puts what is over everything next to what it belongs to, on the side where there is room.
    private mutating func placeOverlays() {
        for o in tree.overlays {
            let anchor = tree.frame(of: tree.boxes[o].parent), size = tree.boxes[o].size, isMirrored = tree.boxes[o].isMirrored
            var x = isMirrored ? anchor.x + anchor.width - size.x : anchor.x, y = anchor.y + anchor.height + 4
            if y + size.y > height - 8, anchor.y - size.y - 4 >= 8 { y = anchor.y - size.y - 4 }
            if tree.nodes[o].flags.contains(.isCentered) { x = (width - size.x) / 2; y = (height - size.y) * 0.4 }
            let place = SIMD2(max(min(x, width - 8 - size.x), 8), max(min(y, height - 8 - size.y), 8))
            if tree.boxes[o].origin != place { tree.boxes.setOrigin(o, place); tree.needsPaint = true; tree.needsSpaces = true }
        }
    }

    // MARK: - Places

    public struct Frame: Equatable, BitwiseCopyable, Sendable {
        public var x: Float, y: Float, width: Float, height: Float
        public func contains(_ px: Float, _ py: Float) -> Bool { px >= x && py >= y && px < x + width && py < y + height }
    }
    /// Where an element is in the window, in points.
    public func frame(of id: NodeID) -> Frame? { tree.isAlive(id) ? tree.frame(of: id.index) : nil }
    public func isAlive(_ id: NodeID) -> Bool { tree.isAlive(id) }
}
