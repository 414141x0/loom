// Texts that are read: links, choosing across many of them, and long lists of them.

import LoomFlow
import Testing
@testable import Loom

@Suite("Reading") struct ReadingTests {
    private func first(_ ui: inout UI, _ isIt: (Outline.Element) -> Bool) -> Outline.Element? { ui.outline().elements.first(where: isIt) }
    private func last(_ ui: inout UI, _ isIt: (Outline.Element) -> Bool) -> Outline.Element? { ui.outline().elements.last(where: isIt) }
    /// The middle of the first element with a label.
    private func middle(_ ui: inout UI, _ label: String) throws -> SIMD2<Float> {
        let o = ui.outline(), i = try #require(o.elements.firstIndex { $0.label == label }), f = o.elements[i].frame
        return SIMD2(f.x + f.width / 2, f.y + f.height / 2)
    }

    @Test("Links are elements, and are pressed where their letters are") func links() throws {
        var opened: [String] = []
        let went = Cell("")
        var text = RichText("Read the ")
        text.append("manual", .bold, link: "a")
        text.append(" online", link: "a")
        text.append(", or not. ")
        text.append("Code", .code)
        var ui = UI(fonts: fonts) { ui in
            ui.column { ui in ui.text(text); ui.text(RichText("here", link: "b"), open: { $1[went] = $0 }) }
        }
        ui.services.open = { opened.append($0) }
        ui.update(width: 600, height: 300, scale: 2, time: 0)
        let o = ui.outline(), links = o.elements.filter { $0.role == .link }
        #expect(links.map(\.label) == ["manual online", "here"])
        #expect(links.map(\.value) == ["a", "b"])
        #expect(links[0].frame.x > 40 && links[0].frame.width > 60 && links[0].frame.height > 10)
        for l in ["manual online", "here"] {
            let p = try middle(&ui, l)
            ui.pointer(.moved, x: p.x, y: p.y)
            check(ui.pointerShape == .link)
            ui.pointer(.down, x: p.x, y: p.y); ui.pointer(.up, x: p.x, y: p.y)
        }
        #expect(opened == ["a"] && went.value == "b")
        ui.pointer(.down, x: links[0].frame.x - 10, y: 5); ui.pointer(.up, x: links[0].frame.x - 10, y: 5)
        #expect(opened.count == 1)
        // With the keyboard, too.
        ui.moveFocus(forward: true); ui.key(KeyChord(.enter))
        #expect(opened == ["a", "a"])
    }

    @Test("Another colour is no other text") func colours() {
        let isOn = Cell(false)
        var ui = UI(fonts: fonts) { ui in var t = RichText("a "); t.append("b", color: ui[isOn] ? .white : .black); ui.text(t) }
        ui.update(width: 300, height: 100, scale: 2, time: 0)
        ui.edit { $0[isOn] = true }
        check(ui.update(width: 300, height: 100, scale: 2, time: 0.1))
        check(ui.work.texts == 0 && ui.work.painted > 0)
    }

    @Test("Texts are chosen across elements") func choosing() throws {
        var ui = UI(fonts: fonts) { ui in
            ui.column(.gap(8).selectable()) { ui in
                ui.text("One two three")
                ui.row { ui in ui.caption("•", .body); ui.text(RichText("Four five"), copiedAfter: "• ") }
                ui.row(.gap(20)) { ui in ui.text("Six"); ui.text("Seven") }
                ui.button("Press") { _ in }
            }
        }
        ui.update(width: 400, height: 300, scale: 2, time: 0)
        let a = try middle(&ui, "One two three"), b = try middle(&ui, "Seven")
        ui.pointer(.moved, x: a.x, y: a.y)
        check(ui.pointerShape == .text && ui.selectedText() == nil)
        // A word, and what lies between it and another word.
        ui.pointer(.down, x: a.x, y: a.y, clicks: 2)
        check(ui.selectedText() == "two")
        ui.pointer(.moved, x: b.x, y: b.y)
        check(ui.selectedText() == "two three\n• Four five\nSix\tSeven")
        ui.pointer(.up, x: b.x, y: b.y)
        ui.update(width: 400, height: 300, scale: 2, time: 0.1)
        check(ui.tree.chosen.count == 4)
        // Pressing something keeps it, pressing nothing doesn't.
        let c = try middle(&ui, "Press")
        ui.pointer(.down, x: c.x, y: c.y); ui.pointer(.up, x: c.x, y: c.y)
        check(ui.hasSelectedText)
        ui.pointer(.down, x: a.x, y: a.y); ui.pointer(.up, x: a.x, y: a.y)
        check(!ui.hasSelectedText && ui.tree.chosen.isEmpty)
        check(ui.selectAllText())
        check(ui.selectedText()?.hasPrefix("One two three\n") == true)
        ui.key(KeyChord(.escape))
        check(!ui.hasSelectedText)
    }

    /// Rows with texts of very different lengths.
    private func story(_ count: Cell<Int>, _ first: Cell<Int>, _ options: ListOptions) -> UI {
        UI(fonts: fonts) { ui in
            let a = ui[first], n = ui[count]
            ui.list("Story", count: n - a, rowHeight: 40, id: { $0 + a }, .fills().selectable(), options: options) { ui, i in
                ui.text("Row \(i + a)." + String(repeating: " A few words more.", count: (i + a) * 7 % 23))
            }
        }
    }
    @Test("All rows are measured, and what is in sight stays there") func measuring() throws {
        let count = Cell(400), from = Cell(0)
        var ui = story(count, from, .measuresRows)
        ui.update(width: 300, height: 400, scale: 2, time: 0)
        let list = self.first(&ui) { $0.role == .list }, n = try #require(list).id.index
        ui.scroll(x: 100, y: 100, dx: 0, dy: -9000)
        ui.update(width: 300, height: 400, scale: 2, time: 0.1)
        func top(_ ui: inout UI) -> (String, Float)? { ui.outline().elements.first { $0.role == .text && $0.frame.y >= 0 }.map { ($0.label, $0.frame.y) } }
        let was = top(&ui), before = try #require(was)
        var t = 0.1, updates = 0
        while ui.needsTicks, updates < 100 { t += 0.016; updates += 1; ui.update(width: 300, height: 400, scale: 2, time: t); let now = top(&ui); check(now?.0 == before.0 && abs((now?.1 ?? 99) - before.1) < 0.51) }
        #expect(updates < 40)
        check(ui.tree.lists[n]?.known == 0..<400)
        // At the very end, the last row ends where the list does.
        ui.scroll(x: 100, y: 100, dx: 0, dy: -1e6)
        ui.update(width: 300, height: 400, scale: 2, time: t + 1)
        let end = self.last(&ui) { $0.role == .row }, last = try #require(end)
        #expect(last.value == "400" && abs(last.frame.y + last.frame.height - 400) < 1)
        // Rows that come in front of them don't move those in sight either.
        let old = top(&ui)
        ui.edit { $0[count] = 400; $0[from] = -50 }
        ui.update(width: 300, height: 400, scale: 2, time: t + 2)
        let new = top(&ui)
        check(old?.0 == new?.0 && abs((old?.1 ?? 0) - (new?.1 ?? 99)) < 0.51)
    }

    @Test("A conversation stays at its end until somebody scrolls up") func end() throws {
        let count = Cell(100), from = Cell(0)
        var ui = story(count, from, [.staysAtEnd, .measuresRows]), t = 0.0
        func settle(_ ui: inout UI) { for _ in 0..<80 { t += 0.02; ui.update(width: 300, height: 400, scale: 2, time: t) } }
        func last(_ ui: inout UI) throws -> Outline.Element { let e = self.last(&ui) { $0.role == .row }; return try #require(e) }
        settle(&ui)
        check(try last(&ui).value == "100")
        check(abs(try last(&ui).frame.y + last(&ui).frame.height - 400) < 1)
        for n in 101...110 { ui.edit { $0[count] = n }; settle(&ui); check(abs(try last(&ui).frame.y + last(&ui).frame.height - 400) < 1) }
        check(try last(&ui).value == "110")
        // Chosen from the end up to a row that isn't there any more.
        let p = try last(&ui).frame
        ui.pointer(.down, x: 290, y: p.y + p.height - 2)
        ui.scroll(x: 100, y: 100, dx: 0, dy: 3000)
        settle(&ui)
        ui.pointer(.moved, x: 1, y: 60)
        let all = ui.selectedText(), text = try #require(all)
        #expect(text.split(separator: "\n").count > 20)
        #expect(text.hasSuffix("Row 109." + String(repeating: " A few words more.", count: 109 * 7 % 23)))
        ui.pointer(.up, x: 1, y: 60)
        // Up there, nothing moves when something is added.
        let before = ui.outline().elements.first { $0.role == .row }?.frame.y
        ui.edit { $0[count] = 120 }
        settle(&ui)
        check(ui.outline().elements.first { $0.role == .row }?.frame.y == before)
        check(ui.selectedText() == text)
    }
}
