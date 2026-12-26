// Loom/Lists.swift
// Lists of any length, of which only what can be seen exists.

import LoomFlow
import LoomLayout

/// How high rows are, and where. Sums of blocks make both quick to find.
struct RowHeights {
    private(set) var count = 0
    private(set) var estimate: Float = 0
    /// Empty while all rows are as high as was guessed.
    private var heights: [Float] = [], sums: [Double] = []
    private static let block = 256

    mutating func reset(_ count: Int, estimate: Float) {
        if count == self.count, estimate == self.estimate { return }
        if !heights.isEmpty {
            if count < heights.count { heights.removeLast(heights.count &- count) } else { heights.append(contentsOf: repeatElement(estimate, count: count &- heights.count)) }
            sum()
        }
        self.count = count; self.estimate = estimate
    }
    private mutating func sum() {
        sums.removeAll(keepingCapacity: true)
        var i = 0
        while i < heights.count { var s = 0.0; for k in i..<min(i &+ Self.block, heights.count) { s += Double(heights[k]) }; sums.append(s); i &+= Self.block }
    }
    mutating func set(_ i: Int, _ h: Float) {
        if self[i] == h { return }
        if heights.isEmpty { heights = Array(repeating: estimate, count: count); sum() }
        sums[i / Self.block] += Double(h) - Double(heights[i])
        heights[i] = h
    }
    subscript(i: Int) -> Float { heights.isEmpty ? estimate : heights[i] }
    var total: Double { heights.isEmpty ? Double(estimate) * Double(count) : sums.reduce(0, +) }
    func top(_ i: Int) -> Double {
        if heights.isEmpty { return Double(estimate) * Double(i) }
        var y = 0.0
        for b in 0..<i / Self.block { y += sums[b] }
        for k in i / Self.block &* Self.block..<i { y += Double(heights[k]) }
        return y
    }
    /// The row at a height.
    func row(at y: Double) -> Int {
        if count == 0 { return 0 }
        if heights.isEmpty { return min(max(Int(y / Double(max(estimate, 1))), 0), count &- 1) }
        var at = 0.0, b = 0
        while b < sums.count &- 1, at + sums[b] <= y { at += sums[b]; b &+= 1 }
        var i = b &* Self.block
        while i < count &- 1, at + Double(heights[i]) <= y { at += Double(heights[i]); i &+= 1 }
        return i
    }
}

struct List {
    let node: Int32
    var heights = RowHeights()
    /// Rows that exist.
    var built = 0..<0
    /// How high the list was then.
    var high: Float = 0
    /// How far down the box of the rows begins. Rows are counted from there, so that their places stay exact however many there are.
    var base = 0.0
    /// The row that was asked for. How high it is may not be known yet.
    var wanted: Int?
    var row: (inout UI, Int) -> Void
}

extension UI {
    /// Any number of rows, of which those in sight exist.
    ///
    ///     ui.list("Files", count: files.count, rowHeight: 28, id: { files[$0].id }) { ui, i in ui.text(files[i].name) }
    ///
    /// - Parameters:
    ///   - rowHeight: About how high a row is. It doesn't have to be right.
    ///   - id: What tells rows apart. Without it, they are their numbers.
    public mutating func list<ID: Hashable>(
        _ name: String, count: Int, rowHeight: Float, id: @escaping (Int) -> ID, _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column,
        _ row: @escaping (inout UI, Int) -> Void
    ) {
        var s = style.arranged(.free)
        s.box.scrolls = .vertical
        let n = element(.list, line, column)
        if nodes[Int(n)].list < 0 { nodes[Int(n)].list = lists.add(List(node: n, row: row)) }
        let l = Int(nodes[Int(n)].list)
        lists.all[l]?.row = row
        lists.all[l]?.heights.reset(count, estimate: rowHeight)
        part(n, s, nil) { ui in ui.rows(n, id) }
        describe(n, label: name, value: "\(count)")
    }
    public mutating func list(
        _ name: String, count: Int, rowHeight: Float, _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column, _ row: @escaping (inout UI, Int) -> Void
    ) {
        list(name, count: count, rowHeight: rowHeight, id: { $0 }, style, line: line, column: column, row)
    }

    /// Makes the rows in sight.
    private mutating func rows<ID: Hashable>(_ n: Int32, _ id: (Int) -> ID) {
        guard let l = lists.all[Int(nodes[Int(n)].list)] else { return }
        let range = rowsInSight(n, l)
        lists.all[Int(nodes[Int(n)].list)]?.built = range
        lists.all[Int(nodes[Int(n)].list)]?.high = boxes[n].size.y
        let content = element(.none, 0, 1), start = l.heights.top(range.lowerBound), base = (start / 262_144).rounded(.down) * 262_144
        lists.all[Int(nodes[Int(n)].list)]?.base = base
        var s = Style.width(.fill).height(.points(Float(l.heights.total - base)))
        s.box.arrangement = .free
        s.box.place = SIMD2(0, Float(base))
        apply(s, to: content)
        fill(content) { ui in
            var y = start - base
            let outer = ui.isQuiet
            for i in range {
                // That a row gets close enough to exist is no news. How many there are, the list tells.
                ui.isQuiet = outer || !l.built.contains(i)
                ui.with(id: id(i)) { ui in
                    let r = ui.element(.row, 0, 2)
                    var s = Style.width(.fill)
                    // Where it was, so that placing it is no change to its style.
                    s.box.place = SIMD2(0, Float(y))
                    ui.apply(s, to: r)
                    ui.describe(r, label: "", value: "\(i &+ 1)")
                    ui.fill(r) { ui in l.row(&ui, i) }
                }
                y += Double(l.heights[i])
            }
            ui.isQuiet = outer
        }
    }

    /// Rows that can be seen, and half as many before and after.
    private func rowsInSight(_ n: Int32, _ l: List) -> Range<Int> {
        let count = l.heights.count, s = nodes[Int(n)].space
        if count == 0 { return 0..<0 }
        let high = Double(max(boxes[n].size.y, 100)), y = s >= 0 ? Double(spaces.all[Int(s)]?.scroll.y ?? 0) : 0
        let first = l.heights.row(at: y - high / 2), last = l.heights.row(at: y + high * 1.5)
        return first..<min(last &+ 1, count)
    }

    /// Takes over how high rows have become, and makes those that are missing. Returns whether there is more to lay out.
    mutating func updateLists() -> Bool {
        var isMore = false
        for k in lists.all.indices {
            guard let l = lists.all[k] else { continue }
            let n = l.node, content = boxes[n].first
            guard content >= 0 else { continue }
            var heights = l.heights, i = l.built.lowerBound, c = boxes[content].first, isOther = false, above = 0.0
            let scroll = Double(spaces.all[Int(nodes[Int(n)].space)]?.scroll.y ?? 0), first = heights.row(at: scroll)
            while c >= 0, i < l.built.upperBound {
                let h = boxes[c].natural.y
                if heights[i] != h { if i < first { above += Double(h - heights[i]) }; heights.set(i, h); isOther = true }
                i &+= 1; c = boxes[c].next
            }
            if isOther {
                lists.all[k]?.heights = heights
                var y = heights.top(l.built.lowerBound) - l.base
                c = boxes[content].first; i = l.built.lowerBound
                while c >= 0, i < l.built.upperBound { boxes.setOrigin(c, SIMD2(0, Float(y))); y += Double(heights[i]); i &+= 1; c = boxes[c].next }
                // What is in sight stays where it is when rows before it turn out to be higher.
                if above != 0 { spaces.all[Int(nodes[Int(n)].space)]?.scroll.y += above; needsSpaces = true }
                var s = boxes[content].style
                s.height = .points(Float(heights.total - l.base))
                boxes.setStyle(content, s, mirrored: boxes[content].isMirrored)
                isMore = true
            }
            // Only when rows in sight are missing: those around them can wait for that.
            if let l = lists.all[k], l.heights.count > 0 {
                let high = Double(boxes[n].size.y), y = Double(spaces.all[Int(nodes[Int(n)].space)]?.scroll.y ?? 0)
                let a = l.heights.row(at: y), b = min(l.heights.row(at: y + high) &+ 1, l.heights.count)
                if a < l.built.lowerBound || b > l.built.upperBound || (l.high < boxes[n].size.y * 0.7 && l.built.upperBound < l.heights.count) {
                    // Rows that go are no news either.
                    isQuiet = true
                    run(nodes[Int(n)].part)
                    isQuiet = false; isMore = true
                }
            }
        }
        if isMore { return true }
        for k in lists.all.indices {
            guard let l = lists.all[k], let i = l.wanted else { continue }
            let s = Int(nodes[Int(l.node)].space), before = spaces.all[s]?.scroll
            show(row: i, of: l.node)
            lists.all[k]?.wanted = nil
            if spaces.all[s]?.scroll != before { isMore = true }
        }
        return isMore
    }

    /// Brings a row into sight.
    mutating func show(row i: Int, of n: Int32) {
        guard nodes[Int(n)].list >= 0, let l = lists.all[Int(nodes[Int(n)].list)], l.heights.count > 0 else { return }
        let i = min(max(i, 0), l.heights.count &- 1), y = l.heights.top(i), h = Double(l.heights[i]), s = Int(nodes[Int(n)].space), high = Double(boxes[n].size.y)
        guard let now = spaces.all[s]?.scroll.y else { return }
        lists.all[Int(nodes[Int(n)].list)]?.wanted = i
        if y < now { scroll(s, to: SIMD2(0, y)) } else if y + h > now + high { scroll(s, to: SIMD2(0, y + h - high)) }
    }
}
