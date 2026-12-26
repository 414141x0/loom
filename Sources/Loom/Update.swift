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
        if !tree.leaving.isEmpty { sweep() }
        attend()
        attendToTextMenu(); attendToNotes()
        if !tree.lists.isEmpty { prepareLists() }
        if isChoosingOutside { scrollWhileChoosing(since: old.time) }
        if scale != old.scale { tree.repaintAll() }
        if width != old.width || height != old.height {
            // The canvas is as large as the window.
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
        if isFocusHidden { isFocusHidden = false; if tree.isAlive(focus) { reveal(focus.index) } }
        for g in tree.goals where tree.isAlive(g.node) { tree.go(g.node.index, to: g.child, glides: g.glides, at: time) }
        tree.goals.removeAll(keepingCapacity: true)
        turn()
        // Rows have come or texts have changed.
        if choice != nil, work.parts > 0 { showChoice() }
        placeOverlays()
        let isOther = display.update(&tree)
        work.painted = display.painted; work.copied = display.copied
        if tree.nodes[tree.root].inner > tree.epoch { tree.epoch &+= 1 }
        return isOther
    }

    /// Whether there is something to do for `update`.
    public var needsUpdate: Bool {
        flow.hasWaiting || tree.needsPaint || tree.needsSpaces || !tree.repaints.isEmpty || display.glazier.isStale || needsTicks
            || tree.boxes.needsLayout(tree.root, width: width, height: height)
    }
    /// Whether something happens by itself for which an update is needed with every frame: rows have to be made for a list that glides,
    /// or something ends. Everything else that moves needs nobody but the renderer.
    public var needsTicks: Bool { !tree.leaving.isEmpty || isWaiting || display.isGliding || isChoosingOutside || tree.isMeasuring }

    // MARK: - Layout

    private mutating func arrange() {
        if tree.boxes.needsLayout(tree.root, width: width, height: height) { arrange(tree.root, width: width, height: height) }
        for o in tree.overlays where !tree.nodes[o].flags.contains(.isLeaving) {
            let isVeil = tree.nodes[o].flags.contains(.isVeil), size = isVeil ? SIMD2(width, height) : tree.boxes[o].size
            if tree.boxes.needsLayout(o, width: size.x, height: size.y) { arrange(o, width: isVeil ? width : nil, height: isVeil ? height : nil) }
        }
    }
    /// - Parameter width: The width it has, or `nil` for as wide as it would like to be, as long as it fits into the window.
    mutating func arrange(_ n: Int32, width: Float?, height: Float?) {
        tree.boxes.solveWidths(of: n, width: width, limit: max(self.width - 16, 0))
        measure()
        tree.boxes.solveHeights(of: n, height: height, limit: max(self.height - (height == nil ? covered : 0) - 16, 0))
        work.boxes &+= tree.boxes.visits
    }

    /// Breaks texts into lines for the widths that they have got.
    private mutating func measure() {
        for n in tree.boxes.measures {
            let pad = tree.boxes[n].style.padding, width = max(tree.boxes[n].size.x - pad.start - pad.end, 0)
            if let f = tree.fields[n] { tree.boxes.setHeight(n, fit(f, width: width)); continue }
            guard let size = setter.fit(&tree.texts[n], width: width) else { continue }
            tree.boxes.setHeight(n, size.height, baseline: size.baseline)
            placeLinks(of: n)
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
        let height = height - covered
        for o in tree.overlays where !tree.nodes[o].flags.contains(.isLeaving) {
            let around = tree.anchors[o].flatMap { tree.isAlive($0) ? $0.index : nil } ?? tree.boxes[o].parent, flags = tree.nodes[o].flags
            let point = tree.points[o], anchor = point.map { Frame(x: $0.x, y: $0.y - 2, width: 0, height: 0) } ?? tree.frame(of: around), size = tree.boxes[o].size, isMirrored = tree.boxes[o].isMirrored
            var x = isMirrored ? anchor.x + anchor.width - size.x : anchor.x, y = anchor.y + anchor.height + 4, edge: Float = 8
            if flags.contains(.isGhost) { x = anchor.x + (anchor.width - size.x) / 2; y += 2 }
            if flags.contains(.isBeside) {
                let after = anchor.x + anchor.width - 2, before = anchor.x - size.x + 2, isAfter = isMirrored ? before < 8 : after + size.x <= width - 8
                x = isAfter ? after : before; y = anchor.y - 6
            } else if point != nil, pointer.isFinger, anchor.y - size.y - 24 >= 8 { x -= size.x / 2; y = anchor.y - size.y - 24
            } else if y + size.y > height - 8, anchor.y - size.y - 4 >= 8 { y = anchor.y - size.y - 4 }
            if flags.contains(.isCentered) { x = (width - size.x) / 2; y = (height - size.y) * 0.4 }
            if flags.contains(.isBelow) { x = (width - size.x) / 2; y = height - size.y; edge = 0 }
            if flags.contains(.isAtSide) { x = isMirrored ? 0 : width - size.x; y = (height - size.y) / 2; edge = 0 }
            if flags.contains(.isVeil) { x = 0; y = 0; edge = 0 }
            let place = SIMD2(max(min(x, width - edge - size.x), edge), max(min(y, height - edge - size.y), edge))
            if flags.isDisjoint(with: [.isCentered, .isBelow, .isAtSide, .isVeil]), size.x > 0, size.y > 0 {
                // It grows out of the middle of what was pressed.
                let middle = SIMD2(anchor.x + anchor.width / 2, anchor.y + anchor.height / 2), p = pointwiseMin(pointwiseMax((middle - place) / size, .zero), SIMD2(1, 1))
                if tree.spaces[o]?.place.pivot != p { tree.animate(o) { $0.pivot = p } }
            }
            if tree.boxes[o].origin != place { tree.boxes.setOrigin(o, place); tree.needsPaint = true; tree.needsSpaces = true }
        }
    }

    // MARK: - Places

    public struct Frame: Equatable, BitwiseCopyable, Sendable {
        public var x: Float, y: Float, width: Float, height: Float
        public init(x: Float, y: Float, width: Float, height: Float) { self.x = x; self.y = y; self.width = width; self.height = height }
        public func contains(_ px: Float, _ py: Float) -> Bool { px >= x && py >= y && px < x + width && py < y + height }
    }
    /// Where an element is in the window, in points.
    public func frame(of id: NodeID) -> Frame? { tree.isAlive(id) ? tree.frame(of: id.index) : nil }
    public func isAlive(_ id: NodeID) -> Bool { tree.isAlive(id) }
}
