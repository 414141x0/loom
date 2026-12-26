import LoomFlow
import Testing

@Suite struct FlowTests {
    /// Runs an observer and returns how often it had to.
    func settle(_ flow: inout Flow, _ o: Int32, _ body: (inout Flow) -> Void) -> Int {
        guard flow.needsRun(o) else { return 0 }
        let outer = flow.begin(o)
        body(&flow)
        flow.end(outer)
        return 1
    }

    @Test func `a change reaches who has read it, and nobody else`() {
        var flow = Flow()
        let a = Cell(1), b = Cell(2), o = flow.addObserver()
        flow.stale(o)
        var seen = 0
        #expect(settle(&flow, o) { seen = $0[a] } == 1)
        var e = Edit(); e[b] = 5; flow.commit(e)
        #expect(settle(&flow, o) { seen = $0[a] } == 0)
        e = Edit(); e[a] = 7; flow.commit(e)
        #expect(settle(&flow, o) { seen = $0[a] } == 1)
        #expect(seen == 7)
    }

    @Test func `a rule with the same result stops a change`() {
        var flow = Flow()
        let n = Cell(4), isEven = Rule { $0[n] % 2 == 0 }, o = flow.addObserver()
        flow.stale(o)
        #expect(settle(&flow, o) { _ = $0[isEven] } == 1)
        var e = Edit(); e[n] = 8; flow.commit(e)
        #expect(settle(&flow, o) { _ = $0[isEven] } == 0)
        e = Edit(); e[n] = 9; flow.commit(e)
        #expect(settle(&flow, o) { _ = $0[isEven] } == 1)
    }

    @Test func `writing the same value is no change`() {
        let c = Cell(3)
        var flow = Flow()
        let o = flow.addObserver()
        flow.stale(o)
        _ = settle(&flow, o) { _ = $0[c] }
        var e = Edit(); e[c] = 3
        let isEmpty = e.isEmpty
        #expect(isEmpty)
    }

    @Test func `what isn't read any more is forgotten`() {
        var flow = Flow()
        let which = Cell(true), a = Cell(1), b = Cell(2), o = flow.addObserver()
        func body(_ f: inout Flow) { _ = f[which] ? f[a] : f[b] }
        flow.stale(o)
        _ = settle(&flow, o, body)
        var e = Edit(); e[which] = false; flow.commit(e)
        #expect(settle(&flow, o, body) == 1)
        #expect(flow.edgeCount == 2)
        e = Edit(); e[a] = 100; flow.commit(e)
        #expect(settle(&flow, o, body) == 0)
        flow.remove(o)
        #expect(flow.edgeCount == 0)
    }

    /// Random graphs of rules, against computing everything again.
    @Test(arguments: 1...30) func `rules always have the right value`(seed: UInt64) {
        var dice = Dice(seed), flow = Flow()
        let cells = (0..<6).map { Cell($0) }
        var rules: [Rule<Int>] = [], plain: [() -> Int] = []
        for i in 0..<25 {
            let c = cells.randomElement(using: &dice)!, d = i == 0 ? nil : Int.random(in: 0..<i, using: &dice), k = Int.random(in: 2...5, using: &dice)
            let other = d.map { rules[$0] }, otherPlain = d.map { plain[$0] }
            rules.append(Rule { f in let x = f[c]; return x % 2 == 0 || other == nil ? x / k : f[other!] % 7 + x })
            plain.append { let x = c.value; return x % 2 == 0 || otherPlain == nil ? x / k : otherPlain!() % 7 + x }
        }
        for _ in 0..<60 {
            var e = Edit()
            for _ in 0..<Int.random(in: 1...3, using: &dice) { e[cells.randomElement(using: &dice)!] = Int.random(in: 0..<20, using: &dice) }
            flow.commit(e)
            for _ in 0..<5 { let i = Int.random(in: 0..<rules.count, using: &dice); #expect(flow[rules[i]] == plain[i]()) }
        }
    }

    @Test func `edits can be taken back and done again`() {
        var flow = Flow(), history = History()
        let a = Cell(1, undoable: true), b = Cell("x", undoable: true)
        var e = Edit(by: Author(rawValue: 3)); e.name = "Change"; e[a] = 2; e[b] = "y"; e[a] = 3
        flow.commit(e); history.keep(e)
        #expect(history.undoName == "Change")
        let others = history.undo(by: .person) == nil
        #expect(others)
        _ = history.undo()
        #expect(a.value == 1 && b.value == "x")
        _ = history.redo()
        #expect(a.value == 3 && b.value == "y")
        _ = history.undo()
        #expect(a.value == 1 && b.value == "x")
    }

    @Test func `two flows can read the same cell`() {
        var a = Flow(), b = Flow(), wakes = 0
        let c = Cell(1), double = Rule { $0[c] * 2 }, x = a.addObserver(), y = b.addObserver()
        a.stale(x); b.stale(y)
        var seen = (0, 0)
        _ = settle(&a, x) { seen.0 = $0[double] }; _ = settle(&b, y) { seen.1 = $0[double] }
        let counter = Cell(0)
        b.wake = { counter.set(counter.value + 1) }
        var w: [Int32] = []
        a.takeWaiting(into: &w); b.takeWaiting(into: &w)
        var e = Edit(by: Author(rawValue: 5)); e[c] = 4; a.commit(e)
        wakes = counter.value
        #expect(wakes == 1)
        b.takeWaiting(into: &w)
        #expect(w == [y])
        #expect(settle(&a, x) { seen.0 = $0[double] } == 1 && settle(&b, y) { seen.1 = $0[double] } == 1)
        #expect(seen == (8, 8))
        let who = b.author(of: y)
        #expect(who.rawValue == 5)
    }

    @Test func `what nobody needs any more goes`() {
        var flow = Flow()
        let c = Cell(1), o = flow.addObserver(), shows = Cell(true)
        flow.stale(o)
        func body(_ f: inout Flow) {
            // Rules made on the fly live as long as somebody depends on them.
            if f[shows] { let r = Rule { $0[c] + 1 }, s = Rule { $0[r] * 2 }; _ = f[s] }
        }
        _ = settle(&flow, o, body)
        let many = flow.count
        #expect(many == 5)
        var e = Edit(); e[c] = 2; flow.commit(e)
        #expect(settle(&flow, o, body) == 1)
        let same = flow.count
        #expect(same == 5)
        e = Edit(); e[shows] = false; flow.commit(e)
        _ = settle(&flow, o, body)
        let few = flow.count
        #expect(few == 3)
        do { let gone = Cell(0); _ = flow[gone] }
        var w: [Int32] = []
        flow.takeWaiting(into: &w)
        let end = flow.count
        #expect(end == 3)
    }
}
