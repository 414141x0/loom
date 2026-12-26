@testable import Loom
import LoomFlow
import LoomLayout
import Testing

/// What an interface looks like, whatever it went through: the instances with their places on the screen.
func picture(_ ui: borrowing UI) -> [Instance.Record] {
    let moment = ui.display.moment, table = ui.display.composition.table(moment), all = table.all, starts = table.starts.map { Int($0) }
    return ui.display.instances.compactMap { r in
        var r = r
        let s = moment.records[Int(r[12])]
        let kind = Instance(record: r).kind
        // Where in the atlas a glyph is depends on what was shown before. So does which spaces there are, and whether the bar of a list shows.
        if s.opacity == 0 { return nil }
        r[8] = 0; r[9] = 0; r[12] = 0
        if kind == .mask || kind == .picture || kind == .distance { r[13] = UInt16(kind.rawValue) }
        // Kinds of glass are numbered as they come. What matters is what the numbers stand for.
        if kind == .glass {
            var h = Hasher()
            let m = starts[0] + Int(r[6]) * 3, pane = Int(r[7])
            h.combine(Array(all[m..<m + 3])); h.combine(s.frost > 0)
            if pane > 0 {
                let p = starts[1] + (pane - 1) * 5, own = all[p + 1]
                h.combine(all[p]); h.combine(own.x); h.combine(own.y); h.combine(own.w); h.combine(all[p + 2])
                var near = Set<SIMD4<Float>>()
                for i in 0..<Int(own.w) { near.insert(all[starts[1] + Int(all[p + 3 + i / 4][i % 4]) * 5]) }
                h.combine(near)
            }
            let k = UInt32(truncatingIfNeeded: h.finalize())
            r[6] = UInt16(truncatingIfNeeded: k); r[7] = UInt16(truncatingIfNeeded: k >> 16)
        }
        let x = Int(s.offset.x) * 4, y = Int(s.offset.y) * 4
        r[0] = UInt16(truncatingIfNeeded: Int(Int16(bitPattern: r[0])) + x); r[2] = UInt16(truncatingIfNeeded: Int(Int16(bitPattern: r[2])) + x)
        r[1] = UInt16(truncatingIfNeeded: Int(Int16(bitPattern: r[1])) + y); r[3] = UInt16(truncatingIfNeeded: Int(Int16(bitPattern: r[3])) + y)
        return r
    }
}

func told(_ e: Outline.Element) -> String { "\(e.depth) \(e.role) \(e.label) \(e.value) \(e.state.rawValue) \(e.actions) \(e.frame)" }

extension UI {
    mutating func settle(_ w: Float = 600, _ h: Float = 400, scale: Float = 2, at t: Double = 0) { update(width: w, height: h, scale: scale, time: t) }
    mutating func only(_ label: String, _ role: Role? = nil) -> Outline.Element {
        let o = outline(), l = o.find(label, role: role)
        return o.elements[l.first ?? 0]
    }
}

@Suite struct InterfaceTests {
    @Test func `a click runs only what has read the value`() {
        let n = Cell(0), other = Cell(0)
        var ui = UI(fonts: fonts) { ui in
            ui.part { ui in ui.text("n is \(ui[n])") }
            ui.part { ui in ui.text("other is \(ui[other])") }
            ui.button("Add") { e in e[n] += 1 }
        }
        ui.settle()
        let b = ui.only("Add", .button).frame
        ui.pointer(.down, x: b.x + 4, y: b.y + 4); ui.pointer(.up, x: b.x + 4, y: b.y + 4)
        ui.settle()
        check(ui.only("n is").label == "n is 1")
        check(ui.work.parts == 1 && ui.work.elements == 1 && ui.work.made == 0)
        ui.undo(); ui.settle()
        check(ui.only("n is").label == "n is 1", "only cells that are undoable are taken back")
    }

    @Test func `nothing to do costs nothing`() {
        var ui = UI(fonts: fonts) { ui in ui.text("still") }
        ui.settle()
        var d = Delivery()
        ui.display.hand(over: &d)
        let changed = ui.update(width: 600, height: 400, scale: 2, time: 1)
        check(!changed && !ui.needsUpdate)
        _ = d.takePatches(); var c = Composition(); _ = d.take(into: &c)
        ui.display.hand(over: &d)
        #expect(d.isEmpty)
        check(ui.work == UI.Work())
    }

    @Test func `elements keep their identity when the order changes`() {
        let order = Cell([1, 2, 3, 4])
        var ui = UI(fonts: fonts) { ui in
            for i in ui[order] { ui.with(id: i) { ui in ui.button("b\(i)") { _ in } } }
        }
        ui.settle()
        let before = (1...4).map { ui.only("b\($0)", .button).id }
        ui.edit { $0[order] = [4, 2, 1] }
        ui.settle()
        check(ui.work.made == 0)
        check(ui.only("b4", .button).id == before[3] && ui.only("b1", .button).id == before[0] && ui.only("b2", .button).id == before[1])
        check(!ui.isAlive(before[2]))
        check(ui.outline().elements.filter { $0.role == .button }.map(\.label) == ["b4", "b2", "b1"])
    }

    @Test func `state lives as long as its element`() {
        let shows = Cell(true)
        var ui = UI(fonts: fonts) { ui in
            if ui[shows] { ui.column { ui in let c = ui.state(5); ui.button("c\(ui[c])") { e in e[c] += 1 } } }
        }
        ui.settle()
        _ = ui.apply(Command(ui.only("c5", .button).id, .press, by: Author(rawValue: 9))); ui.settle()
        check(ui.only("c6", .button).label == "c6")
        ui.edit { $0[shows] = false }; ui.settle()
        ui.edit { $0[shows] = true }; ui.settle()
        check(ui.only("c5", .button).label == "c5")
    }

    /// The most important test: whatever has happened, what is there is what a new interface would show.
    @Test(arguments: 1...120) func `what is kept looks like new`(seed: UInt64) {
        struct Item: Equatable { var id: Int, text: String, isOpen: Bool, kind: Int }
        var d = Dice(seed)
        let items = Cell([Item]()), wide = Cell(false), number = Cell(0), dark = Cell(false)
        func body(_ ui: inout UI) {
            ui.row(.fills().align(.stretch).gap(4)) { ui in
                if ui[wide] { ui.column(.width(120).fill(.black.opacity(0.1))) { ui in ui.text("side \(ui[number])") } }
                ui.scroll("all", ui[wide] ? .padding(7).gap(3).merges(9) : .padding(7).gap(3)) { ui in
                    for item in ui[items] {
                        ui.with(id: item.id) { ui in
                            ui.part(item.kind == 1 ? .padding(3).fill(ui[dark] ? .black : .white).width(.fill) : .padding(3).glass(Glass(Color(UInt32(item.id * 7919)), depth: 0.4)).radius(9).width(.fill), input: "\(item)") { ui in
                                ui.text(item.text)
                                if item.isOpen { ui.wrap(.gap(3)) { ui in for k in 0..<item.kind { ui.with(id: k) { ui in ui.text("tag \(k) \(ui[number])", .caption, .padding(2).radius(3).fill(.black.opacity(0.1))) } } } }
                                if item.kind == 1 { ui.scroll("inner", .height(30)) { ui in ui.text("a\nb\nc\nd") } }
                                if item.kind == 2 { ui.column(.opacity(0.5).clipped().radius(4)) { ui in ui.button("see through") { _ in } } }
                                if item.kind == 4 { ui.stack(.width(.fill)) { ui in ui.text("under \(ui[number])"); if item.isOpen { ui.column(.size(40, 20).glass(.floating)) { ui in ui.text("on") } } } }
                                if item.kind == 3 { ui.slider("s", ui.state(0.3)) }
                            }
                        }
                    }
                }
            }
        }
        var ui = UI(fonts: fonts, body), next = 0, w: Float = 500
        ui.settle(w)
        for step in 0..<25 {
            for _ in 0..<Int.random(in: 1...3, using: &d) {
                var l = items.value
                switch Int.random(in: 0..<9, using: &d) {
                case 0, 1, 2:
                    next += 1
                    l.insert(Item(id: next, text: ["short", "عربي", "a text that is long enough to be broken into lines when it is narrow, or not"].randomElement(using: &d)! + " \(next)", isOpen: Bool.random(using: &d), kind: Int.random(in: 0...4, using: &d)), at: Int.random(in: 0...l.count, using: &d))
                case 3: if !l.isEmpty { l.remove(at: Int.random(in: 0..<l.count, using: &d)) }
                case 4: l.shuffle(using: &d)
                case 5: if !l.isEmpty { l[Int.random(in: 0..<l.count, using: &d)].isOpen.toggle() }
                case 6: ui.edit { $0[number] += 1 }
                case 7: ui.edit { $0[wide].toggle() }
                default: if Bool.random(using: &d) { w = Float(Int.random(in: 200...700, using: &d)) } else { ui.edit { $0[dark].toggle() } }
                }
                ui.edit { $0[items] = l }
            }
            ui.settle(w)
            var fresh = UI(fonts: fonts, body)
            fresh.settle(w)
            let a = picture(ui), b = picture(fresh)
            #expect(a == b, "seed \(seed), step \(step): \(a.count) and \(b.count) instances, first other \(zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? -1)")
            let o = ui.outline(), p = fresh.outline()
            let q = o.elements.map(told), r = p.elements.map(told)
            check(q == r, "seed \(seed), step \(step): \(zip(q, r).first { $0 != $1 } ?? ("", "\(q.count) \(r.count)"))")
            if a != b { return }
        }
    }

    @Test func `a list has only the rows in sight, however long it is`() {
        let count = 5_000_000
        var ui = UI(fonts: fonts) { ui in
            ui.list("Rows", count: count, rowHeight: 20) { ui, i in ui.text(i % 3 == 0 ? "row \(i)\nsecond line" : "row \(i)") }
        }
        ui.settle()
        check(ui.tree.boxes.count < 150)
        let list = ui.only("Rows", .list).id
        _ = ui.apply(Command(list, .show(row: 4_000_000), by: .person)); ui.settle()
        let r = ui.outline().find("row 4000000", role: .text)
        #expect(r.count == 1)
        let f = ui.outline().elements[r[0]].frame
        #expect(f.y >= 0 && f.y + f.height <= 400.5)
        // Rows follow each other without a gap, this far down as well.
        let rows = ui.outline().elements.filter { $0.role == .row }.map(\.frame)
        for (a, b) in zip(rows, rows.dropFirst()) { #expect(abs(a.y + a.height - b.y) < 0.01) }
        _ = ui.apply(Command(list, .show(row: count), by: .person)); ui.settle()
        check(ui.outline().find("row \(count - 1)").count == 1)
    }

    @Test func `keys and focus`() {
        let on = Cell(false), v = Cell<Float>(0.5), n = Cell(0)
        var ui = UI(fonts: fonts) { ui in
            ui.toggle("t", on); ui.slider("s", v); ui.enabled(false) { ui in ui.button("off") { _ in } }
            ui.button("b", key: .command("b")) { e in e[n] += 1 }
        }
        ui.settle()
        ui.key(KeyChord(.tab)); ui.key(KeyChord(.space))
        #expect(on.value)
        ui.settle(); ui.key(KeyChord(.tab)); ui.key(KeyChord(.right)); check(abs(v.value - 0.55) < 0.001)
        ui.key(KeyChord(.tab)); ui.key(KeyChord(.enter)); check(n.value == 1)
        ui.key(.command("b")); check(n.value == 2)
    }

    @Test func `a field and its cell say the same`() {
        let name = Cell("Ada")
        var ui = UI(fonts: fonts) { ui in ui.field("Name", name) }
        ui.settle()
        let f = ui.only("Name", .field)
        ui.pointer(.down, x: f.frame.x + f.frame.width - 10, y: f.frame.y + 10); ui.pointer(.up, x: f.frame.x + f.frame.width - 10, y: f.frame.y + 10)
        check(ui.editText { $0.insert(" L.") })
        ui.settle()
        check(name.value == "Ada L." && ui.only("Name", .field).value == "Ada L.")
        check(ui.caretFrame!.x > f.frame.x + 20)
        _ = ui.apply(Command(f.id, .set("Grace"), by: Author(rawValue: 4))); ui.settle()
        check(name.value == "Grace" && ui.withFocusedText { $0.text.string } == "Grace")
    }

    @Test func `a popover is over everything and closes when something else is clicked`() {
        let isOpen = Cell(false)
        var hits = 0
        let hit = Cell(0)
        var ui = UI(fonts: fonts) { ui in
            ui.button("below") { e in e[hit] += 1 }
            ui.column(.width(100).height(20)) { ui in ui.popover("menu", isOpen: isOpen) { ui in ui.button("inside") { e in e[hit] += 10 } } }
        }
        ui.settle(); ui.edit { $0[isOpen] = true }; ui.settle()
        let f = ui.only("inside", .button).frame
        ui.pointer(.down, x: f.x + 3, y: f.y + 3); ui.pointer(.up, x: f.x + 3, y: f.y + 3)
        hits = hit.value
        #expect(hits == 10 && isOpen.value)
        ui.pointer(.down, x: 590, y: 390)
        #expect(!isOpen.value)
    }

    @Test func `from right to left the picture is mirrored`() {
        var ui = UI(fonts: fonts) { ui in ui.row(.width(.fill).gap(10)) { ui in ui.column(.width(50).height(10).fill(.black)) { _ in }; ui.column(.width(20).height(10).fill(.black)) { _ in } } }
        ui.settle()
        let l = picture(ui).dropFirst().map { Instance(record: $0).frame.x }
        ui.setLocale(Locale("ar")); ui.settle()
        let r = picture(ui).dropFirst().map { Instance(record: $0).frame.x }
        #expect(l == [0, 480] && r == [1100 * 4, 1040 * 4])
    }

    @Test func `texts and plurals follow the language`() {
        var ui = UI(fonts: fonts) { ui in let s = ui.string("{n} files", count: 3); ui.text(s) }
        ui.catalog.add("ru", "{n} files", [.one: "{n} файл", .few: "{n} файла", .many: "{n} файлов"])
        ui.settle()
        check(ui.only("files").label == "3 files")
        ui.setLocale(Locale("ru-RU")); ui.settle()
        check(ui.outline().elements.last?.label == "3 файла")
        #expect(Locale("ar").plural(11) == .many && Locale("pl").plural(22) == .few && Locale("pl").plural(12) == .many && Locale("en").plural(1) == .one && Locale("ja").plural(1) == .other)
    }

    @Test func `what moves glides there and arrives`() {
        let swaps = Cell(false)
        var ui = UI(fonts: fonts) { ui in
            for i in ui[swaps] ? [2, 1] : [1, 2] { ui.with(id: i) { ui in ui.text("item \(i)", .body, .height(40).moves()) } }
        }
        ui.settle(at: 0)
        let still = picture(ui)
        ui.edit { $0[swaps] = true }
        ui.settle(at: 1)
        check(ui.isMoving)
        ui.settle(at: 1.1)
        let onTheWay = picture(ui)
        var t = 1.1
        while ui.isMoving, t < 10 { t += 1.0 / 120; ui.settle(at: t) }
        #expect(t < 3)
        check(onTheWay != still && onTheWay != picture(ui))
        check(ui.work.painted == 0 && ui.work.parts == 0 && ui.work.boxes == 0, "a frame of a motion is a few numbers")
    }

    /// Finding what is under the pointer skips most of the tree. It has to find the same as looking everywhere.
    @Test(arguments: 1...20) func `the pointer finds what is there`(seed: UInt64) {
        var d = Dice(seed)
        let sizes = Cell((0..<40).map { _ in (Float(Int.random(in: 5...90, using: &d)), Float(Int.random(in: 5...40, using: &d))) })
        var ui = UI(fonts: fonts) { ui in
            let s = ui[sizes]
            for i in 0..<10 {
                ui.with(id: i) { ui in
                    ui.canvas(.width(.points(100)).height(.points(20))) { ui in
                        for k in 0..<4 { ui.with(id: k) { ui in
                            let size = s[i * 4 + k], style = Style.size(size.0, size.1).place(Float(k) * 30 - 20, Float(i % 3) * 8 - 5)
                            ui.pressable("\(i) \(k)", style) { _ in } action: { _ in }
                        } }
                    }
                }
            }
        }
        for _ in 0..<4 {
            ui.settle()
            let o = ui.outline(), all = o.elements.filter { $0.role == .button }
            for _ in 0..<300 {
                let x = Float(Int.random(in: -30...200, using: &d)) + 0.5, y = Float(Int.random(in: -20...250, using: &d)) + 0.5
                let n = ui.target(at: SIMD2(x, y)), wanted = all.last { $0.frame.contains(x, y) }
                check((n < 0 ? nil : ui.tree.id(n)) == wanted?.id, "\(x) \(y)")
            }
            ui.edit { e in for _ in 0..<10 { e[sizes][Int.random(in: 0..<40, using: &d)].0 = Float(Int.random(in: 5...120, using: &d)) } }
        }
    }
}
