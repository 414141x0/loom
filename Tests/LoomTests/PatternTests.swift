import FontLayout
@testable import Loom
@testable import LoomCharts
import LoomFlow
import LoomLight
@testable import LoomViews
import Testing

@MainActor private func interface(_ view: some View, width: Float = 600) -> UI {
    var ui = UI(fonts: fonts) { ui in ui.show { view } }
    ui.settle(width)
    return ui
}
extension UI {
    fileprivate mutating func element(_ label: String) -> Frame { outline().elements.first { $0.label == label }?.frame ?? Frame(x: 0, y: 0, width: 0, height: 0) }
    fileprivate mutating func at(_ time: Double) { update(width: 600, height: 400, scale: 2, time: time) }
    fileprivate mutating func drag(_ label: String, x: Float = 0, y: Float = 0, from time: Double) {
        let f = element(label), a = f.x + f.width / 2, b = f.y + f.height / 2
        at(time); pointer(.down, x: a, y: b)
        for i in 1...10 { at(time + Double(i) / 60); pointer(.moved, x: a + x * Float(i) / 10, y: b + y * Float(i) / 10) }
        at(time + 0.4); pointer(.up, x: a + x, y: b + y); at(time + 0.41); at(time + 2)
    }
}
private struct Failed: Error {}
private struct Thing: Identifiable, Equatable { let id: Int; var name: String { "Thing \(id)" } }

@MainActor private final class Bin {
    @Shared var things = (1...4).map { Thing(id: $0) }
    @Shared var count = 0
    @Shared var words = ["a"]
    @Shared var chosen: Int?
}

@MainActor struct PatternTests {
    @Test func `a button that has to be held does nothing before`() {
        let bin = Bin()
        var ui = interface(HoldButton("Delete", seconds: 2) { bin.count += 1 })
        let f = ui.element("Delete"), x = f.x + f.width / 2, y = f.y + f.height / 2
        ui.at(10); ui.pointer(.down, x: x, y: y); ui.at(11.5); ui.pointer(.up, x: x, y: y); ui.at(14)
        #expect(bin.count == 0)
        ui.pointer(.down, x: x, y: y); ui.at(15.9)
        #expect(bin.count == 0)
        ui.at(16.1); ui.pointer(.up, x: x, y: y); ui.at(17)
        #expect(bin.count == 1)
    }

    @Test func `things are put in another order, by hand and by name`() {
        let bin = Bin()
        var ui = interface(ReorderableStack(bin.$things, spacing: 0) { Text($0.name).frame(height: 40) })
        ui.drag("Thing 1", y: 85, from: 10)
        #expect(bin.things.map(\.id) == [2, 3, 1, 4])
        let row = ui.outline().elements.first { $0.actions.contains("Move up") && $0.frame.y == ui.element("Thing 4").y }
        if let row { _ = ui.apply(Command(row.id, .perform("Move up"), by: .person)) }
        #expect(bin.things.map(\.id) == [2, 3, 4, 1])
        // Far beyond the end is the end.
        ui.drag("Thing 2", y: 400, from: 20)
        #expect(bin.things.map(\.id) == [3, 4, 1, 2])
    }

    @Test func `a carousel stops at one of its pages`() {
        let bin = Bin()
        var ui = interface(Carousel(0..<5, id: { $0 }, current: bin.$count, share: 0.6) { i in Text("Page \(i)").frame(maxWidth: .infinity).frame(height: 80) }.frame(height: 100))
        #expect((ui.element("Page 0").x + ui.element("Page 0").width / 2 - 300).magnitude < 1)
        bin.count = 3
        ui.at(10); ui.at(12)
        #expect((ui.element("Page 3").x + ui.element("Page 3").width / 2 - 300).magnitude < 1)
        ui.scroll(x: 300, y: 200, dx: 0, dy: 0, .began); ui.at(12.02)
        ui.scroll(x: 300, y: 200, dx: 200, dy: 0, .moved); ui.at(12.04)
        ui.scroll(x: 300, y: 200, dx: 900, dy: 0, .ended); ui.at(12.06); ui.at(14)
        #expect(bin.count < 3)
        #expect((ui.element("Page \(bin.count)").x + ui.element("Page \(bin.count)").width / 2 - 300).magnitude < 1)
    }

    @Test func `an outbox shows what it was told, and goes back if that fails`() async throws {
        var sent: [Int] = []
        let good = Outbox(0) { v in sent.append(v); try await Task.sleep(for: .milliseconds(20)) }
        good.binding.wrappedValue = 1; good.binding.wrappedValue = 2; good.binding.wrappedValue = 3
        #expect(good.value == 3)
        try await Task.sleep(for: .milliseconds(120))
        // Not every change of mind is sent, but the last one is.
        #expect(good.value == 3 && sent.last == 3 && sent.count <= 2 && good.failures == 0)
        let bad = Outbox(false) { _ in throw Failed() }
        bad.binding.wrappedValue = true
        #expect(bad.value)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!bad.value && bad.failures == 1)
    }

    @Test func `toasts go by themselves, but not under a pointer`() {
        struct Page: View { @Binding var list: [Toast]; var body: some View { Color(1, 1, 1).toasts($list, seconds: 4) } }
        let list = Shared(wrappedValue: [Toast("One")])
        var ui = interface(Page(list: list.projectedValue))
        ui.at(1)
        list.wrappedValue.append(Toast("Two")); ui.at(2); ui.at(3.5)
        #expect(ui.labels.contains("One") && ui.nextMoment == 4)
        ui.at(4.1); ui.at(5)
        #expect(list.wrappedValue.map(\.text) == ["Two"])
        let f = ui.element("Two")
        ui.pointer(.moved, x: f.x + 4, y: f.y + 4); ui.at(5.5); ui.at(20)
        #expect(list.wrappedValue.count == 1 && ui.nextMoment == nil)
        ui.pointer(.left, x: 0, y: 0); ui.at(21); ui.at(26); ui.at(27)
        #expect(list.wrappedValue.isEmpty && ui.nextMoment == nil)
    }

    @Test func `letters settle one after the other`() {
        let words = Shared(wrappedValue: "Gate 12")
        struct Page: View { @Binding var text: String; var body: some View { DecodedText(text) } }
        var ui = interface(Page(text: words.projectedValue))
        #expect(ui.labels.contains("Gate 12"))
        words.wrappedValue = "Delayed"
        ui.at(1); ui.at(1.1)
        #expect(ui.labels.contains("Delayed"), "those who hear it hear it right")
        #expect(ui.outline().elements.filter { $0.role == .text }.allSatisfy { $0.label != "Delayed" && $0.label.count == 7 })
        for i in 1...40 { ui.at(1.1 + Double(i) * 0.05) }
        #expect(ui.outline().elements.contains { $0.role == .text && $0.label == "Delayed" })
    }

    @Test func `words become tokens`() {
        let bin = Bin()
        var ui = interface(TokenField("Add", tokens: bin.$words))
        ui.press("Add")
        let f = ui.element("Add")
        ui.pointer(.down, x: f.x + 5, y: f.y + 5); ui.pointer(.up, x: f.x + 5, y: f.y + 5)
        ui.editText { $0.insert("tea") }
        _ = ui.key(KeyChord(.enter)); ui.at(10)
        #expect(bin.words == ["a", "tea"])
        _ = ui.key(KeyChord(.delete)); ui.at(11)
        #expect(bin.words == ["a"])
        ui.press("Remove a")
        #expect(bin.words.isEmpty)
    }

    @Test func `a table is put in order by a column`() {
        let bin = Bin()
        var ui = interface(Table("Things", rows: bin.things, selection: bin.$chosen, columns: [
            TableColumn("Name", isBefore: { $0.id < $1.id }) { $0.name }, TableColumn("Rest", isNumber: true, isBefore: { $0.id % 3 < $1.id % 3 }) { "\($0.id % 3) left" },
        ]).frame(height: 300))
        func order() -> [String] { ui.outline().elements.filter { $0.label.hasPrefix("Thing ") && $0.role == .text }.sorted { $0.frame.y < $1.frame.y }.map(\.label) }
        ui.press("Name"); ui.press("Name")
        #expect(order() == ["Thing 4", "Thing 3", "Thing 2", "Thing 1"])
        ui.press("Rest")
        #expect(order().first == "Thing 3")
    }
}

struct ChartTests {
    @Test func `ticks are round, and hold all values`() {
        let s = Scale(0...13_270, count: 4)
        #expect(s.ticks == [0, 5_000, 10_000, 15_000] && s.ticks.map { s.text($0) } == ["0", "5K", "10K", "15K"])
        #expect(Scale(-1.4...2.1, count: 4).ticks == [-2, -1, 0, 1, 2, 3])
        #expect(Scale(0...0.7, count: 4).ticks.map { Scale(0...0.7, count: 4).text($0, in: Locale("de")) } == ["0,0", "0,2", "0,4", "0,6", "0,8"])
        var dice = Dice(7)
        for _ in 0..<2000 {
            let a = Double.random(in: -1e6...1e6, using: &dice), b = a + pow(10, Double.random(in: -5...7, using: &dice)), s = Scale(a...b, count: 5)
            #expect(s.from <= a && s.to >= b && (2...12).contains(s.ticks.count))
        }
        // Nothing, and all the same.
        #expect(Scale(5...5).ticks.count > 1 && Scale(0...0).ticks.count > 1)
    }
    private func pow(_ a: Double, _ b: Double) -> Double { var r = 1.0; for _ in 0..<Int(abs(b)) { r *= b < 0 ? 1 / a : a }; return r }

    @Test func `numbers are written as in their language`() {
        #expect(Locale("en").text(1_234_567.891, digits: 2) == "1,234,567.89")
        #expect(Locale("de").text(-1234.5, digits: 1) == "\u{2212}1.234,5")
        #expect(Locale("hi").text(12_345_678) == "1,23,45,678")
        #expect(Locale("fr").text(1000) == "1\u{202F}000" && Locale().text(999) == "999" && Locale().text(-0.2) == "0")
    }

    @MainActor @Test func `what a chart shows can be read`() {
        var ui = interface(Chart("Steps", [("Mon", 3.0), ("Tue", nil), ("Wed", 5.0)] as [(String, Double?)], x: { $0.0 }) { Bars("Steps") { $0.1 }; Limit("Goal", at: 4) }.summary("Two days").frame(height: 300))
        let all = ui.outline().elements
        #expect(all.contains { $0.label == "Steps. Two days" })
        #expect(all.first { $0.label == "Mon" }?.value == "3" && all.first { $0.label == "Tue" }?.value == "–")
        ui.press("Show the numbers")
        #expect(ui.labels.contains("5") && ui.labels.contains("–"))
    }

    @Test func `a line of many values has no more points than can be seen, and none of its peaks is lost`() {
        var values = [Double?](repeating: 1, count: 100_000)
        values[51_234] = 9; values[70_001] = -4; values[20_000] = nil
        var p = Plot()
        p.places = values.indices.map { Float($0) / Float(values.count - 1) }
        let g = Geometry(plot: p, scale: Scale(-4...9), top: 0, all: 500, width: 500, height: 100, isMirrored: false), runs = g.runs(of: values)
        #expect(runs.count == 2 && runs.joined().count < 1600 && runs.joined().contains(51_234) && runs.joined().contains(70_001))
        #expect(runs.allSatisfy { $0 == $0.sorted() } && g.columns().count <= 84)
    }

    @MainActor @Test func `another light grows out of the place that was pressed`() {
        var ui = interface(Text("a"))
        ui.at(5); ui.pointer(.down, x: 100, y: 50); ui.setLighting(.dark, wipes: true)
        let w = ui.display.composition.wipe
        #expect(w?.state(at: 5, width: 1200, height: 1000).radius == 0 && w?.state(at: 5, width: 1200, height: 1000).place == SIMD2(200, 100))
        #expect((w?.state(at: 5.55, width: 1200, height: 1000).radius ?? 0) > 1345 && w?.isDone(at: 5.6) == true)
        // Nobody asked: it only shines through.
        ui.at(9); ui.setLighting(.light, wipes: true)
        #expect(ui.display.composition.wipe?.state(at: 9, width: 10, height: 10).opacity == 1)
    }
}
