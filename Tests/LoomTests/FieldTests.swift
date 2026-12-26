// What is written, dragged and explained: secret fields, spelling, taking back a drag, and why something was made again.
import FontLayout
@testable import Loom
import LoomAgents
@testable import LoomDocuments
import LoomFlow
@testable import LoomViews
import Testing

extension UI {
    @MainActor fileprivate init(of view: some View) { self.init(fonts: fonts) { ui in ui.show { view } }; at(0) }
    fileprivate mutating func at(_ time: Double) { for _ in 0..<4 { update(width: 600, height: 400, scale: 2, time: time) } }
    fileprivate mutating func one(_ role: Role) -> Outline.Element { outline().elements.first { $0.role == role }! }
    fileprivate mutating func tap(_ role: Role, dx: Float = 6, clicks: Int = 1) {
        let f = one(role).frame
        pointer(.down, x: f.x + dx, y: f.y + f.height / 2, clicks: clicks); pointer(.up, x: f.x + dx, y: f.y + f.height / 2); at(time)
    }
    fileprivate mutating func press(_ label: String) { let e = outline().elements.first { $0.label == label && $0.role == .button }!; _ = apply(Command(e.id, .press, by: .person)); at(time) }
    fileprivate mutating func write(_ s: String) { editText { $0.insert(s) }; at(time) }
}
@MainActor private final class Model { @Shared var text = ""; @Shared(undoable: true) var size: Float = 0.25; @Shared var fruits = ["A", "B", "C"].map(Fruit.init) }
private struct Fruit: Identifiable, Equatable { let id: String; init(_ s: String) { id = s } }

@MainActor struct SecretTests {
    @Test func `nobody sees what is written, and the program gets it`() {
        let m = Model()
        var ui = UI(of: SecureField("Password", text: m.$text))
        ui.tap(.field)
        ui.write("open sesame"); #expect(m.text == "open sesame")
        #expect(ui.withFocusedText { $0.text.string } == String(repeating: "\u{2022}", count: 11))
        ui.editText { $0.move(.left); $0.move(.left) }; ui.write("ä🎈"); #expect(m.text == "open sesaä🎈me")
        ui.editText { $0.delete() }; #expect(m.text == "open sesaäme")
        ui.editText { $0.delete(forward: true) }; #expect(m.text == "open sesaäe")
        ui.editText { $0.selectAll() }
        ui.at(0)
        #expect(ui.selectedFieldText == nil && ui.focusedTraits?.content == .password)
        check(!ui.answer("look depth 9", by: .person).contains("open") && ui.one(.field).value.count == 11)
        // Nothing can be brought back.
        var isBack = false
        ui.editText { isBack = $0.undo() }
        #expect(!isBack && m.text == "open sesaäe")
        ui.editText { $0.selectAll(); $0.insert("x") }; #expect(m.text == "x")
        ui.editText { $0.delete() }; #expect(m.text == "")
        // The program can change it, too.
        m.text = "abc"; ui.at(1)
        #expect(ui.withFocusedText { $0.text.string } == "\u{2022}\u{2022}\u{2022}")
    }
}

@MainActor struct SpellingTests {
    private func field(_ m: Model) -> UI {
        var ui = UI(of: TextField("Note", text: m.$text))
        ui.services.misspelled = { s in
            s.split(separator: " ").filter { $0 == "teh" }.map { s.utf8.distance(from: s.startIndex, to: $0.startIndex)..<s.utf8.distance(from: s.startIndex, to: $0.endIndex) }
        }
        ui.services.guesses = { _ in ["the", "tea"] }
        ui.tap(.field)
        return ui
    }
    private func wrong(_ ui: borrowing UI) -> [Range<Int>] { ui.tree.fields[ui.focus.index]?.text.mistakes ?? [] }

    @Test func `it waits until a word is written, and moves with the text`() {
        let m = Model()
        var ui = field(m)
        ui.write("teh"); ui.at(1)
        // Somebody may be about to go on with it.
        #expect(wrong(ui) == [])
        ui.write(" cat and teh dog"); #expect(ui.nextMoment == 1.4)
        ui.at(1.5); #expect(wrong(ui) == [0..<3, 12..<15])
        ui.editText { $0.selection = TextSelection(TextPosition(4)); $0.insert("big ") }
        #expect(wrong(ui) == [0..<3, 16..<19])
        ui.at(2.5); #expect(wrong(ui) == [0..<3, 16..<19])
    }
    @Test func `the menu has better words`() {
        let m = Model()
        var ui = field(m)
        ui.write("teh cat"); ui.at(1)
        let f = ui.one(.field).frame
        ui.pointer(.menu, x: f.x + 16, y: f.y + f.height / 2); ui.at(1)
        ui.press("the")
        #expect(m.text == "the cat" && ui.focusedTraits != nil)
        ui.at(3); #expect(wrong(ui) == [])
        var pasted = ""
        ui.services.copy = { pasted = $0 }; ui.services.paste = { "dog" }
        ui.pointer(.menu, x: f.x + 16, y: f.y + f.height / 2); ui.at(3); ui.press("Cut")
        #expect(pasted == "the" && m.text == " cat")
        ui.pointer(.menu, x: f.x + 300, y: f.y + f.height / 2); ui.at(3); ui.press("Paste")
        #expect(m.text == " dog")
    }
    @Test func `names and codes are left alone`() {
        let m = Model()
        var ui = UI(of: TextField("User", text: m.$text).textContentType(.username))
        ui.services.misspelled = { s in [0..<s.utf8.count] }
        ui.tap(.field); ui.write("teh x"); ui.at(5)
        #expect(wrong(ui) == [])
    }
}

@MainActor struct CancelTests {
    @Test func `escape puts a slider back, and a whole drag is one step`() {
        let m = Model()
        var ui = UI(of: Slider("Size", value: m.$size))
        let f = ui.one(.slider).frame, y = f.y + f.height / 2
        func drag(_ ui: inout UI) { ui.pointer(.down, x: f.x + 300, y: y); for x in 0..<20 { ui.pointer(.moved, x: f.x + 300 + Float(x) * 5, y: y); ui.at(0) } }
        drag(&ui); #expect(m.size > 0.6)
        #expect(ui.key(KeyChord(.escape)) && m.size == 0.25 && !ui.isDragging)
        // What the pointer still does means nothing.
        ui.pointer(.moved, x: f.x + 20, y: y); ui.pointer(.up, x: f.x + 20, y: y)
        #expect(m.size == 0.25 && !ui.undo())
        drag(&ui); ui.pointer(.up, x: f.x + 395, y: y)
        #expect(m.size > 0.6 && ui.undo() && m.size == 0.25 && !ui.undo())
    }
    @Test func `what was put in another order goes back, too`() {
        let m = Model()
        var ui = UI(of: ReorderableStack(m.$fruits) { Text($0.id).frame(height: 40) })
        let f = ui.outline().elements.first { $0.label == "A" }!.frame
        ui.pointer(.down, x: f.x + 2, y: f.y + 2)
        for y in 0..<12 { ui.pointer(.moved, x: f.x + 2, y: f.y + Float(y) * 8); ui.at(0) }
        #expect(m.fruits.map(\.id) != ["A", "B", "C"])
        ui.pointer(.cancelled, x: 0, y: 0); ui.at(1)
        #expect(m.fruits.map(\.id) == ["A", "B", "C"])
        check(ui.outline().elements.first { $0.label == "A" }!.frame == f)
    }
    @Test func `the program hears of it`() {
        var all: [Drag.Phase] = []
        var ui = UI(of: Color.black.frame(width: 100, height: 100).onDrag { all.append($0.phase) })
        ui.pointer(.down, x: 300, y: 200); ui.pointer(.moved, x: 310, y: 200); ui.pointer(.cancelled, x: 0, y: 0); ui.pointer(.up, x: 310, y: 200)
        #expect(all == [.began, .moved, .cancelled])
    }
}

@MainActor struct WhyTests {
    private struct Counter: View {
        @State private var count = 0
        var body: some View { VStack { Text("Count \(count)"); Button("Add") { count += 1 } } }
    }
    @Test func `it says what has changed, where that is declared, and who did it`() {
        var ui = UI(of: Counter())
        #expect(ui.answer("why", by: .person).hasPrefix("from now on"))
        ui.press("Add"); ui.press("Add")
        let r = ui.remakes
        #expect(r.count == 1 && r[0].repeats == 1 && r[0].action == "Add" && r[0].author == .person)
        #expect(r[0].reasons.count == 1 && r[0].reasons[0].hasPrefix("LoomTests/FieldTests.swift:") && r[0].reasons[0].hasSuffix(", 1 → 2"))
        let s = ui.answer("why", by: .person)
        #expect(s.contains("text \u{201C}Count 2\u{201D}, 2 times") && s.contains("after \u{201C}Add\u{201D}"))
        // Texts are only counted.
        let m = Model()
        ui = UI(of: Group { Text(m.text); SecureField("Password", text: m.$text) })
        ui.explainsRemakes = true
        ui.tap(.field); ui.write("secret")
        check(ui.answer("why", by: .person).contains("0 letters → 6 letters") && !ui.answer("why", by: .person).contains("secret"))
    }
}

@MainActor struct LongLineTests {
    @Test func `the parts of a long program are pushed aside together`() {
        let long = String(repeating: "abcdefghij ", count: 30), d = Document("```swift\n" + (0..<400).map { $0 == 300 ? long : "let a\($0) = \($0)" }.joined(separator: "\n") + "\n```")
        var ui = UI(fonts: fonts) { $0.document(d) }
        ui.at(0)
        func rails(_ ui: borrowing UI) -> [Double] { ui.tree.rails.allSlots.compactMap { let n = ui.tree.rails.element(at: $0); return n >= 0 ? ui.tree.spaces[n]?.place.scroll.x : nil } }
        ui.scroll(x: 300, y: 200, dx: 0, dy: -600); ui.at(0)
        #expect(d.known.count > 2 && rails(ui).count > 1 && rails(ui).allSatisfy { $0 == 0 }, "\(d.known.count) \(rails(ui))")
        ui.scroll(x: 300, y: 200, dx: -120, dy: 0); ui.at(0)
        #expect(Set(rails(ui)) == [120])
        // Those that come into sight later are where the others are.
        ui.scroll(x: 300, y: 200, dx: 0, dy: -2500); ui.at(1)
        #expect(Set(rails(ui)) == [120])
        // No line is broken, and the longest one can be seen to its end.
        ui.scroll(x: 300, y: 200, dx: -1e5, dy: 0); ui.at(1)
        #expect(rails(ui).allSatisfy { $0 > 1500 })
    }
}
