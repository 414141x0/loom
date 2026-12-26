import LoomLayout
import Testing

@Suite struct LayoutTests {
    /// Lays out boxes; leaves with content are 10 high for each time their natural width doesn't fit.
    func solve(_ b: inout Boxes, _ root: Int32, _ w: Float, _ h: Float) {
        b.solveWidths(of: root, width: w)
        for i in b.measures { b.setHeight(i, b[i].natural.x > 0 ? 10 * (b[i].natural.x / max(b[i].size.x, 1)).rounded(.up) : 0) }
        b.solveHeights(of: root, height: h)
    }
    func style(_ a: Arrangement = .column, _ change: (inout BoxStyle) -> Void = { _ in }) -> BoxStyle { var s = BoxStyle(); s.arrangement = a; change(&s); return s }

    @Test func `a row shares what is left by weight`() {
        var b = Boxes()
        let r = b.make(style(.row) { $0.gap = 10 })
        let kids = [Length.points(50), .fill, .fill(2)].map { l in b.make(style { $0.width = l }) }
        for k in kids { b.insert(k, into: r) }
        solve(&b, r, 370, 100)
        #expect(kids.map { b[$0].size.x } == [50, 100, 200])
        #expect(kids.map { b[$0].origin.x } == [0, 60, 170])
    }

    @Test func `the largest give way first`() {
        var b = Boxes()
        let r = b.make(style(.row))
        let kids = [Float(20), 200, 120].map { w in let i = b.make(); b.setWidths(i, least: 10, natural: w); return i }
        for k in kids { b.insert(k, into: r) }
        solve(&b, r, 180, 100)
        #expect(kids.map { b[$0].size.x } == [20, 80, 80])
    }

    @Test func `limits are kept, and the others get the rest`() {
        var b = Boxes()
        let r = b.make(style(.row))
        let kids = [Float(40), .infinity, .infinity].map { m in b.make(style { $0.width = .fill; $0.maximum.x = m }) }
        for k in kids { b.insert(k, into: r) }
        solve(&b, r, 300, 100)
        #expect(kids.map { b[$0].size.x } == [40, 130, 130])
    }

    @Test func `from right to left everything is mirrored`() {
        var b = Boxes()
        let r = b.make(style(.row) { $0.padding = Edges(start: 10) }, mirrored: true), k = b.make(style { $0.width = .points(30) })
        b.insert(k, into: r)
        solve(&b, r, 100, 20)
        #expect(b[k].origin.x == 60)
    }

    @Test func `a flow breaks its lines, and a grid has even columns`() {
        var b = Boxes()
        let r = b.make(), f = b.make(style(.flow) { $0.width = .fill; $0.gap = 5; $0.lineGap = 5 })
        b.insert(f, into: r)
        let kids = (0..<5).map { _ in b.make(style { $0.width = .points(40); $0.height = .points(10) }) }
        for k in kids { b.insert(k, into: f) }
        solve(&b, r, 100, 500)
        #expect(kids.map { b[$0].origin } == [[0, 0], [45, 0], [0, 15], [45, 15], [0, 30]])
        #expect(b[f].size.y == 40)
        b.setStyle(f, style(.grid) { $0.width = .fill; $0.columnWidth = 30; $0.gap = 5; $0.lineGap = 5 })
        solve(&b, r, 100, 500)
        #expect(b[f].size.y == 25 && b[kids[3]].origin == [0, 15])
    }

    @Test func `only what scrolls gives way in height`() {
        var b = Boxes()
        let r = b.make(style { $0.align = .stretch }), top = b.make(style { $0.height = .points(30) }), s = b.make(style { $0.scrolls = .vertical; $0.height = .fill }), inside = b.make(style { $0.height = .points(900) })
        b.insert(top, into: r); b.insert(s, into: r); b.insert(inside, into: s)
        solve(&b, r, 100, 200)
        #expect(b[s].size.y == 170 && b[inside].size.y == 900 && b[s].extent.y == 900)
    }

    func randomStyle(_ d: inout Dice) -> BoxStyle {
        var s = BoxStyle()
        s.arrangement = [.row, .column, .column, .row, .stack, .flow, .grid, .first].randomElement(using: &d)!
        s.justify = [.start, .center, .end, .stretch].randomElement(using: &d)!
        s.align = [.start, .center, .end, .stretch, .baseline].randomElement(using: &d)!
        let lengths: [Length] = [.fit, .fit, .fit, .fill, .fill(2), .points(40), .part(0.5)]
        s.width = lengths.randomElement(using: &d)!; s.height = lengths.randomElement(using: &d)!
        s.gap = Float(Int.random(in: 0...6, using: &d)); s.lineGap = s.gap; s.columnWidth = 30
        s.padding = Edges(start: Float(Int.random(in: 0...5, using: &d)), top: 2, end: 1, bottom: 3)
        if Int.random(in: 0..<8, using: &d) == 0 { s.scrolls = .vertical }
        if Int.random(in: 0..<8, using: &d) == 0 { s.maximum.x = 80 }
        if Int.random(in: 0..<8, using: &d) == 0 { s.shift = SIMD2(3, -7) }
        if Int.random(in: 0..<8, using: &d) == 0 { s.isExtra = true }
        if Int.random(in: 0..<10, using: &d) == 0 { s.aspect = 1.5 }
        return s
    }

    /// After any changes, the result has to be that of laying out the same tree for the first time.
    @Test(arguments: 1...300) func `what is kept is as good as new`(seed: UInt64) {
        var d = Dice(seed), b = Boxes()
        let root = b.make(style { $0.align = .stretch })
        var all = [root]
        var content: [Int32: Float] = [:]
        func add(_ b: inout Boxes, _ d: inout Dice) {
            let i = b.make(randomStyle(&d), mirrored: Bool.random(using: &d))
            // Only boxes without content of their own get children.
            let parents = all.filter { content[$0] == nil }, p = parents.randomElement(using: &d)!
            if Bool.random(using: &d) { let w = Float(Int.random(in: 5...200, using: &d)); content[i] = w; b.setWidths(i, least: min(w, 20), natural: w) }
            let first = b[p].first
            b.insert(i, into: p, before: Bool.random(using: &d) ? first : -1)
            all.append(i)
        }
        for _ in 0..<40 { add(&b, &d) }
        for step in 0..<40 {
            for _ in 0..<Int.random(in: 0...3, using: &d) {
                switch Int.random(in: 0..<5, using: &d) {
                case 0: add(&b, &d)
                case 1: let i = all.randomElement(using: &d)!; if i != root { b.setStyle(i, randomStyle(&d), mirrored: Bool.random(using: &d)) }
                case 2: if let i = content.keys.sorted().randomElement(using: &d) { let w = Float(Int.random(in: 5...200, using: &d)); content[i] = w; b.setWidths(i, least: min(w, 20), natural: w) }
                case 3:
                    // Away with a leaf.
                    if let i = all.filter({ $0 != root && b[$0].first < 0 }).randomElement(using: &d) { b.detach(i); b.release(i); all.removeAll { $0 == i }; content[i] = nil }
                default:
                    // Elsewhere among its siblings.
                    let i = all.randomElement(using: &d)!
                    if i != root { let p = b[i].parent; b.detach(i); b.insert(i, into: p, before: b[p].first) }
                }
            }
            let w = step % 5 == 0 ? Float(Int.random(in: 50...500, using: &d)) : max(b[root].size.x, 100), h: Float = 400
            solve(&b, root, w, h)

            var fresh = Boxes(), new: [Int32: Int32] = [:]
            func copy(_ i: Int32, _ fresh: inout Boxes) -> Int32 {
                let n = fresh.make(b[i].style, mirrored: b[i].isMirrored)
                new[i] = n
                if let w = content[i] { fresh.setWidths(n, least: min(w, 20), natural: w) }
                var c = b[i].first
                while c >= 0 { let k = copy(c, &fresh); fresh.insert(k, into: n); c = b[c].next }
                return n
            }
            let r = copy(root, &fresh)
            solve(&fresh, r, w, h)
            for i in all {
                let a = b[i], e = fresh[new[i]!]
                #expect(a.size == e.size && a.origin == e.origin && a.extent == e.extent && a.baseline == e.baseline && a.isSkipped == e.isSkipped, "seed \(seed), step \(step), box \(i): \(a.origin) \(a.size), not \(e.origin) \(e.size)")
                if a.size != e.size || a.origin != e.origin { return }
            }
        }
    }
}
