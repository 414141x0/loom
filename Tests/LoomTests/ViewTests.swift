@testable import Loom
import LoomFlow
import LoomLayout
import LoomLight
@testable import LoomViews
import Testing

@MainActor private func interface(_ view: some View, width: Float = 600) -> UI {
    var ui = UI(fonts: fonts) { ui in ui.show { view } }
    ui.settle(width)
    return ui
}
extension UI {
    mutating func press(_ label: String, _ role: Role = .button) { _ = apply(Command(only(label, role).id, .press, by: .person)); settle(width) }
    var labels: [String] { mutating get { outline().elements.map(\.label) } }
}

@MainActor private var bodies = 0

struct Counter: View {
    @State private var count = 0
    var name = "c"
    var body: some View {
        bodies += 1
        return HStack { Text("\(name) \(count)"); Button("Add \(name)") { count += 1; count += 1 } }
    }
}
struct Row: View, Hashable {
    let name: String
    var body: some View { bodies += 1; return Text(name) }
}
@MainActor final class Shop { @Shared(undoable: true) var cart = ["tea"]; @Shared var note = "" }

@MainActor @Suite(.serialized) struct ViewTests {
    @Test func `state belongs to a view, and only that one is made again`() {
        var ui = interface(VStack { Counter(name: "a"); Counter(name: "b") })
        bodies = 0
        ui.press("Add a")
        #expect(ui.labels.contains("a 2") && ui.labels.contains("b 0") && bodies == 1)
        // An action sees what the one before it has written.
        ui.press("Add a"); ui.press("Add b")
        #expect(ui.labels.contains("a 4") && ui.labels.contains("b 2"))
    }

    @Test func `a view that is the same is skipped, also with state and bindings`() {
        struct Leaf: View, Hashable {
            let n: Int
            @State private var own = 0
            @Binding var shared: Int
            @Environment(\.isNarrow) var isNarrow
            var body: some View { bodies += 1; return HStack { Text("\(n): \(own) \(shared)"); Button("Own \(n)") { own += 1 }; Button("Shared \(n)") { shared += 1 } } }
        }
        struct Whole: View {
            @State private var order = [1, 2, 3]
            @State private var shared = 0
            var body: some View { VStack { Button("Turn") { order.reverse() }; ForEach(order, id: \.self) { Leaf(n: $0, shared: $shared) } } }
        }
        var ui = interface(Whole())
        ui.press("Own 1"); ui.press("Own 1"); bodies = 0
        ui.press("Turn")
        #expect(bodies == 0 && ui.labels.contains("1: 2 0"))
        // The state is still that of its row, and what is shared reaches all of them.
        ui.press("Own 1"); ui.press("Shared 3")
        #expect(bodies == 4 && ui.labels.contains("1: 3 1") && ui.labels.contains("2: 0 1"))
    }

    @Test func `state that no body reads is kept too`() {
        struct Hidden: View {
            @State var clicks = 0
            @State var shown = -1
            var body: some View { VStack { Button("Click") { clicks += 1 }; Button("Show") { shown = clicks }; Text("shown \(shown)") } }
        }
        var ui = interface(Hidden())
        ui.press("Click"); ui.press("Click"); ui.press("Show")
        #expect(ui.labels.contains("shown 2"))
    }

    @Test func `bindings lead to parts of values`() {
        struct Person: Equatable { var name = "Ada", isAwake = true, age: Float = 0.5 }
        struct Form: View {
            @State var p = Person()
            var body: some View { VStack { TextField("Name", text: $p.name); Toggle("Awake", isOn: $p.isAwake); Slider("Age", value: $p.age); Text("\(p.name) \(p.isAwake) \(p.age)") } }
        }
        var ui = interface(Form())
        ui.press("Awake", .toggle)
        _ = ui.apply(Command(ui.only("Name", .field).id, .set("Bob"), by: .person)); _ = ui.apply(Command(ui.only("Age", .slider).id, .set("0.25"), by: .person)); ui.settle()
        #expect(ui.labels.contains("Bob false 0.25"))
    }

    @Test func `views that are the same aren't made again`() {
        struct Many: View {
            @State var names = ["x", "y", "z"]
            var body: some View { VStack { ForEach(names, id: \.self) { Row(name: $0) }; Button("More") { names.insert("w", at: 0) } } }
        }
        var ui = interface(Many())
        let old = ui.only("x", .text).id
        bodies = 0
        ui.press("More")
        #expect(bodies == 1 && ui.only("x", .text).id == old && ui.labels.contains("w"))
    }

    @Test func `models are shared, and steps can be undone`() {
        let shop = Shop()
        struct Cart: View { let shop: Shop; var body: some View { VStack { Text("\(shop.cart.count) things"); Button("Buy") { shop.cart.append("milk"); shop.cart.append("rice") } } } }
        var a = interface(Cart(shop: shop)), b = interface(Cart(shop: shop))
        a.press("Buy"); b.settle()
        #expect(a.labels.contains("3 things") && b.labels.contains("3 things"))
        a.undo(); a.settle()
        #expect(a.labels.contains("1 things"))
        // From outside, without an interface at hand.
        shop.cart = []
        a.settle(); b.settle()
        #expect(a.labels.contains("0 things") && b.labels.contains("0 things"))
    }

    @Test func `there is one element for a text with glass and padding, and two where it takes them`() {
        let one = interface(Text("a").padding(8).glass()), two = interface(Text("a").glass().padding(8)), none = interface(Text("a"))
        #expect(one.tree.boxes.count == none.tree.boxes.count && two.tree.boxes.count == none.tree.boxes.count + 1)
    }

    @Test func `room goes where it is wanted`() {
        var ui = interface(VStack(spacing: 0) {
            HStack(spacing: 0) { Text("l"); Spacer(); Text("r") }
            Counter(name: "c")
            Text("wide").frame(maxWidth: .infinity, alignment: .trailing)
            Color.black.frame(width: 50, height: 20).accessibilityLabel("box")
            Spacer()
            Text("end")
        }.padding(10))
        let l = ui.only("l", .text).frame, r = ui.only("r", .text).frame, w = ui.only("wide", .text).frame, b = ui.only("box", .image).frame, e = ui.only("end", .text).frame
        #expect(l.x == 10 && (r.x + r.width - 590).magnitude < 0.1 && (w.x + w.width - 590).magnitude < 0.1)
        #expect(b.width == 50 && b.height == 20 && (b.x + 25 - 300).magnitude < 0.6 && (e.y + e.height - 390).magnitude < 0.1)
    }

    /// Whether a view wants all the room can change, with nobody around it being made again.
    @Test func `a view that begins to fill makes those around it do so`() {
        struct Bar: View { @State var isWide = false; var body: some View { HStack { Text("t"); if isWide { Spacer() }; Button("Wide") { isWide.toggle() } } } }
        var ui = interface(VStack { Bar() })
        let narrow = ui.only("Wide", .button).frame
        ui.press("Wide")
        let wide = ui.only("Wide", .button).frame
        #expect((wide.x + wide.width - 600).magnitude < 0.1 && narrow.x < 400)
        ui.press("Wide")
        #expect(ui.only("Wide", .button).frame == narrow)
    }

    @Test func `pages, tabs, sheets and pickers work`() {
        struct Home: View {
            @State var asks = false
            @State var size = "M"
            var body: some View {
                TabView {
                    Tab("One") { NavigationStack { VStack { Text("root"); NavigationLink("Deeper") { Text("deep") } } } }
                    Tab("Two") { VStack { Picker("Size", selection: $size, options: ["S", "M", "L"]); Text("size \(size)"); Button("Ask") { asks = true } }.alert("Sure?", isPresented: $asks) { Button("Yes") { asks = false } } }
                }
            }
        }
        for width in [600, 300] as [Float] {
            var ui = interface(Home(), width: width)
            ui.press("Deeper")
            #expect(ui.labels.contains("deep") && !ui.labels.contains("root"))
            ui.press("Back")
            #expect(ui.labels.contains("root") && !ui.labels.contains("deep"))
            ui.press("Two"); ui.press("L")
            #expect(ui.labels.contains("size L"))
            ui.press("Ask")
            let f = ui.only("Sure?", .popover).frame
            #expect((f.x + f.width / 2 - width / 2).magnitude < 1)
            ui.press("Yes")
            #expect(!ui.labels.contains("Sure?"))
        }
    }

    @Test func `work ends with its view`() async throws {
        final class Log { var events: [String] = [] }
        struct Timer: View { let log: Log; var body: some View { Text("t").task { log.events.append("began"); do { try await Task.sleep(for: .seconds(60)) } catch { log.events.append("ended") } } } }
        struct Host: View { let log: Log; @State var on = true; var body: some View { VStack { if on { Timer(log: log) }; Button("Off") { on = false } } } }
        let log = Log()
        var ui = interface(Host(log: log))
        for _ in 0..<100 where log.events.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        ui.press("Off")
        for _ in 0..<100 where log.events.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(log.events == ["began", "ended"])
    }

    @Test func `lists make only what can be seen`() {
        var ui = interface(List(0..<1_000_000, id: \.self, name: "All") { i in HStack { Text("row \(i)"); Spacer(); Text("\(i % 7)") } })
        #expect(ui.tree.boxes.count < 250 && ui.labels.contains("row 3"))
    }

    @Test func `glass in a group runs together through views around it`() {
        struct Drop: View { let c: UInt32; var body: some View { Color.clear.frame(width: 40, height: 40).glass(Color(c), radius: 20) } }
        let ui = interface(GlassGroup(spacing: 12) { HStack(spacing: 4) { Drop(c: 0xFF0000); Drop(c: 0x0000FF) } })
        let w = ui.display.composition.table(ui.display.moment)
        #expect(ui.display.glazier.panes.count == 2 && w.all[Int(w.starts[1]) + 1].w == 1)
    }

    @Test func `the rest of the views`() async throws {
        @MainActor final class Log { @Shared var lines: [String] = [] }
        struct Page: View {
            let log: Log
            var body: some View {
                VStack {
                    Text("one two three four five six seven").lineLimit(1).frame(width: 60)
                    Grid(columnWidth: 100) { Group { Text("a"); Text("b") }.padding(4) }.frame(width: 220)
                    Divider()
                    ProgressView("Loading", value: 3, total: 4)
                    Rectangle().fill(Color(0xFF0000)).frame(width: 20, height: 10)
                    ZStack(alignment: .bottomTrailing) { Color.clear.frame(width: 50, height: 50); Text("corner") }
                    Text("tap").onTapGesture { log.lines.append("tapped") }
                    Text("here").onAppear { log.lines.append("appeared") }
                    if log.lines.contains("tapped") { AnyView(Text("seen")) }
                }
            }
        }
        let log = Log()
        var ui = interface(Page(log: log))
        let o = ui.outline().elements
        func frame(_ label: String) throws -> UI.Frame { try #require(o.first { $0.label == label }).frame }
        #expect(try frame("a").y == frame("b").y && frame("b").x == frame("a").x + 114)
        #expect(o.contains { $0.role == .progress && $0.value == "75%" })
        ui.press("tap")
        #expect(ui.labels.contains("seen"))
        // It wasn't done while the page was being made.
        for _ in 0..<100 where !log.lines.contains("appeared") { try await Task.sleep(for: .milliseconds(5)) }
        #expect(log.lines == ["tapped", "appeared"])
    }
}

@MainActor @Suite(.serialized) struct SampleTests {
    @Test func `an accent said in a body doesn't make it run for ever`() {
        var runs = 0
        var ui = UI(fonts: fonts) { ui in
            runs += 1
            ui.setAccent(Color(0x5E5CE6))
            ui.show { Text("Birds") }
        }
        ui.settle(300)
        let seen = runs
        ui.settle(300); ui.settle(300)
        check(runs == seen && seen <= 3 && !ui.needsUpdate)
    }

    @Test func `padding is around a symbol and doesn't make it smaller`() {
        var ui = interface(VStack(alignment: .leading) { Image(.star, label: "bare").symbolStyle(.symbol(20)); Image(.star, label: "padded").symbolStyle(.symbol(20)).padding(8) })
        let a = ui.only("bare", .image).frame, b = ui.only("padded", .image).frame
        #expect(a.width == 20 && a.height == 20 && b.width == 36 && b.height == 36)
    }

    @Test func `rolling text keeps its spaces`() {
        func width(_ s: String) -> Float { var ui = interface(HStack { Text(s).rolling() }); return ui.only(s, .text).frame.width }
        #expect(width("3 hr left") > width("3hrleft") + 4)
    }

    @Test func `what scrolls isn't named after all that is in it`() {
        var ui = interface(ScrollView { VStack { Text("one"); Text("two") } }.frame(height: 100))
        #expect(ui.outline().elements.filter { $0.role == .scroll }.allSatisfy { $0.label.isEmpty })
    }

    @Test func `a shelf is as high as its things and goes sideways`() {
        var ui = interface(VStack { ScrollView(.horizontal, "Shelf") { HStack(spacing: 10) { ForEach(0..<20) { Text("\($0)").frame(width: 100, height: 60) } } }; Text("below") }, width: 400)
        let shelf = ui.only("Shelf", .scroll).frame
        #expect(shelf.height == 60 && shelf.width <= 400 && ui.only("below", .text).frame.y >= shelf.y + 60)
        let before = ui.only("5", .text).frame.x
        ui.scroll(x: 50, y: shelf.y + 30, dx: -200, dy: 0)
        ui.settle(400)
        #expect(ui.only("5", .text).frame.x < before - 100)
    }

    @Test func `a link can look like anything, and a gauge says how much there is`() {
        var ui = interface(NavigationStack { VStack {
            NavigationLink("Garden") { Text("The garden itself") } label: { Text("a picture") }
            Button("$2") {}.buttonStyle(.prominent).accessibilityLabel("Buy seeds for $2")
            Gauge("Water", value: 3, in: 0...4) { Text("w") }.frame(width: 40, height: 40)
        } })
        #expect(ui.labels.contains("Water, 75 %"))
        ui.press("Garden")
        #expect(ui.labels.contains("The garden itself"))
        ui.press("Back"); ui.press("Buy seeds for $2")
    }

    @Test(arguments: [320, 900] as [Float]) func `a sheet with shelves comes and goes while everything moves`(_ width: Float) {
        struct Whole: View {
            @State private var isOpen = false
            var body: some View {
                TabView { Tab("One", symbol: .star) { NavigationStack { ScrollView { VStack {
                    HStack { Button("Open") { isOpen = true }; Text(isOpen ? "It is open" : "Closed") }.sheet("Food", isPresented: $isOpen, height: .part(0.85)) {
                        NavigationStack { ScrollView { VStack {
                            Button("Done") { isOpen = false }
                            ForEach(0..<2) { i in ScrollView(.horizontal, "Shelf \(i)") { HStack { ForEach(0..<9) { Text("\($0)").padding(20).glass(radius: 20) } } } }
                        } } }
                    }
                    ForEach(0..<6) { Text("row \($0)").padding(20).glass(radius: 20) }
                } } } }; Tab("Two", symbol: .heart) { Text("two") } }
            }
        }
        var ui = UI(fonts: fonts) { ui in ui.show { Whole() } }
        var now = 0.0
        func run(_ ui: inout UI, _ seconds: Double) { for _ in 0..<Int(seconds * 60) { now += 1.0 / 60; ui.update(width: width, height: 700, scale: 2, time: now) } }
        ui.setInsets(Edges(top: 50, bottom: 30))
        run(&ui, 0.5)
        func tap(_ label: String, _ ui: inout UI) {
            let f = ui.only(label, .button).frame, x = f.x + f.width / 2, y = f.y + f.height / 2
            ui.pointer(.down, x: x, y: y, isFinger: true); run(&ui, 0.05)
            ui.pointer(.up, x: x, y: y, isFinger: true); ui.pointer(.left, x: 0, y: 0, isFinger: true)
        }
        for wait in [1.0, 0.1, 1.0] {
            tap("Open", &ui); run(&ui, wait)
            #expect(ui.labels.contains("Done"))
            let before = ui.display.instances.count
            tap("Done", &ui); run(&ui, 0.05)
            // While it goes, it is there once and not twice.
            #expect(ui.display.instances.count <= before + 4)
            run(&ui, 1)
            #expect(!ui.labels.contains("Done"))
        }
    }

    @Test func `a keyboard on the screen covers nothing that is needed`() {
        struct Whole: View {
            @State private var isOpen = false
            @State private var text = ""
            var body: some View {
                TabView { Tab("One", symbol: .star) { ScrollView { VStack {
                    Button("Open") { isOpen = true }.sheet("Sheet", isPresented: $isOpen) { TextField("In a sheet", text: $text) }
                    ForEach(0..<20) { Text("row \($0)").frame(height: 40) }
                    TextField("Far down", text: $text)
                } } } }
            }
        }
        var ui = UI(fonts: fonts) { ui in ui.show { Whole() } }
        var now = 0.0
        func run(_ ui: inout UI) { for _ in 0..<60 { now += 1.0 / 60; ui.update(width: 320, height: 700, scale: 2, time: now) } }
        ui.setInsets(Edges(bottom: 30)); run(&ui)
        #expect(ui.outline().find("One", role: .button).count == 1)
        _ = ui.apply(Command(ui.only("Far down", .field).id, .focus, by: .person)); run(&ui)
        ui.setKeyboard(height: 300); run(&ui)
        let f = ui.only("Far down", .field).frame
        #expect(f.y >= 0 && f.y + f.height <= 400, "\(f)")
        // The tabs make room, and are there again after it.
        #expect(ui.outline().find("One", role: .button).isEmpty)
        ui.setKeyboard(height: 0); run(&ui)
        #expect(ui.outline().find("One", role: .button).count == 1)
        _ = ui.apply(Command(ui.only("Open", .button).id, .press, by: .person)); run(&ui)
        _ = ui.apply(Command(ui.only("In a sheet", .field).id, .focus, by: .person)); run(&ui)
        #expect(ui.only("In a sheet", .field).frame.y > 600)
        ui.setKeyboard(height: 300); run(&ui)
        let g = ui.only("In a sheet", .field).frame
        #expect(g.y + g.height <= 400 && g.y > 300, "\(g)")
    }

    @Test func `state that only a task knows is kept, too`() async throws {
        struct Counting: View {
            @State private var id = 0
            @State private var before: Int?
            @State private var told = "nothing"
            var body: some View {
                HStack {
                    Button("Next") { id += 1 }
                    Button("Later") { Task { before = 10 } }
                    Text(told)
                }
                .task(id: id) { told = before.map { "after \($0)" } ?? "first"; before = id }
            }
        }
        var ui = interface(Counting())
        func wait(for s: String) async throws { for _ in 0..<200 where !ui.labels.contains(s) { try await Task.sleep(for: .milliseconds(2)); ui.settle(600) } }
        try await wait(for: "first")
        ui.press("Next"); try await wait(for: "after 0")
        #expect(ui.labels.contains("after 0"))
        ui.press("Later"); try await Task.sleep(for: .milliseconds(20)); ui.settle(600)
        ui.press("Next"); try await wait(for: "after 10")
        #expect(ui.labels.contains("after 10"))
    }
}
