// Loom/Lists.swift
// Lists of any length, of which only what can be seen exists.

import LocaleKit
import LoomFlow
import LoomFoundation
import LoomLayout

/// What a list does beyond showing its rows.
public struct ListOptions: OptionSet, Hashable, BitwiseCopyable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    /// It begins at its end and stays there while something is added, as long as nobody scrolls up. For conversations.
    public static let staysAtEnd = ListOptions(rawValue: 1)
    /// Finds out how high all rows are, a few with every frame, so that the bar at the side says how long the list really is and never jumps. For lists
    /// whose rows are of very different heights, and of which there aren't more than some ten thousand.
    public static let measuresRows = ListOptions(rawValue: 2)
}

struct List {
    var options: ListOptions = []
    var heights = RowHeights()
    /// Rows that exist, and what tells them apart.
    var built = 0..<0, ids: [Identity] = []
    /// Rows whose heights are no guess, for a width.
    var known = 0..<0, width: Float = 0
    /// Whether the end was in sight when the last update began.
    var isAtEnd = true
    /// How high the list was when they were made.
    var height: Float = 0
    /// How far down the box of the rows begins. Rows are counted from there, so that their places stay exact however many there are.
    var base = 0.0
    /// The row that was asked for. How high it is may not be known yet.
    var wanted: Int?
    var selection: RowSelection?, cursor = RowCursor()
    var row: (inout UI, Int) -> Void
}

extension UI {
    /// Any number of rows, of which those in sight exist.
    ///
    ///     ui.list("Files", count: files.count, rowHeight: 28, id: { files[$0].id }) { ui, i in ui.text(files[i].name) }
    ///
    /// - Parameters:
    ///   - rowHeight: About how high a row is. It doesn't have to be right.
    ///   - id: What tells rows apart. Without it, they are their numbers. When some are added before those in sight, these stay where they are.
    public mutating func list<ID: Hashable>(
        _ name: String, count: Int, rowHeight: Float, id: @escaping (Int) -> ID, _ style: Style = .fills(), options: ListOptions = [], selection: RowSelection? = nil,
        line: UInt32 = #line, column: UInt32 = #column, _ row: @escaping (inout UI, Int) -> Void
    ) {
        var s = style.arranged(.free)
        s.box.scrolls = .vertical
        let n = element(.list, line, column)
        if tree.lists.has(n) { tree.lists[n]?.row = row } else { tree.lists[n] = List(row: row) }
        tree.lists[n]?.options = options; tree.lists[n]?.selection = selection
        tree.nodes[n].flags.set(.canFocus, selection != nil)
        tree.lists[n]?.heights.reset(count, estimate: rowHeight)
        part(n, s, nil) { ui in ui.makeRows(of: n) { Identity(id($0)) } }
        describe(n, label: name, value: "\(count)")
    }
    public mutating func list(
        _ name: String, count: Int, rowHeight: Float, _ style: Style = .fills(), options: ListOptions = [], selection: RowSelection? = nil,
        line: UInt32 = #line, column: UInt32 = #column,
        _ row: @escaping (inout UI, Int) -> Void
    ) {
        list(name, count: count, rowHeight: rowHeight, id: { $0 }, style, options: options, selection: selection, line: line, column: column, row)
    }

    /// Makes the rows that can be seen, and half as many before and after.
    private mutating func makeRows(of n: Int32, _ id: (Int) -> Identity) {
        follow(n, id)
        guard let l = tree.lists[n] else { return }
        let height = Double(max(tree.boxes[n].size.y, 100)), y = tree.scroll(of: n).y
        let range = l.heights.rows(from: y - height / 2, to: y + height * 1.5)
        let start = l.heights.top(range.lowerBound), base = (start / 262_144).rounded(.down) * 262_144
        tree.lists[n]?.built = range; tree.lists[n]?.height = tree.boxes[n].size.y; tree.lists[n]?.base = base
        tree.lists[n]?.ids = range.map(id)
        let content = element(.none, #line, #column)
        var s = Style.width(.fill).height(.points(Float(l.heights.total - base))).place(0, Float(base) + tree.boxes[n].style.padding.top)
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
                    ui.makeRow(i, .width(.fill).place(0, Float(y)), l.row, l.selection)
                }
                y += Double(l.heights[i])
            }
            ui.tree.isQuiet = outer
        }
    }
    /// Lets what is in sight stay where it is when rows were added or removed before it.
    private mutating func follow(_ n: Int32, _ id: (Int) -> Identity) {
        guard let l = tree.lists[n], !l.ids.isEmpty else { return }
        let count = l.heights.count, y = tree.scroll(of: n).y, seen = l.heights.row(at: y)
        // At its beginning, a list shows what is new.
        guard y > 0 || l.options.contains(.staysAtEnd), l.built.contains(seen), seen >= count || id(seen) != l.ids[seen - l.built.lowerBound] else { return }
        let wanted = l.ids[seen - l.built.lowerBound]
        for k in 1...1024 {
            for shift in [k, -k] where (0..<count).contains(seen + shift) && id(seen + shift) == wanted {
                let way = tree.lists[n]?.heights.shift(by: shift) ?? 0
                tree.spaces[n]?.place.scroll.y += way; tree.needsSpaces = true
                if l.cursor.head >= 0 { tree.lists[n]?.cursor.head += shift; tree.lists[n]?.cursor.anchor += shift }
                tree.lists[n]?.known = max(l.known.lowerBound + shift, 0)..<max(l.known.upperBound + shift, 0)
                if var c = choice, c.scope == tree.id(n) {
                    func moved(_ p: TextPlace) -> TextPlace { var p = p; p.row += shift; return p }
                    c.anchor = moved(c.anchor.lowerBound)..<moved(c.anchor.upperBound); c.head = moved(c.head)
                    choice = c
                }
                return
            }
        }
    }
    mutating func makeRow(_ i: Int, _ style: Style, _ row: (inout UI, Int) -> Void, _ selection: RowSelection? = nil) {
        let r = element(.row, #line, #column), isChosen = selection?.isChosen(&self, i) ?? false
        apply(isChosen ? style.fill(theme.accent.opacity(theme.isLight ? 0.4 : 0.2)).radius(.control) : style, to: r)
        describe(r, label: "", value: "\(i &+ 1)", state: isChosen ? .selected : [])
        if let selection { tree.actions[r] = Actions(press: { selection.change(.only(i), &$0) }) }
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
        for slot in tree.lists.allSlots {
            let n = tree.lists.element(at: slot)
            guard n >= 0, let l = tree.lists[n], l.options.contains(.staysAtEnd), l.isAtEnd, l.wanted == nil else { continue }
            let far = tree.longestScroll(of: n).y, now = tree.scroll(of: n).y
            // A new line pushes the others up. Where there is more than fits, there is nothing to follow with the eyes.
            let glides = now > 0 && far - now < Double(tree.boxes[n].size.y) * 0.6 && !display.isCalm
            if far > now + 0.5, tree.scroll(n, to: SIMD2(0, far), glides: glides, at: display.view.time) { isMore = true }
        }
        // Now that all heights are known, those that were asked for can be shown.
        for slot in tree.lists.allSlots {
            let n = tree.lists.element(at: slot)
            guard n >= 0, let i = tree.lists[n]?.wanted else { continue }
            if show(row: i, of: n) { isMore = true }
            tree.lists[n]?.wanted = nil
        }
        // Now that it has a width, there is something to find out.
        for slot in tree.lists.allSlots where !tree.isMeasuring {
            let n = tree.lists.element(at: slot)
            if n >= 0, let l = tree.lists[n], l.options.contains(.measuresRows), l.width == 0, l.heights.count > 0, tree.boxes[n].size.y > 0, tree.isShown(n) { tree.isMeasuring = true }
        }
        return isMore
    }

    /// Looks which lists are at their end, before something is added to them, and finds out how high a few more rows are.
    mutating func prepareLists() {
        tree.isMeasuring = false
        for slot in tree.lists.allSlots {
            let n = tree.lists.element(at: slot)
            guard n >= 0, let l = tree.lists[n], tree.boxes[n].first >= 0, tree.boxes[n].size.y > 0 else { continue }
            let isAtEnd = tree.scroll(of: n).y >= tree.longestScroll(of: n).y - 2
            tree.lists[n]?.isAtEnd = isAtEnd
            let count = l.heights.count, width = tree.boxes[tree.boxes[n].first].size.x
            guard l.options.contains(.measuresRows), width > 0, tree.isShown(n) else { continue }
            let isNew = l.width != width || l.known.upperBound > count, known = isNew ? l.built.clamped(to: 0..<count) : l.known
            if isNew { tree.lists[n]?.width = width; tree.lists[n]?.known = known }
            if known.count >= count { continue }
            let new = max(known.lowerBound - 24, 0)..<min(known.upperBound + 24, count), first = l.heights.row(at: tree.scroll(of: n).y)
            let other = aside()
            var rows: [Int] = [], above = 0.0
            for i in new where !known.contains(i) { rows.append(i) }
            other.ui.fill(other.ui.tree.root) { ui in for i in rows { ui.with(id: i) { $0.makeRow(i, .width(.fill), l.row) } } }
            other.ui.arrange(other.ui.tree.root, width: width, height: nil)
            var c = other.ui.tree.boxes[other.ui.tree.root].first
            for i in rows where c >= 0 {
                let high = other.ui.tree.boxes[c].natural.y
                if i < first { above += Double(high - l.heights[i]) }
                tree.lists[n]?.heights[i] = high
                c = other.ui.tree.boxes[c].next
            }
            tree.lists[n]?.known = new
            tree.putRows(of: n, above: above)
            if new.count < count { tree.isMeasuring = true }
        }
    }

    /// Brings a row into sight. Returns whether it wasn't there already.
    @discardableResult
    mutating func show(row i: Int, of n: Int32) -> Bool {
        guard let h = tree.lists[n]?.heights, h.count > 0 else { return false }
        let i = min(max(i, 0), h.count &- 1), pad = tree.boxes[n].style.padding, top = h.top(i), bottom = top + Double(h[i] + pad.top + pad.bottom)
        tree.lists[n]?.wanted = i
        let now = tree.scroll(of: n), height = Double(tree.boxes[n].size.y)
        if top < now.y { return tree.scroll(n, to: SIMD2(0, top), at: display.view.time) }
        return bottom > now.y + height && tree.scroll(n, to: SIMD2(0, bottom - height), at: display.view.time)
    }

    /// An interface with nothing in it that is like this one, to make something in that nobody sees.
    ///
    /// It is the same one each time, as the fonts and words it knows make it quick.
    mutating func aside() -> Aside {
        let other = spare.flatMap { $0.ui.setter.language == setter.language ? $0 : nil } ?? Aside(UI(fonts: setter.fonts) { _ in })
        spare = other
        // What is made there doesn't have to run again.
        other.ui.flow.isRecording = false
        other.ui.surroundings = tree.parts[tree.root]?.surroundings ?? Surroundings()
        other.ui.setter.language = setter.language
        other.ui.currentLocale.set(currentLocale.value); other.ui.currentDay.set(currentDay.value); other.ui.currentNarrow.set(currentNarrow.value); other.ui.catalog = catalog
        return other
    }
    /// Describes rows of a list without showing them.
    public mutating func describe(rows: Range<Int>, of list: NodeID) -> Outline? {
        guard tree.isAlive(list), let l = tree.lists[list.index] else { return nil }
        let other = aside()
        other.ui.fill(other.ui.tree.root) { ui in
            for i in rows.clamped(to: 0..<l.heights.count) { ui.with(id: i) { $0.makeRow(i, .plain, l.row) } }
        }
        return other.ui.outline()
    }
}

/// An interface that nobody sees.
final class Aside {
    var ui: UI
    init(_ ui: consuming UI) { self.ui = ui }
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
        if let l = lists[n], l.known.isEmpty || l.known.overlaps(l.built) { lists[n]?.known = min(l.known.isEmpty ? .max : l.known.lowerBound, l.built.lowerBound)..<max(l.known.upperBound, l.built.upperBound) }
        if isOther { putRows(of: n, above: above) }
        return isOther
    }
    /// Puts the rows that there are where they belong.
    /// - Parameter above: How much higher those before the first one in sight are than before.
    fileprivate mutating func putRows(of n: Int32, above: Double) {
        guard let l = lists[n], boxes[n].first >= 0 else { return }
        let content = boxes[n].first, built = l.built
        var y = l.heights.top(built.lowerBound) - l.base
        var c = boxes[content].first, i = built.lowerBound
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
    }
}
