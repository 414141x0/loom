// Loom/Update.swift
// From what has changed to what is on the screen.

import FontLayout
import LoomFlow
import LoomLayout

extension UI {
    /// Brings everything up to date.
    /// - Parameters:
    ///   - scale: Pixels in a point.
    ///   - time: When what comes out of this will be seen, in seconds from any start.
    /// - Returns: Whether there is something else to show than before.
    @discardableResult
    public mutating func update(width: Float, height: Float, scale: Float, time: Double) -> Bool {
        work = Work()
        self.time = time
        if scale != self.scale { self.scale = scale; repaintAll() }
        if width != self.width || height != self.height {
            // The sky is as large as the window.
            needsPaint = true
            self.width = width; self.height = height
            let cell = narrow0
            if cell.value != (width < 560) { edit { $0[cell] = width < 560 } }
        }
        // Rows of lists are made when it is known how much room there is, which may change how much there is.
        var rounds = 0
        repeat {
            runParts()
            arrange()
            rounds &+= 1
            let isMore = updateLists()
            if !tellSizes(), !isMore { break }
        } while rounds < 8
        turn()
        placeOverlays()
        startMotions()
        // Where things are isn't news, but those who ask get the right places.
        if needsSpaces || !boxes.moved.isEmpty { outlined = nil }
        let hadChanges = needsPaint || !painter.waiting.isEmpty || !boxes.moved.isEmpty
        paint()
        if needsSpaces || moves {
            placeSpaces()
            // A list was scrolled far. What is in it is counted from another place now.
            if needsPaint { paint(); placeSpaces() }
            needsSpaces = false
        }
        layGlass(isOther: hadChanges)
        if nodes[Int(root)].inner > epoch { epoch &+= 1 }
        let isLitAnew = glazier.takeIsNew()
        return hadChanges || painter.changed != nil || moves || isLitAnew
    }

    /// Whether there is something to do for `update`.
    public var needsUpdate: Bool { flow.hasWaiting || needsPaint || needsSpaces || moves || glazier.isStale || !painter.waiting.isEmpty || boxes.needsLayout(root, width: width, height: height) }

    // MARK: - Layout

    /// Tells those who want to know how large they are. Returns whether that is news.
    private mutating func tellSizes() -> Bool {
        if readers.isEmpty { return false }
        let known = readers
        readers = known.filter { isAlive($0.node) }
        var isNews = false
        for r in readers {
            let b = boxes[r.node.index], s = pointwiseMax(b.size - SIMD2(b.style.padding.start + b.style.padding.end, b.style.padding.top + b.style.padding.bottom), .zero)
            if r.size.value != s { edit { $0[r.size] = s }; isNews = true }
        }
        return isNews
    }

    /// Whether an element isn't kept for later.
    func isShown(_ n: Int32) -> Bool {
        var i = n
        while i >= 0 { if boxes[i].isSkipped || nodes[Int(i)].flags.contains(.isOut) { return false }; i = boxes[i].parent }
        return true
    }
    /// Shows what was kept, and puts away what is kept from now on.
    private mutating func turn() {
        let all = boxes.takeTurned() + turned
        turned.removeAll(keepingCapacity: true)
        for n in all where boxes.isUsed(n) {
            nodes[Int(n)].flags.insert(.force)
            if boxes[n].parent >= 0 { markPath(boxes[n].parent) }
            needsPaint = true; needsSpaces = true
            touch(n)
        }
        if !all.isEmpty, isAlive(focus), !isShown(focus.index) { focus(on: -1) }
    }

    private mutating func arrange() {
        if boxes.needsLayout(root, width: width, height: height) {
            boxes.solveWidths(of: root, width: width)
            measure()
            boxes.solveHeights(of: root, height: height)
            work.boxes &+= boxes.visits
        }
        for o in overlays {
            let b = boxes[o]
            guard boxes.needsLayout(o, width: b.size.x, height: b.size.y) else { continue }
            boxes.solveWidths(of: o, width: nil, limit: max(width - 16, 0))
            measure()
            boxes.solveHeights(of: o, height: nil, limit: max(height - 16, 0))
            work.boxes &+= boxes.visits
        }
    }

    /// Breaks texts into lines for the widths that they have got.
    private mutating func measure() {
        for n in boxes.measures {
            let i = Int(n), t = nodes[i].text, b = boxes[n], w = max(b.size.x - b.style.padding.start - b.style.padding.end, 0)
            if nodes[i].field >= 0 { boxes.setHeight(n, fitField(n, width: w)); continue }
            guard t >= 0, var block = texts.all[Int(t)] else { continue }
            // Without this, the array would have to copy the lines.
            texts.all[Int(t)] = nil
            let size = setter.fit(&block, width: w)
            texts.all[Int(t)] = block
            boxes.setHeight(n, size.height, baseline: size.baseline)
            work.texts &+= 1
        }
    }

    /// Puts what is over everything next to what it belongs to, on the side where there is room.
    private mutating func placeOverlays() {
        for o in overlays {
            let anchor = frame(of: boxes[o].parent), size = boxes[o].size
            var y = anchor.y + anchor.height + 4
            if y + size.y > height - 8, anchor.y - size.y - 4 >= 8 { y = anchor.y - size.y - 4 }
            y = max(min(y, height - 8 - size.y), 8)
            let x = max(min(boxes[o].isMirrored ? anchor.x + anchor.width - size.x : anchor.x, width - 8 - size.x), 8)
            let place = nodes[Int(o)].flags.contains(.isCentered) ? SIMD2(max((width - size.x) / 2, 8), max((height - size.y) * 0.4, 8)) : SIMD2(x, y)
            if boxes[o].origin != place { boxes.setOrigin(o, place); needsPaint = true; needsSpaces = true }
        }
    }

    /// Lets elements glide that were moved.
    private mutating func startMotions() {
        for n in boxes.moved {
            let i = Int(n)
            guard boxes.isUsed(n), let spring = nodes[i].motion, nodes[i].space >= 0 else { continue }
            let d = nodes[i].flags.contains(.isNew) ? birthplace(of: n) : SIMD2<Double>(SIMD2<Float>(nodes[i].painted) / scale - boxes[n].origin), k = Int(nodes[i].space)
            guard let s = spaces.all[k], d != .zero else { continue }
            func onward(_ m: Motion?, _ d: Double) -> Motion? { d == 0 && m == nil ? nil : (m ?? Motion(spring: spring, start: time, value: 0, speed: 0)).moved(by: d, at: time) }
            spaces.all[k]?.x = onward(s.x, d.x); spaces.all[k]?.y = onward(s.y, d.y)
        }
    }

    /// Where something new comes from, counted from where it belongs. Glass of one liquid splits off from the piece next to it.
    private func birthplace(of n: Int32) -> SIMD2<Double> {
        let p = boxes[n].parent, k = cluster(of: n), from = boxes[n].previous >= 0 ? boxes[n].previous : boxes[n].next
        guard nodes[Int(n)].look.glass != nil, k >= 0, nodes[Int(k)].look.reach > 0, !nodes[Int(p)].flags.contains(.isNew), from >= 0, !nodes[Int(from)].flags.contains(.isNew) else { return .zero }
        return SIMD2<Double>(boxes[from].origin - boxes[n].origin)
    }

    // MARK: - Places

    public struct Frame: Equatable, BitwiseCopyable, Sendable {
        public var x: Float, y: Float, width: Float, height: Float
        public func contains(_ px: Float, _ py: Float) -> Bool { px >= x && py >= y && px < x + width && py < y + height }
    }

    /// Where an element is in the window, in points.
    func frame(of n: Int32) -> Frame {
        // The parts can be large, and only their sum small.
        var p = SIMD2<Double>(0, 0), i = n
        while i >= 0 {
            p += SIMD2<Double>(boxes[i].origin)
            if nodes[Int(i)].flags.contains(.isOverlay) { break }
            i = boxes[i].parent
            if i >= 0, nodes[Int(i)].space >= 0, let s = spaces.all[Int(nodes[Int(i)].space)], !s.isWhole { p -= s.scroll }
        }
        return Frame(x: Float(p.x), y: Float(p.y), width: max(boxes[n].size.x, 0), height: max(boxes[n].size.y, 0))
    }
    public func frame(of id: NodeID) -> Frame? { isAlive(id) ? frame(of: id.index) : nil }
}
