import GPUMetal
@testable import Loom
import LoomFlow
import LoomLayout
@testable import LoomViews
import Testing

@MainActor private func interface(_ view: some View, width: Float = 600) -> UI {
    var ui = UI(fonts: fonts) { ui in ui.show { view } }
    ui.settle(width)
    return ui
}
private struct Count: View {
    @State private var n = 0
    let name: String
    var body: some View { HStack { Text("\(name) is \(n)"); Button("More \(name)") { n += 1 } } }
}

@MainActor struct BasicsTests {
    @Test func `pages keep what they know`() {
        var ui = interface(TabView {
            Tab("One") { Count(name: "a") }
            Tab("Two") { NavigationStack { VStack { Count(name: "b"); NavigationLink("Deeper") { Count(name: "c") } } } }
        })
        ui.press("More a"); ui.press("More a"); ui.press("Two")
        check(ui.labels.contains("b is 0") && !ui.labels.contains("a is 2"))
        ui.press("More b"); ui.press("Deeper"); ui.press("More c")
        check(ui.labels.contains("c is 1") && !ui.labels.contains("b is 1"))
        ui.press("One")
        check(ui.labels.contains("a is 2") && !ui.labels.contains("c is 1"))
        // A press where a hidden button is does nothing.
        ui.press("Two")
        check(ui.labels.contains("c is 1"))
        ui.press("Back")
        check(ui.labels.contains("b is 1") && !ui.labels.contains("c is 1"))
        // A page that was left is gone.
        ui.press("Deeper")
        check(ui.labels.contains("c is 0"))
    }

    @Test func `a program can go to a page by itself`() {
        struct Pages: View {
            @State private var place: String? = "b"
            var body: some View {
                TabView {
                    Tab("One", value: "a", selection: $place) { Button("Elsewhere") { place = "b" } }
                    Tab("Two", value: "b", selection: $place) { Text("at \(place ?? "none")") }
                }
            }
        }
        var ui = interface(Pages())
        check(ui.labels.contains("at b"))
        ui.press("One"); ui.press("Elsewhere")
        check(ui.labels.contains("at b") && !ui.labels.contains("Elsewhere"))
    }

    @Test func `the first view that fits is shown, without making any again`() {
        struct Wide: View { var body: some View { ViewThatFits { HStack { Text("long and wide and more"); Color(1, 0, 0).frame(width: 300, height: 10) }; Text("middle one"); Text("s") } } }
        var ui = interface(Wide())
        check(ui.labels.contains("long and wide and more") && !ui.labels.contains("middle one") && !ui.labels.contains("s"))
        let before = ui.display.instances.count
        ui.settle(200)
        check(ui.labels.contains("middle one") && !ui.labels.contains("long and wide and more"))
        check(ui.display.instances.count < before)
        ui.settle(20)
        check(ui.labels.contains("s") && !ui.labels.contains("middle one"))
        ui.settle(600)
        check(ui.labels.contains("long and wide and more") && ui.display.instances.count == before)
        ui.settle(570)
        ui.update(width: 560, height: 500, scale: 2, time: 9)
        check(ui.work.parts == 0 && ui.work.elements == 0)
    }

    @Test func `readers, overlays and offsets`() {
        struct Half: View { var body: some View { GeometryReader { g in Text("\(Int(g.width)) wide").frame(width: g.width / 2, height: 20) } } }
        var ui = interface(Half())
        check(ui.labels.contains("600 wide"))
        ui.settle(420)
        check(ui.labels.contains("420 wide"))
        ui = interface(HStack(spacing: 0) {
            Text("base").overlay(alignment: .topTrailing) { Color(1, 0, 0).frame(width: 90, height: 90).accessibilityLabel("over") }.accessibilityLabel("both")
            Text("moved").offset(x: 40, y: 5)
            Text("next")
        })
        let both = ui.only("both", .group).frame, moved = ui.only("moved", .text).frame, next = ui.only("next", .text).frame, over = ui.only("over", .image).frame
        check(both.width < 60 && (over.x + over.width - both.x - both.width).magnitude < 0.6)
        check((moved.x - both.x - both.width - 40).magnitude < 0.6 && next.x < moved.x + moved.width - 30)
    }

    @Test func `menus, changes and drawers`() {
        struct Host: View {
            @State var n = 0
            @State var log = ""
            var body: some View {
                VStack {
                    Text("n \(n) \(log)").onChange(of: n) { old, new in log = "\(old)→\(new)" }
                    Menu("Edit") { Button("Up") { n += 1 }; Button("Down") { n -= 1 } }
                    Text("thing").contextMenu { Button("Reset") { n = 0 } }
                    DisclosureGroup("More") { LabeledContent("Size", value: "9") }
                }
            }
        }
        var ui = interface(Host())
        check(!ui.labels.contains("Up"))
        ui.press("Edit"); ui.press("Up")
        check(ui.labels.contains("n 1 0→1") && !ui.labels.contains("Up"))
        let f = ui.only("thing", .text).frame
        ui.pointer(.menu, x: f.x + 2, y: f.y + 2); ui.settle(600)
        ui.press("Reset")
        check(ui.labels.contains("n 0 1→0") && !ui.labels.contains("Reset"))
        ui.press("More")
        check(ui.labels.contains("Size") && ui.labels.contains("9"))
    }

    @Test func `drawings are painted when they are others`() throws {
        struct Chart: View {
            @State var high = 0.5
            @State var other = 0
            var body: some View {
                let other = other
                VStack(spacing: 0) {
                    Canvas(label: "chart") { d in d.fill(Path(width: d.width, height: d.height * Float(high)), Color(1, 0, 0)) }.frame(width: 40, height: 40)
                    Ellipse().fill(Color(0, 0, 1)).frame(width: 40, height: 20)
                    Button("Higher") { high = 1 }
                    Button("Other \(other)") { self.other += 1 }
                }
            }
        }
        var ui = interface(Chart())
        var screen = try PixelTests.Screen(1200, 1000)
        let f = ui.only("chart", .image).frame, x = Int(f.x + 20) * 2, y = Int(f.y) * 2
        var p = try screen.draw(&ui)
        check(screen.at(p, x, y + 20) == SIMD4(255, 0, 0, 255) && screen.at(p, x, y + 60).z > 80)
        check(screen.at(p, x, y + 100) == SIMD4(0, 0, 255, 255) && screen.at(p, x - 38, y + 82).z != 255)
        let (known, page) = (ui.display.atlas.pictures.count, ui.display.atlas.pictures.takeChanges(ofPage: 0))
        #expect(known == 2 && page == nil)
        ui.press("Other 0")
        let again = ui.display.atlas.pictures.takeChanges(ofPage: 0)
        #expect(again == nil)
        ui.press("Higher")
        p = try screen.draw(&ui)
        check(screen.at(p, x, y + 60) == SIMD4(255, 0, 0, 255) && ui.display.atlas.pictures.count == 2)
    }

    @Test func `photos fit and fill, and circles are round`() throws {
        // Red on the left, green on the right, twice as wide as high.
        let photo = Photo(.init(width: 64, height: 32, pixels: (0..<64 * 32).flatMap { $0 % 64 < 32 ? [255, 0, 0, 255] as [UInt8] : [0, 255, 0, 255] }))
        var ui = interface(VStack(spacing: 0) {
            Image(photo, label: "fit").scaledToFit().frame(width: 40, height: 40)
            Image(photo, label: "fill").scaledToFill().frame(width: 40, height: 40)
            Image(photo, label: "round").scaledToFill().cornerRadius(20).frame(width: 40, height: 40)
            Circle().fill(Color(0, 0, 1)).frame(width: 80, height: 40).accessibilityLabel("circle")
        })
        var screen = try PixelTests.Screen(1200, 1000)
        let p = try screen.draw(&ui)
        func at(_ name: String, _ role: Role, _ x: Float, _ y: Float) -> SIMD4<UInt8> { let f = ui.only(name, role).frame; return screen.at(p, Int((f.x + x) * 2), Int((f.y + y) * 2)) }
        let red = SIMD4<UInt8>(255, 0, 0, 255), green = SIMD4<UInt8>(0, 255, 0, 255)
        check(at("fit", .image, 5, 20) == red && at("fit", .image, 35, 20) == green && at("fit", .image, 5, 5) != red)
        check(at("fill", .image, 5, 5) == red && at("fill", .image, 35, 38) == green)
        check(at("round", .image, 10, 20) == red && at("round", .image, 2, 2) != red)
        check(at("circle", .image, 40, 20) == SIMD4(0, 0, 255, 255) && at("circle", .image, 10, 20) != SIMD4(0, 0, 255, 255))
    }

    @Test func `what moves also fades`() {
        struct Fade: View { @State var on = true; var body: some View { VStack { Text("x").opacity(on ? 1 : 0).animation(); Button("Go") { on.toggle() } } } }
        var ui = interface(Fade())
        ui.press("Go")
        _ = ui.update(width: 600, height: 500, scale: 2, time: ui.time + 0.05)
        guard let s = ui.tree.spaces.allSlots.compactMap({ ui.tree.spaces[slot: $0] }).first(where: { $0.place.pose.opacity == 0 }) else { return #expect(Bool(false)) }
        #expect(!s.place.fade.isNone)
        ui.settle(600)
        _ = ui.update(width: 600, height: 500, scale: 2, time: ui.time + 5)
        check(!ui.isMoving)
    }

    @Test func `what is around a view is as wide as the view may be`() {
        struct Card: View {
            @State var most: Float = 200
            var body: some View {
                VStack(alignment: .leading) {
                    HStack { Text("one"); Spacer() }.frame(maxWidth: most).contextMenu { Text("menu") }
                    HStack { Text("two"); Spacer() }.frame(maxWidth: 100).padding(4).overlay { Text("over") }
                    Button("Wider") { most = 300 }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        var ui = interface(Card())
        #expect(ui.only("one", .text).frame.x == ui.only("two", .text).frame.x - 4 && ui.only("one", .text).frame.x < 20)
        #expect(abs(ui.only("over", .text).frame.x + ui.only("over", .text).frame.width / 2 - 54) < 1)
        ui.press("Wider")
        #expect(ui.only("one", .text).frame.x < 20)
    }

    @Test func `what is narrower than its scroll view is in the middle of it`() {
        var ui = interface(ScrollView("Posts") { HStack { Text("one"); Spacer() }.frame(maxWidth: 100).padding(10) })
        let room = ui.only("Posts", .scroll).frame, text = ui.only("one", .text).frame
        #expect(room.width > 200 && abs(text.x - (room.x + room.width / 2 - 50)) < 1)
    }
}
