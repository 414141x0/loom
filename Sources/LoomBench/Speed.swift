// LoomBench/Speed.swift
// How long things take, on one core of this machine.

import FontLayout
import Foundation
import GPU
import GPUMetal
import Loom
import LoomAgents
import LoomDocuments
import LoomFlow
import LoomApple
import LoomGPU
import LoomLight
import LoomViews

func milliseconds(_ body: () throws -> Void) rethrows -> Double {
    let c = ContinuousClock(), d = try c.measure(body)
    return Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000
}
func short(_ v: Double) -> String { let k = v < 0.1 ? 10_000.0 : v < 10 ? 1000 : 10; return "\((v * k).rounded() / k)" }

/// The middle one of many times, and the slowest of 20.
@MainActor func report(_ name: String, _ times: [Double], _ more: String = "") {
    let t = times.sorted()
    print(name.padding(toLength: 46, withPad: " ", startingAt: 0), short(t[t.count / 2]).leftPad(9), "ms   p95", short(t[min(t.count * 95 / 100, t.count - 1)]).leftPad(9), "ms ", more)
}
extension String { func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: " ", count: n - count) + self } }

@MainActor func memory() -> Double {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let r = unsafe withUnsafeMutablePointer(to: &info) { p in unsafe p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { unsafe task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return r == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
}

/// Rows with a box, a name, a number and a button each: 6 elements.
@MainActor func board(_ cells: [Cell<Int>], _ order: Cell<[Int]>, isParted: Bool = true) -> (inout UI) -> Void {
    { ui in
        ui.scroll("Board", .padding(8).gap(2)) { ui in
            for i in ui[order] {
                ui.with(id: i) { ui in
                    ui.part(.width(.fill), input: i) { ui in
                        let v = ui[cells[i]]
                        ui.row(.padding(6, 3).gap(8).radius(4).fill(v % 2 == 0 ? .white : Color(0.93, 0.96, 1)).width(.fill)) { ui in
                            ui.text("Row \(i)", .body, .width(.points(120)))
                            ui.text("\(v)", .body, .width(.points(60)))
                            ui.button("+") { e in e[cells[i]] += 1 }
                        }
                    }
                }
            }
        }
    }
}

@MainActor func speed() throws {
    let n = 10_000, before = memory()
    let cells = (0..<n).map { Cell($0) }, order = Cell(Array(0..<n))
    var time = 0.0
    var ui = UI(fonts: systemFonts) { _ in }
    print("\(n) rows that all exist, \(n * 6) elements")
    report("first build", [milliseconds { ui = UI(fonts: systemFonts, board(cells, order)) }])
    report("first layout and painting", [milliseconds { ui.update(width: 800, height: 600, scale: 2, time: 0) }], "\(ui.display.instances.count) instances, \(Int(memory() - before)) MB")

    func frames(_ name: String, _ k: Int = 100, _ body: (inout UI, Int) -> Void) {
        var t: [Double] = []
        for i in 0..<k {
            time += 1.0 / 120; t.append(milliseconds { body(&ui, i); ui.update(width: ui.width, height: ui.height, scale: 2, time: time) })
        }
        report(name, t, "\(ui.work.parts) parts, \(ui.work.boxes) boxes, \(ui.work.painted) painted")
    }
    frames("one value of \(n) changes") { ui, i in ui.edit { $0[cells[(i * 37) % n]] += 1000 } }
    frames("one value, with another number of digits") { ui, i in ui.edit { $0[cells[(i * 37) % n]] = i % 2 == 0 ? 7 : 1_234_567 } }
    frames("1000 values change", 20) { ui, i in ui.edit { e in for k in 0..<1000 { e[cells[(i + k * 7) % n]] += 1 } } }
    frames("all values change", 10) { ui, i in ui.edit { e in for c in cells { e[c] += 1 } } }
    frames("a row goes to the front", 20) { ui, i in ui.edit { e in var o = e[order]; o.insert(o.remove(at: 5000 + i), at: 0); e[order] = o } }
    frames("everything is in another order", 5) { ui, i in ui.edit { e in var d = SystemRandomNumberGenerator(); e[order].shuffle(using: &d) } }
    frames("scrolling") { ui, i in ui.scroll(x: 100, y: 100, dx: 0, dy: -300) }
    var t: [Double] = []
    for i in 0..<20 { t.append(milliseconds { ui.update(width: Float(500 + i * 10), height: 600, scale: 2, time: time) }) }
    report("another width of the window", t, "\(ui.work.boxes) boxes")
    ui.update(width: 800, height: 600, scale: 2, time: time + 5)
    report("nothing", (0..<100).map { _ in milliseconds { ui.update(width: 800, height: 600, scale: 2, time: time + 9) } })

    print("\nA list of 1,000,000 rows")
    var list = UI(fonts: systemFonts) { ui in
        ui.list("Rows", count: 1_000_000, rowHeight: 26) { ui, i in
            ui.row(.padding(8, 4).gap(8)) { ui in ui.text("Row \(i)", .body, .width(.points(140))); ui.text("some text about number \(i * 7919 % 100_003)"); ui.spacer(); ui.text("\(i % 97) KB", TextLook.caption.secondary) }
        }
    }
    report("first frame", [milliseconds { list.update(width: 1000, height: 900, scale: 2, time: 0) }], "\(list.display.instances.count) instances")
    var easel = try Easel(2000, 1800), sent = 0, encode: [Double] = [], onGPU: [Double] = []
    func scroll(_ name: String, _ dy: Float) throws {
        var t: [Double] = []
        sent = 0; encode = []; onGPU = []
        for _ in 0..<200 {
            time += 1.0 / 120
            t.append(milliseconds { list.scroll(x: 500, y: 400, dx: 0, dy: -dy); list.update(width: 1000, height: 900, scale: 2, time: time) })
            var passes: [GPUPass] = []
            try encode.append(milliseconds { passes = try easel.prepare(&list, at: time) })
            onGPU.append(try easel.finish(passes)); sent += easel.renderer.sent
        }
        report(name, t, "\(list.work.made) made, \(sent / 200 / 1024) KB to the GPU a frame")
        report("    for the GPU", encode); report("    on the GPU", onGPU)
    }
    try scroll("scrolling, 20 points a frame", 20)
    try scroll("scrubbing, a new page each frame", 900)

    MainActor.assumeIsolated {
        print("\nThe same 10000 rows as views, each with a state of its own")
        let book = Counts()
        var views: UI?
        report("first build", [milliseconds { views = UI(fonts: systemFonts) { ui in ui.show { CountsPage(book: book) } } }])
        guard var page = views.take() else { return }
        var at = 0.0
        func frame() { at += 1.0 / 120; page.update(width: 800, height: 600, scale: 2, time: at) }
        report("first layout and painting", [milliseconds { frame() }])
        let adds = page.outline().elements.filter { $0.label == "Add" }.map(\.id)
        report("one state changes", (0..<100).map { i in milliseconds { _ = page.apply(Command(adds[i], .press, by: .person)); frame() } }, "\(page.work.parts) parts")
        report("all states change", (0..<10).map { _ in milliseconds { for a in adds { _ = page.apply(Command(a, .press, by: .person)) }; frame() } }, "\(page.work.parts) parts")
        report("a row goes to the front", (0..<20).map { _ in milliseconds { book.order.insert(book.order.removeLast(), at: 0); frame() } }, "\(page.work.parts) parts")
    }

    print("\nGlass: a page with a bit of everything, 2000 by 1800 pixels")
    for isOpen in [false, true] {
        let s = Settings()
        var page = UI(fonts: systemFonts, everything(s))
        page.edit { $0[s.open] = isOpen }
        page.update(width: 1000, height: 900, scale: 2, time: 0); page.update(width: 1000, height: 900, scale: 2, time: 9)
        var other = try Easel(2000, 1800), onGPU: [Double] = [], onCPU: [Double] = []
        for i in 0..<200 {
            let d = Daylight(sun: Sun(altitude: 30 + Double(i) / 100, azimuth: 120)), now = 10 + Double(i) / 120
            onCPU.append(milliseconds { page.setLighting(Lighting(d)); page.update(width: 1000, height: 900, scale: 2, time: now) })
            onGPU.append(try other.finish(other.prepare(&page, at: now)))
        }
        report(isOpen ? "on the GPU, with frosted glass over it" : "on the GPU", onGPU, "\(page.display.instances.count) instances, \(page.display.moment.frosts.count) pictures of what is behind")
        if !isOpen { report("another light", onCPU) }
    }

    print("\nAgents")
    let agents = 10_000, buttons = ui.outline().elements.filter { $0.role == .button }.map(\.id)
    report("outline of \(ui.outline().elements.count) elements", (0..<10).map { i in ui.edit { $0[cells[i]] += 1 }; ui.update(width: 800, height: 600, scale: 2, time: time); return milliseconds { _ = ui.outline() } })
    t = []
    for round in 0..<10 {
        t.append(milliseconds {
            for a in 0..<agents {
                _ = ui.apply(Command(buttons[(a * 31 + round) % buttons.count], .press, by: Author(rawValue: UInt32(a + 1)), seen: nil))
            }
            ui.update(width: 800, height: 600, scale: 2, time: time)
        })
    }
    report("\(agents) agents press a button each, one frame", t, "\(ui.work.parts) parts")
    let o = ui.outline(), old = o.epoch - 1, teller = Teller()
    report("one asks what is new", (0..<20).map { _ in milliseconds { _ = teller.tell(o, elements: o.changes(since: old)) } })
    report("\(agents) ask what is new, on all cores", (0..<5).map { _ in
        milliseconds { DispatchQueue.concurrentPerform(iterations: agents) { _ in _ = teller.tell(o, elements: o.changes(since: old)) } }
    })
    print("memory in the end:", Int(memory()), "MB")
}

@MainActor final class Counts { @Shared var order = Array(0..<10_000) }
struct CountsPage: View {
    let book: Counts
    var body: some View { ScrollView { VStack(spacing: 4) { ForEach(book.order, id: \.self) { CountRow(number: $0) } } } }
}
struct CountRow: View, Hashable {
    let number: Int
    @State private var count = 0
    var body: some View { HStack { Text("Row \(number)"); Spacer(); Text("\(count)"); Button("Add") { count += 1 } }.padding(4) }
}

/// One case again and again, for a profiler. `LoomBench again one|front|views|build|all`
@MainActor func again(_ what: String) {
    let n = 10_000, cells = (0..<n).map { Cell($0) }, order = Cell(Array(0..<n)), book = Counts()
    let isViews = what == "views" || what == "state" || what == "build"
    var ui = isViews ? UI(fonts: systemFonts) { ui in ui.show { CountsPage(book: book) } } : UI(fonts: systemFonts, board(cells, order))
    var at = 0.0, times: [Double] = []
    func frame(_ ui: inout UI) { at += 1.0 / 120; ui.update(width: 800, height: 600, scale: 2, time: at) }
    frame(&ui)
    let adds = what == "state" ? ui.outline().elements.filter { $0.label == "Add" }.map(\.id) : [], end = Date().addingTimeInterval(4)
    var i = 0
    while Date() < end {
        i += 1
        times.append(milliseconds {
            switch what {
            case "one": ui.edit { $0[cells[(i * 37) % n]] += 1000 }
            case "front": ui.edit { e in var o = e[order]; o.insert(o.remove(at: 5000), at: 0); e[order] = o }
            case "all": ui.edit { e in for c in cells { e[c] += 1 } }
            case "state": _ = ui.apply(Command(adds[i % n], .press, by: .person))
            case "build": ui = UI(fonts: systemFonts) { ui in ui.show { CountsPage(book: book) } }
            default: book.order.insert(book.order.removeLast(), at: 0)
            }
            frame(&ui)
        })
    }
    report(what, times, "\(ui.work.parts) parts, \(ui.work.boxes) boxes, \(ui.work.painted) painted")
}

/// Frames at a steady pace, as an app has them. Watch the clocks and the power meanwhile with Tools/gpuwatch.c. `LoomBench paced list|sky|glass|frost [frames a second]`
@MainActor func paced(_ what: String, _ rate: Double) throws {
    let s = Settings()
    var ui = switch what {
    case "list": UI(fonts: systemFonts) { ui in
        ui.list("Rows", count: 1_000_000, rowHeight: 26) { ui, i in ui.row(.padding(8, 4).gap(8)) { ui in ui.text("Row \(i)", .body, .width(.points(140))); ui.text("some text about number \(i * 7919 % 100_003)") } }
    }
    case "sky": UI(fonts: systemFonts) { ui in ui.sky(ui.daylight, .fills()) }
    default: UI(fonts: systemFonts, everything(s))
    }
    ui.edit { $0[s.open] = what == "frost" }
    var easel = try Easel(2000, 1800), onCPU: [Double] = [], onGPU: [Double] = []
    let clock = ContinuousClock(), start = clock.now
    for i in 0..<Int(rate * 5) {
        try? clock.sleepUntil(start + .seconds(Double(i) / rate))
        onCPU.append(try milliseconds {
            if what == "list" { ui.scroll(x: 500, y: 400, dx: 0, dy: -20) }
            ui.update(width: 1000, height: 900, scale: 2, time: Double(i) / rate)
            onGPU.append(try easel.finish(easel.prepare(&ui, at: Double(i) / rate)))
        })
    }
    report("\(what), the whole frame", onCPU); report("    of that on the GPU", onGPU)
}
extension ContinuousClock { func sleepUntil(_ t: Instant) throws { let d = now.duration(to: t); if d > .zero { usleep(UInt32(d.components.attoseconds / 1_000_000_000_000 + d.components.seconds * 1_000_000)) } } }

/// Reading: long documents, and a long conversation in which somebody writes. `LoomBench reading`
@MainActor func reading() {
    let book = String(repeating: manual + "\n\n", count: 400)
    var d = Document("")
    report("a document of \(book.utf8.count / 1024) KB is read", (0..<5).map { _ in milliseconds { d = Document(book) } }, "\(d.blocks.count) blocks")
    let talk = Conversation()
    for i in 0..<2000 { talk.append("Question \(i)?", isOwn: true); talk.append(manual) }
    var at = 0.0
    func frame(_ ui: inout UI) { at += 1.0 / 120; ui.update(width: 800, height: 900, scale: 2, time: at) }
    var page = UI(fonts: systemFonts) { [d] in $0.document(d) }
    report("its first frame", [milliseconds { frame(&page) }])
    var ui = UI(fonts: systemFonts) { $0.conversation(talk) }
    report("a conversation with \(talk.messages.count) messages, first frame", [milliseconds { frame(&ui) }])
    var times: [Double] = []
    while ui.needsTicks, at < 100 { times.append(milliseconds { frame(&ui) }) }
    report("frames that find out how high all rows are", times, "\(times.count) frames")
    let answer = talk.append(), letters = Array(manual)
    times = []
    for i in stride(from: 0, to: letters.count, by: 4) {
        times.append(milliseconds { answer.append(String(letters[i..<min(i + 4, letters.count)])); frame(&ui) })
    }
    answer.finish()
    report("four letters more, one frame", times, "\(ui.work.parts) parts")
    times = []
    for _ in 0..<600 { times.append(milliseconds { ui.scroll(x: 400, y: 400, dx: 0, dy: 60); frame(&ui) }) }
    report("a frame of scrolling through it", times)
    print("memory in the end:", Int(memory()), "MB")
}
