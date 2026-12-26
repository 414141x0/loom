// What people have asked for: choosing many rows, notes, lanes, forms that wait, settings that stay, bars without dead edges.
import FontLayout
@testable import Loom
import LoomAgents
import LoomFlow
import LoomLayout
@testable import LoomViews
import Testing

@MainActor private func interface(_ view: some View, width: Float = 600, height: Float = 400, insets: Edges = Edges()) -> UI {
    var ui = UI(fonts: fonts) { ui in ui.show { view } }
    ui.setInsets(insets)
    ui.settle(width, height)
    return ui
}
extension UI {
    fileprivate mutating func settle(_ width: Float = 600, _ height: Float = 400) { for _ in 0..<4 { update(width: width, height: height, scale: 2, time: 0) } }
    fileprivate mutating func at(_ time: Double) { for _ in 0..<3 { update(width: 600, height: 400, scale: 2, time: time) } }
    fileprivate mutating func named(_ label: String) -> Outline.Element? { outline().elements.first { $0.label == label } }
    fileprivate mutating func click(_ label: String, _ m: Modifiers = [], clicks: Int = 1, isFinger: Bool = false) {
        guard let f = named(label)?.frame else { Issue.record("there is no \(label)"); return }
        pointer(.down, x: f.x + 4, y: f.y + 4, clicks: clicks, modifiers: m, isFinger: isFinger)
        pointer(.up, x: f.x + 4, y: f.y + 4, clicks: clicks, modifiers: m, isFinger: isFinger)
        settle()
    }
    fileprivate mutating func hit(_ k: Key, _ m: Modifiers = []) { _ = key(KeyChord(k, m)); settle() }
}
private struct Fruit: Identifiable { let id: Int; var name: String }
private let fruits = ["Apple", "Apricot", "Banana", "Cherry", "Clementine", "Date"].enumerated().map { Fruit(id: $0 + 10, name: $1) }
@MainActor private final class Basket { @Shared var many: Set<Int> = []; @Shared var one: Int?; @Shared var opened: [Int] = [] }

@MainActor struct ChoosingRowsTests {
    private func list(_ b: Basket) -> UI {
        interface(List(fruits, selection: b.$many, name: "Fruits", rowHeight: 30) { Text($0.name) }.named { $0.name }.onOpen { b.opened.append($0.id) })
    }
    @Test func `clicks choose one, one more, and all between`() {
        let b = Basket()
        var ui = list(b)
        ui.click("Apricot"); #expect(b.many == [11])
        ui.click("Cherry", .command); #expect(b.many == [11, 13])
        ui.click("Date", .shift); #expect(b.many == [13, 14, 15])
        // It still begins at the same row.
        ui.click("Banana", .shift); #expect(b.many == [12, 13])
        ui.click("Cherry", .command); #expect(b.many == [12])
        ui.click("Date", clicks: 2); #expect(b.opened == [15])
    }
    @Test func `keys go on from the last one`() {
        let b = Basket()
        var ui = list(b)
        ui.click("Apricot")
        ui.hit(.down); #expect(b.many == [12])
        ui.hit(.down, .shift); ui.hit(.down, .shift); #expect(b.many == [12, 13, 14])
        ui.hit(.up, .shift); #expect(b.many == [12, 13])
        ui.hit(.end); #expect(b.many == [15])
        ui.hit(.down); #expect(b.many == [15])
        ui.hit(.enter); #expect(b.opened == [15])
        ui.hit(.character(0x61), .command); #expect(b.many.count == 6)
        ui.hit(.escape); #expect(b.many.isEmpty)
    }
    @Test func `writing the beginning of a name goes there`() {
        let b = Basket()
        var ui = list(b)
        ui.click("Banana")
        ui.at(5); ui.hit(.character(0x63)); #expect(b.many == [13])
        ui.hit(.character(0x6C)); #expect(b.many == [14])
        // The same letter again and again goes through all that begin with it.
        ui.at(10); _ = ui.key(KeyChord(.character(0x61))); ui.at(10); #expect(b.many == [10])
        _ = ui.key(KeyChord(.character(0x61))); ui.at(10); #expect(b.many == [11])
    }
    @Test func `chosen rows are copied in their order`() {
        let b = Basket()
        var ui = list(b)
        ui.click("Date"); ui.click("Apple", .command)
        #expect(ui.selectedText() == "Apple\nDate")
    }
    @Test func `a finger chooses when it lets go, and not when it scrolls`() {
        let b = Basket()
        var ui = interface(List(fruits, selection: b.$one, rowHeight: 30) { Text($0.name) }.frame(height: 90))
        guard let f = ui.named("Apricot")?.frame else { Issue.record("no row"); return }
        ui.pointer(.down, x: f.x + 4, y: f.y + 4, isFinger: true)
        ui.scroll(x: f.x + 4, y: f.y + 4, dx: 0, dy: 0, .began)
        ui.scroll(x: f.x + 4, y: f.y - 16, dx: 0, dy: -20, .moved)
        ui.pointer(.up, x: f.x + 4, y: f.y - 16, isFinger: true)
        ui.scroll(x: f.x + 4, y: f.y - 16, dx: 0, dy: 0, .ended); ui.settle()
        #expect(b.one == nil)
        ui.click("Apricot", isFinger: true); #expect(b.one == 11)
    }
    @Test func `agents press rows, and see which are chosen`() {
        let b = Basket()
        var ui = list(b)
        let row = ui.outline().elements.first { $0.role == .row && $0.value == "3" }
        guard let row else { Issue.record("no row"); return }
        #expect(row.actions.contains("press"))
        _ = ui.apply(Command(row.id, .press, by: Author(rawValue: 3))); ui.settle()
        #expect(b.many == [12])
        #expect(ui.outline()[row.id]?.state.contains(.selected) == true)
    }
}

@MainActor struct WantsTests {
    @Test func `the strip below a tab bar belongs to its tabs`() {
        var ui = interface(TabView { Tab("One") { Text("first") }; Tab("Two") { Text("second") } }, width: 300, height: 600, insets: Edges(top: 50, bottom: 34))
        guard let f = ui.named("Two")?.frame else { Issue.record("no tab"); return }
        ui.pointer(.down, x: f.x + f.width / 2, y: 597); ui.pointer(.up, x: f.x + f.width / 2, y: 597); ui.settle(300, 600)
        #expect(ui.named("second") != nil)
    }

    @Test func `a note is about what was pointed at`() {
        var ui = interface(VStack { Text("Total"); Button("Pay") {} })
        guard let f = ui.named("Pay") else { Issue.record("no button"); return }
        ui.beginNote()
        ui.pointer(.down, x: f.frame.x + 3, y: f.frame.y + 3); ui.pointer(.up, x: f.frame.x + 3, y: f.frame.y + 3); ui.settle()
        guard let field = ui.outline().elements.first(where: { $0.role == .field }) else { Issue.record("no field"); return }
        _ = ui.apply(Command(field.id, .set("too small"), by: .person)); ui.settle()
        ui.click("Leave note")
        #expect(ui.named("Leave note") == nil)
        let said = ui.answer("notes", by: Author(rawValue: 3))
        #expect(said.contains("button \"Pay\"") && said.contains("note \"too small\""), "\(said)")
        _ = ui.answer("done \(f.id.text)", by: Author(rawValue: 3)); ui.settle()
        #expect(ui.answer("notes", by: Author(rawValue: 3)) == "nothing\n")
        _ = ui.answer("note \(f.id.text) \"and blue\"", by: Author(rawValue: 3)); ui.settle()
        #expect(ui.outline()[f.id]?.note == "and blue")
    }

    @Test func `lanes leave no gaps, and don't jump for a few points`() {
        let heights: [Float] = [100, 40, 98, 30, 20]
        var ui = interface(Lanes(columnWidth: 90, spacing: 10) { ForEach(heights.indices) { i in Button("b\(i)") {}.frame(height: heights[i]) } }.frame(width: 300), width: 300)
        let f = heights.indices.compactMap { ui.named("b\($0)")?.frame }
        guard f.count == 5 else { Issue.record("not all are there"); return }
        // The fourth goes under the second, the short one. So does the fifth.
        let isUnder = f[3].x == f[1].x && f[4].x == f[1].x, isBelow = f[3].y > f[1].y && f[4].y > f[3].y
        #expect(isUnder && isBelow)
        #expect(f[0].x < f[1].x && f[1].x < f[2].x)
    }

    @Test func `a draft waits, and is one step`() {
        let b = Basket()
        b.many = [1]
        let d = Draft(b.$many)
        #expect(!d.isChanged && !d.canUndo)
        d.binding.wrappedValue = [1, 2]; d.binding.wrappedValue = [3]
        #expect(d.isChanged && b.many == [1] && d.value == [3])
        d.undo(); #expect(d.value == [1, 2] && d.canRedo)
        d.redo(); #expect(d.value == [3])
        d.apply(); #expect(b.many == [3] && !d.isChanged && !d.canUndo)
        d.binding.wrappedValue = []; d.discard(); #expect(d.value == [3])
    }

    @Test func `settings stay`() {
        struct Page: View {
            @Stored("wants.n") var n = 1
            var body: some View { VStack { Text("n is \(n)"); Button("More") { n += 1 } } }
        }
        var ui = interface(Page())
        ui.click("More"); ui.click("More")
        #expect(ui.named("n is 3") != nil)
        Storage.shared.restart()
        var again = interface(Page())
        #expect(again.named("n is 3") != nil)
        #expect(Bool(stored: "true") == true && Int(stored: "x") == nil && Double(stored: 0.1.stored) == 0.1)
    }
}
