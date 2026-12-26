// LoomBench/Basics.swift
// A page of views, to be looked at.

import Loom
import LoomViews

private let photo = Photo(.init(width: 320, height: 200, pixels: (0..<320 * 200).flatMap { i in
    let x = i % 320, y = i / 320, isRing = ((x - 160) * (x - 160) + (y - 100) * (y - 100)) / 900 % 2 == 0
    return [UInt8(x * 255 / 320), isRing ? 190 : 90, UInt8(y * 255 / 200), 255] as [UInt8]
}))
@MainActor private let heart: Symbol = {
    guard let s = Symbol(svg: Array(#"<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 21C5 15 2 12 2 8a5 5 0 0 1 10-2 5 5 0 0 1 10 2c0 4-3 7-10 13z"/></svg>"#.utf8)) else { fatalError("no symbol") }
    return s
}()

struct Basics: View {
    @State private var name = ""
    @State private var size = 0.6
    @State private var isOn = true

    var body: some View {
        Form {
            Section("Pictures") {
                Flow(spacing: 14) {
                    Image(photo, label: "Rings").scaledToFit().frame(width: 110, height: 90)
                    Image(photo, label: "Rings").scaledToFill().cornerRadius(16).frame(width: 90, height: 90)
                    Image(photo, label: "Rings").scaledToFill().cornerRadius(45).frame(width: 90, height: 90).overlay(alignment: .topTrailing) { Circle().fill(Color(0xE8408A)).frame(width: 22, height: 22) }
                    Label("A heart", symbol: heart)
                    Image(heart, label: "Heart").scaledToFit().frame(width: 60, height: 60).foregroundStyle(Color(0xD1343A))
                }
            }
            Section("Shapes") {
                Flow(spacing: 14) {
                    Circle().fill(Color(0x2F6FED)).frame(width: 60, height: 60)
                    Capsule().stroke(Color(0x17A398), lineWidth: 3).frame(width: 90, height: 40)
                    RoundedRectangle(cornerRadius: 12).fill(Color(0xF7D21E)).stroke(Color(0x12141A), lineWidth: 2).frame(width: 60, height: 60)
                    Ellipse().fill(Color(0xE0567A)).frame(width: 90, height: 44)
                    Canvas(label: "A wave") { d in
                        var p = Path()
                        p.moveTo(Point(x: 4, y: d.height / 2))
                        for i in 0..<4 {
                            let x = 4 + Float(i) * 40; p.cubicTo(c1: Point(x: x + 14, y: 2), c2: Point(x: x + 26, y: d.height - 2), to: Point(x: x + 40, y: d.height / 2))
                        }
                        d.stroke(p, Color(0x1B4FD8), width: 4)
                    }.frame(width: 170, height: 60)
                }
            }
            Section("Settings") {
                LabeledContent("Name") { TextField("Name", text: $name).frame(width: 220) }
                Toggle("Sound", isOn: $isOn)
                Slider("Size", value: $size)
                HStack { Menu("Edit") { Button("Copy") {}; Button("Paste") {} }; DisclosureGroup("More") { Text("Even more") } }
                ViewThatFits { HStack { Button("One long title") {}; Button("Another long title") {}; Button("And a third one") {} }; VStack { Button("One") {}; Button("Another") {} } }
            }
        }
    }
}
