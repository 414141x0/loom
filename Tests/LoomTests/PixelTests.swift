import ColorKit
import FontLayout
import GPU
import GPUMetal
import Loom
import LoomFoundation
import LoomFlow
import LoomGPU
import LoomLight
import LoomViews
import Testing

@Suite(.serialized) struct PixelTests {
    struct Screen: ~Copyable {
        let gpu: MetalDevice
        var renderer: Renderer<MetalDevice>, delivery = Delivery()
        let target: GPUTexture
        let width: Int, height: Int
        init(_ w: Int, _ h: Int) throws {
            let g = try MetalDevice()
            let r = try Renderer(g, target: .rgba8), t = try g.makeTexture(width: w, height: h, format: .rgba8)
            gpu = g; renderer = r; target = t; width = w; height = h
        }
        mutating func draw(_ ui: inout UI) throws -> [UInt8] {
            ui.display.hand(over: &delivery)
            try renderer.take(&delivery)
            let frame = try renderer.draw(at: ui.time, width: width, height: height)
            try gpu.wait(for: gpu.submit(frame.before + [GPUPass(target: target, clearColor: SIMD4(1, 0, 1, 1), draws: frame.draws)]))
            return try gpu.pixels(of: target)
        }
        func at(_ p: [UInt8], _ x: Int, _ y: Int) -> SIMD4<UInt8> { let i = (y * width + x) * 4; return SIMD4(p[i], p[i + 1], p[i + 2], p[i + 3]) }
    }

    @Test func `boxes are where they belong, with their colours`() throws {
        var screen = try Screen(200, 200)
        let red = Color(1, 0, 0), blue = Color(0, 0, 1)
        var ui = UI(fonts: fonts) { ui in
            ui.column(.width(.points(100)).height(50).fill(red)) { _ in }
            ui.column(.width(.points(40)).height(40).fill(blue.opacity(0.5)).radius(20)) { _ in }
        }
        ui.update(width: 200, height: 200, scale: 1, time: 0)
        let p = try screen.draw(&ui)
        #expect(screen.at(p, 0, 0) == SIMD4(255, 0, 0, 255) && screen.at(p, 99, 49) == SIMD4(255, 0, 0, 255))
        // Next to them is the canvas, which shows through the second one and around its corners.
        let middle = screen.at(p, 20, 70), corner = screen.at(p, 1, 51), canvas = screen.at(p, 100, 10)
        #expect(canvas.x > 230 && canvas.x < 255 && corner == canvas)
        #expect(middle.z > 230 && middle.x < canvas.x - 90)
    }

    @MainActor @Test func `a border is over the ground that it is around`() throws {
        var screen = try Screen(100, 100)
        var ui = UI(fonts: fonts) { ui in ui.show { Text("").frame(width: 100, height: 100).background(Color(1, 0, 0), radius: 8).border(Color(0, 0, 1), width: 4, radius: 8) } }
        ui.update(width: 100, height: 100, scale: 1, time: 0)
        let p = try screen.draw(&ui)
        #expect(screen.at(p, 1, 50) == SIMD4(0, 0, 255, 255) && screen.at(p, 50, 50) == SIMD4(255, 0, 0, 255))
    }

    @Test func `a long text ends where its field does`() throws {
        var screen = try Screen(200, 60)
        var ui = UI(fonts: fonts) { ui in ui.container(.width(.points(100))) { $0.field("Path", String(repeating: "W", count: 60)) { _, _ in } } }
        ui.update(width: 200, height: 60, scale: 1, time: 0)
        let p = try screen.draw(&ui), canvas = screen.at(p, 199, 59)
        #expect((120..<200).allSatisfy { x in (0..<30).allSatisfy { screen.at(p, x, $0) == canvas } } && (10..<90).contains { screen.at(p, $0, 15).x < 100 })
    }

    @Test func `pictures can be painted over and turned around`() throws {
        var screen = try Screen(80, 40)
        // Red at the left, white at the right.
        let pixels: [UInt8] = (0..<16).flatMap { _ in (0..<16).flatMap { $0 < 8 ? [255, 0, 0, 255] : [255, 255, 255, 255] as [UInt8] } }
        let photo = Photo(.init(width: 16, height: 16, pixels: pixels))
        var ui = UI(fonts: fonts) { ui in
            ui.row { ui in
                ui.photo(photo, tint: Color(0.5, 1, 0.5), Style.size(40, 40))
                ui.photo(photo, isMirrored: true, Style.size(40, 40))
            }
        }
        for t in 0...3 { ui.update(width: 80, height: 40, scale: 1, time: Double(t)) }
        let p = try screen.draw(&ui), a = screen.at(p, 8, 20), b = screen.at(p, 32, 20), c = screen.at(p, 48, 20), d = screen.at(p, 72, 20)
        #expect(abs(Int(a.x) - 128) < 3 && a.y < 3 && abs(Int(b.x) - 128) < 3 && b.y > 252)
        #expect(c.y > 252 && d.x > 252 && d.y < 3)
    }

    /// The curve of `RoundedRectangle(style: .continuous)`, in radii from the corner. The first half goes along the side that is `room` long.
    @Test(arguments: [(SIMD2<Int>(300, 100), 40), (SIMD2(240, 240), 60), (SIMD2(200, 90), 45), (SIMD2(130, 110), 50)]) func `corners are those of Apple's shapes`(_ size: SIMD2<Int>, _ r: Int) throws {
        var screen = try Screen(300, 300)
        var ui = UI(fonts: fonts) { ui in ui.column(Style.size(Float(size.x), Float(size.y)).fill(Color(0, 0, 0)).radius(Float(r))) { _ in } }
        ui.update(width: 300, height: 300, scale: 1, time: 0)
        let p = try screen.draw(&ui), canvas = Double(screen.at(p, 299, 299).x)
        func half(_ side: Int) -> [SIMD2<Double>] {
            let start = min(Double(side) / 2 / Double(r), 1.52866), k = (start - 1) / 0.52866
            let c = [SIMD2(start, 0), SIMD2(0.96 + 0.12849 * k, 0), SIMD2(0.82 + 0.04841 * k, 0), SIMD2(0.63149, 0.07491)], m = [c[3], SIMD2(0.37282, 0.16906), SIMD2(0.16906, 0.37282), SIMD2(0.07491, 0.63149)]
            func at(_ b: [SIMD2<Double>], _ t: Double) -> SIMD2<Double> {
                let u = 1 - t, near = b[0] * (u * u * u) + b[1] * (3 * u * u * t), far = b[2] * (3 * u * t * t) + b[3] * (t * t * t)
                return near + far
            }
            return (0...100).map { at(c, Double($0) / 100) } + (1...50).map { at(m, Double($0) / 100) }
        }
        let edge = (half(size.x) + half(size.y).reversed().map { SIMD2($0.y, $0.x) }).map { $0 * Double(r) }
        // How high the edge is at a place across.
        func height(_ x: Double) -> Double {
            guard let i = edge.firstIndex(where: { $0.x <= x }), i > 0 else { return 0 }
            let a = edge[i - 1], b = edge[i]
            return a.x == b.x ? a.y : a.y + (b.y - a.y) * (a.x - x) / (a.x - b.x)
        }
        var worst = 0.0
        for y in 0..<min(size.y / 2, r * 2) { for x in 0..<min(size.x / 2, r * 2) {
            var cover = 0.0
            for i in 0..<16 { cover += min(max(Double(y + 1) - height(Double(x) + (Double(i) + 0.5) / 16), 0), 1) / 16 }
            worst = max(worst, abs(1 - Double(screen.at(p, x, y).x) / canvas - cover))
        } }
        // An edge that goes through a pixel at an angle covers up to a tenth more or less of it than its distance says.
        #expect(worst < 0.11, "\(worst)")
    }

    @Test func `what is outside of a clip isn't painted`() throws {
        var screen = try Screen(100, 100)
        var ui = UI(fonts: fonts) { ui in ui.scroll("s", .width(.points(50)).height(.points(50))) { ui in ui.column(.width(.points(90)).height(300).fill(Color(0, 0, 0))) { _ in } } }
        ui.update(width: 100, height: 100, scale: 1, time: 10)
        let p = try screen.draw(&ui)
        #expect(screen.at(p, 40, 49).x == 0 && screen.at(p, 40, 50).x > 60 && screen.at(p, 50, 20).x > 60)
    }

    /// The buffers of three frames are kept up to date in parts. Each frame has to look as if everything had been sent.
    @Test func `sending only changes looks the same`() throws {
        var screen = try Screen(600, 400), d = Dice(3)
        let items = Cell([1, 2, 3]), n = Cell(0)
        func body(_ ui: inout UI) {
            ui.scroll("s", .gap(4).padding(4)) { ui in
                for i in ui[items] { ui.with(id: i) { ui in ui.row(.fill(Color(0.2, Float(i % 7) / 7, 0.5)).radius(5).padding(4).shadow(Shadow(Color(0, 0, 0, 0.4), blur: 6, y: 2))) { ui in ui.text("item \(i), \(ui[n])", .body.color(Color(1, 1, 1))) } } }
            }
        }
        var ui = UI(fonts: fonts, body)
        for step in 0..<30 {
            switch step % 4 {
            case 0: ui.edit { $0[items].insert(step + 10, at: Int.random(in: 0...$0[items].count, using: &d)) }
            case 1: ui.edit { $0[n] += 1 }
            case 2: ui.edit { $0[items].remove(at: Int.random(in: 0..<$0[items].count, using: &d)) }
            default: ui.scroll(x: 50, y: 50, dx: 0, dy: Float(Int.random(in: -60...60, using: &d)))
            }
            ui.update(width: 300, height: 200, scale: 2, time: Double(step) * 10)
            ui.update(width: 300, height: 200, scale: 2, time: Double(step) * 10 + 5)
            let a = try screen.draw(&ui)
            var other = try Screen(600, 400), all = UI(fonts: fonts, body)
            all.update(width: 300, height: 200, scale: 2, time: 0)
            let y = ui.frame(of: ui.outline().elements[2].id)!.y
            all.scroll(x: 50, y: 50, dx: 0, dy: y - 4)
            all.update(width: 300, height: 200, scale: 2, time: 10); all.update(width: 300, height: 200, scale: 2, time: 20)
            let b = try other.draw(&all)
            var most = 0
            for i in a.indices { most = max(most, abs(Int(a[i]) - Int(b[i]))) }
            #expect(most <= 1, "step \(step)")
            if most > 1 { return }
        }
        #expect(screen.renderer.sent < 60_000)
    }

    private func shown(_ p: SIMD4<UInt8>) -> SIMD3<Float> { SIMD3(ColorCurve.sRGB.light(Float(p.x) / 255), ColorCurve.sRGB.light(Float(p.y) / 255), ColorCurve.sRGB.light(Float(p.z) / 255)) }

    /// The promise that liquid glass doesn't keep: whatever the hour, the colour of the glass and what is behind it, the ink on it can be read.
    @Test(arguments: [-90, -30.0, -12, -6, -2, 0.9, 1.1, 4, 8, 20, 45, 70, 90]) func `texts can be read on any glass at any hour`(_ altitude: Double) throws {
        var screen = try Screen(640, 480), d = Dice(UInt64(altitude + 100))
        for round in 0..<4 {
            let colors = (0..<12).map { _ in Color(.random(in: 0...1, using: &d), .random(in: 0...1, using: &d), .random(in: 0...1, using: &d)) }
            let depths = (0..<12).map { _ in Float.random(in: 0...2, using: &d) }, frosts = (0..<12).map { _ in Float.random(in: 0...1.5, using: &d) }
            var inks: [(Theme, Int, Int)] = []
            var ui = UI(fonts: fonts) { ui in
                ui.stack(.fills()) { ui in
                    // Black, white and texts, to make it hard.
                    ui.column(.fills()) { ui in for i in 0..<12 { ui.with(id: i) { ui in ui.text("Behind behind behind behind behind behind", TextLook(20).color(i % 2 == 0 ? .black : .white), .fill(i % 3 == 0 ? .white : .black)) } } }
                    ui.grid(columnWidth: 70, round % 2 == 0 ? .fills().gap(8) : .fills().gap(8).glass(Glass(colors[0], depth: 0.5, frost: 0.2))) { ui in
                        for i in 0..<12 {
                            // Each of them lies over the texts, by itself or on a sheet that does.
                            ui.with(id: i) { ui in ui.stack(.size(70, 60)) { ui in
                                ui.text("behind behind behind", TextLook(14).color(.white), .fill(.black))
                                ui.column(Style.fills().radius(8).glass(Glass(colors[i], depth: depths[i], frost: frosts[i], height: 6))) { ui in inks.append((ui.theme, i % 4, i / 4)) }
                            } }
                        }
                    }
                }
            }
            ui.setLighting(altitude > 80 ? .light : altitude < -80 ? .dark : Lighting(Daylight(sun: Sun(altitude: altitude, azimuth: 200))))
            ui.update(width: 320, height: 240, scale: 2, time: 0); ui.update(width: 320, height: 240, scale: 2, time: 9)
            let p = try screen.draw(&ui)
            #expect(inks.count >= 12)
            for (ink, x, y) in inks.suffix(12) {
                var least: Float = 99
                for dy in stride(from: 20, to: 100, by: 7) {
                    for dx in stride(from: 20, to: 120, by: 7) {
                        let at = SIMD2(x * 2 * 82 + dx, y * 2 * 68 + dy)
                        let q = screen.at(p, at.x, at.y), b = SIMD3(Float(q.x), Float(q.y), Float(q.z)) / 255
                        // Secondary texts are the hardest: they let some of the glass through.
                        let c = ink.secondary, k = c.opacity, w = SIMD3(Float(c.bits & 255), Float(c.bits >> 8 & 255), Float(c.bits >> 16 & 255)) / 255 * k + b * (1 - k)
                        let seen = SIMD3(ColorCurve.sRGB.light(w.x), ColorCurve.sRGB.light(w.y), ColorCurve.sRGB.light(w.z))
                        least = min(least, contrast(luminance(seen), luminance(shown(q))))
                    }
                }
                #expect(least >= 4.5, "sun at \(altitude), round \(round), glass \(x) \(y): \(least)")
            }
        }
    }

    @Test func `texts behind floating glass are frosted, and only those`() throws {
        var screen = try Screen(400, 200)
        func rough(_ p: [UInt8], _ x: Range<Int>) -> Int {
            var most = 0
            for y in 40..<160 { for x in x { most = max(most, abs(Int(screen.at(p, x, y).y) - Int(screen.at(p, x + 1, y).y))) } }
            return most
        }
        func page(_ isOver: Bool) -> UI {
            UI(fonts: fonts) { ui in
                ui.stack(.fills()) { ui in
                    if isOver { ui.text("Text text text text", TextLook(40).color(.black)) }
                    ui.column(Style.size(100, 80).glass(.floating).radius(10)) { _ in }
                }
            }
        }
        var over = page(true), alone = page(false)
        for t in [0.0, 5] { over.update(width: 200, height: 100, scale: 2, time: t); alone.update(width: 200, height: 100, scale: 2, time: t) }
        check(over.display.moment.frosts.count == 1); check(alone.display.moment.frosts.isEmpty)
        let p = try screen.draw(&over)
        #expect(rough(p, 120..<280) < 12 && rough(p, 0..<90) > 60)
    }

    @Test func `glass that is near runs together, and its colours mix like paint`() throws {
        var screen = try Screen(400, 200)
        let gap = Cell<Float>(4)
        var ui = UI(fonts: fonts) { ui in
            ui.row(Style.fills().gap(ui[gap]).merges(12)) { ui in
                ui.column(Style.size(80, 60).glass(Glass(Color(0x1B4FD8), depth: 1, frost: 2)).radius(20)) { _ in }
                ui.column(Style.size(80, 60).glass(Glass(Color(0xF7D21E), depth: 1, frost: 2)).radius(20)) { _ in }
            }
        }
        ui.update(width: 200, height: 100, scale: 2, time: 0)
        let near = shown(screen.at(try screen.draw(&ui), 164, 100))
        ui.edit { $0[gap] = 40 }
        ui.update(width: 200, height: 100, scale: 2, time: 1)
        let p = try screen.draw(&ui), far = shown(screen.at(p, 200, 100)), blue = shown(screen.at(p, 60, 100)), yellow = shown(screen.at(p, 320, 100))
        #expect(near.y > near.x * 1.5 && near.y > near.z, "\(near)")
        #expect(far.x > 0.8 && far.y > 0.8, "the canvas is between them: \(far)")
        #expect(blue.z > 3 * blue.x && yellow.x > 3 * yellow.z)
    }

    /// The shader and `Sheet` have the same formulas. This is where they would part.
    @Test func `the GPU agrees with the theory`() throws {
        var screen = try Screen(200, 200), d = Dice(11)
        for _ in 0..<20 {
            let g = Glass(Color(.random(in: 0.2...1, using: &d), .random(in: 0.2...1, using: &d), .random(in: 0.2...1, using: &d)), depth: .random(in: 0...0.6, using: &d), frost: .random(in: 0.2...1, using: &d), height: 0)
            let back = Color(.random(in: 0.5...1, using: &d), .random(in: 0.5...1, using: &d), .random(in: 0.5...1, using: &d))
            var ui = UI(fonts: fonts) { ui in ui.column(Style.fills().fill(back)) { ui in ui.column(Style.fills().glass(g)) { _ in } } }
            ui.update(width: 200, height: 200, scale: 1, time: 0)
            let got = shown(screen.at(try screen.draw(&ui), 100, 100))
            func parts(_ c: Color) -> SIMD3<Float> { SIMD3(ColorCurve.sRGB.light(Float(c.bits & 255) / 255), ColorCurve.sRGB.light(Float(c.bits >> 8 & 255) / 255), ColorCurve.sRGB.light(Float(c.bits >> 16 & 255) / 255)) }
            let p = Pigment(masstone: parts(g.color)), sheet = Sheet(Pigment(absorption: p.absorption * g.depth, scattering: g.frost))
            let want = pointwiseMax(sheet.seen(over: Spectrum(linear: parts(back)), in: ui.lighting.ambient).linear, .zero)
            // Below this, it was made readable.
            if luminance(want) > Lighting.leastInLight + 0.01, want.max() < 1 { #expect(apart(got, want) < 0.6, "\(got) \(want)") }
        }
    }

    /// Without that being said anywhere, two pieces are one drop as long as they are close.
    @Test func `new glass splits off from the piece next to it`() throws {
        var screen = try Screen(400, 200)
        let count = Cell(1)
        var ui = UI(fonts: fonts) { ui in
            ui.row(Style.fills().gap(50).merges(16)) { ui in
                for i in 0..<ui[count] { ui.with(id: i) { ui in ui.column(Style.size(60, 60).glass(Glass(i == 0 ? Color(0xD02020) : Color(0x2040D0), depth: 1, frost: 1.4)).radius(30).moves()) { _ in } } }
            }
        }
        ui.update(width: 200, height: 100, scale: 2, time: 0)
        ui.edit { $0[count] = 2 }
        var bare = UI(fonts: fonts) { _ in }
        bare.update(width: 200, height: 100, scale: 2, time: 0)
        let sky = try screen.draw(&bare)
        func sizes(at t: Double) throws -> (width: Int, isWhole: Bool) {
            ui.update(width: 200, height: 100, scale: 2, time: t)
            let p = try screen.draw(&ui)
            let row = (0..<400).map { x in let a = screen.at(p, x, 100), b = screen.at(sky, x, 100); return (0..<3).contains { abs(Int(a[$0]) - Int(b[$0])) > 30 } }
            return (row.reduce(0) { $0 + ($1 ? 1 : 0) }, !row.contains(true) ? false : !row[row.firstIndex(of: true)!...row.lastIndex(of: true)!].contains(false))
        }
        let first = try sizes(at: 0.001), early = try sizes(at: 0.12), late = try sizes(at: 3)
        #expect(first.isWhole && first.width < 130, "\(first)")
        #expect(early.isWhole && early.width > first.width, "\(early)")
        #expect(!late.isWhole && late.width > 200, "\(late)")
    }
}
