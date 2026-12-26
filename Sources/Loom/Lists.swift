// Loom/Lists.swift
// Lists of any length, of which only what can be seen exists.

import LoomFlow
import LoomFoundation
import LoomLayout

/// How high rows are, and where. Sums of blocks make both quick to find.
struct RowHeights {
    private(set) var count = 0
    private(set) var estimate: Float = 0
    /// Empty while all rows are as high as was guessed.
    private var heights: [Float] = [], sums: [Double] = []
    private static let block = 256

    subscript(i: Int) -> Float {
        get { heights.isEmpty ? estimate : heights[i] }
        set {
            if self[i] == newValue { return }
            if heights.isEmpty { heights = Array(repeating: estimate, count: count); sum() }
            sums[i / Self.block] += Double(newValue) - Double(heights[i])
            heights[i] = newValue
        }
    }
    mutating func reset(_ count: Int, estimate: Float) {
        if count == self.count, estimate == self.estimate { return }
        if !heights.isEmpty {
            if count < heights.count { heights.removeLast(heights.count &- count) }
            else { heights.append(contentsOf: repeatElement(estimate, count: count &- heights.count)) }
            sum()
        }
        self.count = count; self.estimate = estimate
    }
    private mutating func sum() {
        sums = stride(from: 0, to: heights.count, by: Self.block).map { i in
            heights[i..<min(i &+ Self.block, heights.count)].reduce(0) { $0 + Double($1) }
        }
    }

    var total: Double { heights.isEmpty ? Double(estimate) * Double(count) : sums.reduce(0, +) }
    /// Where a row begins.
    func top(_ i: Int) -> Double {
        if heights.isEmpty { return Double(estimate) * Double(i) }
        let b = i / Self.block
        return heights[b &* Self.block..<i].reduce(sums[..<b].reduce(0, +)) { $0 + Double($1) }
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
    /// The rows between two heights.
    func rows(from a: Double, to b: Double) -> Range<Int> { count == 0 ? 0..<0 : row(at: a)..<min(row(at: b) &+ 1, count) }
}

struct List {
    var heights = RowHeights()
    /// Rows that exist.
    var built = 0..<0
    /// How high the list was when they were made.
    var height: Float = 0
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
        _ name: String, count: Int, rowHeight: Float, id: @escaping (Int) -> ID, _ style: Style = .fills(),
        line: UInt32 = #line, column: UInt32 = #column, _ row: @escaping (inout UI, Int) -> Void
    ) {
        var s = style.arranged(.free)
        s.box.scrolls = .vertical
        let n = element(.list, line, column)
        if tree.lists.has(n) { tree.lists[n]?.row = row } else { tree.lists[n] = List(row: row) }
        tree.lists[n]?.heights.reset(count, estimate: rowHeight)
        part(n, s, nil) { ui in ui.makeRows(of: n) { Identity(id($0)) } }
        describe(n, label: name, value: "\(count)")
    }
    public mutating func list(
        _ name: String, count: Int, rowHeight: Float, _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column,
        _ row: @escaping (inout UI, Int) -> Void
    ) {
        list(name, count: count, rowHeight: rowHeight, id: { $0 }, style, line: line, column: column, row)
    }

    /// Makes the rows that can be seen, and half as many before and after.
    private mutating func makeRows(of n: Int32, _ id: (Int) -> Identity) {
        guard let l = tree.lists[n] else { return }
        let height = Double(max(tree.boxes[n].size.y, 100)), y = tree.scroll(of: n).y
        let range = l.heights.rows(from: y - height / 2, to: y + height * 1.5)
        let start = l.heights.top(range.lowerBound), base = (start / 262_144).rounded(.down) * 262_144
        tree.lists[n]?.built = range; tree.lists[n]?.height = tree.boxes[n].size.y; tree.lists[n]?.base = base
        let content = element(.none, #line, #column)
        var s = Style.width(.fill).height(.points(Float(l.heights.total - base))).place(0, Float(base))
        s.box.arrangement = .free
        apply(s, to: content)
        fill(content) { ui in
            var y = start - base
            let outer = ui.tree.isQuiet
            for i in range {
                // That a row gets close enough to exist is no news. How many there are, the list tells.
                ui.tree.isQuiet = outer || !l.built.contains(i)
                ui.with(id(i)) { ui in
                    // It is placed where it was before, so that this is no change to its style.
                    ui.makeRow(i, .width(.fill).place(0, Float(y)), l.row)
                }
                y += Double(l.heights[i])
            }
            ui.tree.isQuiet = outer
        }
    }
    private mutating func makeRow(_ i: Int, _ style: Style, _ row: (inout UI, Int) -> Void) {
        let r = element(.row, #line, #column)
        apply(style, to: r)
        describe(r, label: "", value: "\(i &+ 1)")
        fill(r) { row(&$0, i) }
    }

    /// Takes over how high rows have become, and makes those that are missing. Returns whether there is more to lay out.
    mutating func updateLists() -> Bool {
        var isMore = false
        for slot in tree.lists.allSlots {
            let n = tree.lists.element(at: slot)
            guard n >= 0 else { continue }
            if tree.takeHeights(ofRowsIn: n) { isMore = true }
            guard let l = tree.lists[n], l.heights.count > 0 else { continue }
            // Only when rows in sight are missing: those around them can wait for that.
            let height = tree.boxes[n].size.y, y = tree.scroll(of: n).y, seen = l.heights.rows(from: y, to: y + Double(height))
            let isTaller = l.height < height * 0.7 && l.built.upperBound < l.heights.count
            if seen.lowerBound < l.built.lowerBound || seen.upperBound > l.built.upperBound || isTaller {
                // Rows that go are no news either.
                tree.isQuiet = true
                run(n)
                tree.isQuiet = false; isMore = true
            }
        }
        if isMore { return true }
        // Now that all heights are known, those that were asked for can be shown.
        for slot in tree.lists.allSlots {
            let n = tree.lists.element(at: slot)
            guard n >= 0, let i = tree.lists[n]?.wanted else { continue }
            if show(row: i, of: n) { isMore = true }
            tree.lists[n]?.wanted = nil
        }
        return isMore
    }

    /// Brings a row into sight. Returns whether it wasn't there already.
    @discardableResult
    mutating func show(row i: Int, of n: Int32) -> Bool {
        guard let h = tree.lists[n]?.heights, h.count > 0 else { return false }
        let i = min(max(i, 0), h.count &- 1), top = h.top(i), bottom = top + Double(h[i])
        tree.lists[n]?.wanted = i
        let now = tree.scroll(of: n), height = Double(tree.boxes[n].size.y)
        if top < now.y { return tree.scroll(n, to: SIMD2(0, top), at: display.view.time) }
        return bottom > now.y + height && tree.scroll(n, to: SIMD2(0, bottom - height), at: display.view.time)
    }

    /// Describes rows of a list without showing them.
    public mutating func describe(rows: Range<Int>, of list: NodeID) -> Outline? {
        guard tree.isAlive(list), let l = tree.lists[list.index] else { return nil }
        var other = UI(fonts: setter.fonts) { _ in }
        // What is only described doesn't have to run again.
        other.flow.isRecording = false
        other.surroundings = tree.parts[tree.root]?.surroundings ?? Surroundings()
        other.setter.language = setter.language
        other.currentLocale.set(currentLocale.value); other.catalog = catalog
        other.fill(other.tree.root) { ui in
            for i in rows.clamped(to: 0..<l.heights.count) { ui.with(id: i) { $0.makeRow(i, .plain, l.row) } }
        }
        return other.outline()
    }
}

extension Tree {
    /// Takes over how high the rows of a list have become, and puts them where they belong. Returns whether something is other than before.
    fileprivate mutating func takeHeights(ofRowsIn n: Int32) -> Bool {
        let content = boxes[n].first, scroll = scroll(of: n)
        // Nobody may hold the heights while they are changed: they would be copied, and there can be millions.
        guard content >= 0, let built = lists[n]?.built, let first = lists[n]?.heights.row(at: scroll.y) else { return false }
        var i = built.lowerBound, c = boxes[content].first, isOther = false, above = 0.0
        while c >= 0, i < built.upperBound {
            let new = boxes[c].natural.y, old = lists[n]?.heights[i] ?? new
            if new != old { if i < first { above += Double(new - old) }; lists[n]?.heights[i] = new; isOther = true }
            i &+= 1; c = boxes[c].next
        }
        guard isOther, let l = lists[n] else { return false }
        var y = l.heights.top(built.lowerBound) - l.base
        c = boxes[content].first; i = built.lowerBound
        while c >= 0, i < built.upperBound {
            boxes.setOrigin(c, SIMD2(0, Float(y)))
            y += Double(l.heights[i])
            i &+= 1; c = boxes[c].next
        }
        // What is in sight stays where it is when rows before it turn out to be higher.
        if above != 0 { spaces[n]?.place.scroll.y += above; needsSpaces = true }
        var s = boxes[content].style
        s.height = .points(Float(l.heights.total - l.base))
        boxes.setStyle(content, s, mirrored: boxes[content].isMirrored)
        return true
    }
}
