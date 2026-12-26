// Gallery/Gallery.swift
// A program with everything in it: values, an interface that reads them, and nothing about any platform.

import Loom
import LoomFlow

struct Task: Equatable { var id: Int, title: String, isDone: Bool }

final class Gallery {
    enum Page: String, CaseIterable { case tasks = "Tasks", glass = "Glass", controls = "Controls", million = "A million rows", languages = "Languages" }
    let page = Cell(Page.tasks)
    let tasks = Cell((1...6).map { Task(id: $0, title: ["Read the papers", "Draw a box", "Shape a text", "Move a card", "Ask an agent", "Go outside"][$0 - 1], isDone: $0 < 3) }, undoable: true)
    let title = Cell(""), notes = Cell("Several lines\nof text."), sound = Cell(true), size = Cell<Float>(0.4), more = Cell(false)
    /// How many hours later than now the sky is, how far drops are apart, and where the lens is.
    let shift = Cell<Float>(0), apart = Cell<Float>(4), lens = Cell(SIMD2<Float>(150, 40))
    var next = 7
    let open: Rule<Int>

    init() { open = Rule { [tasks] flow in flow[tasks].filter { !$0.isDone }.count } }

    func add(_ e: inout Edit) {
        guard !e[title].isEmpty else { return }
        e.name = "Add"
        e[tasks].insert(Task(id: next, title: e[title], isDone: false), at: 0)
        e[title] = ""
        next += 1
    }

    func body(_ ui: inout UI) {
        // The pages are beside the content where there is room, and above it where there isn't.
        let isNarrow = ui.isNarrow, style = Style.fills().align(.stretch)
        func content(_ ui: inout UI) {
            if !isNarrow { ui.group("Pages", Style.width(190).height(.fill).padding(10).gap(2).glass().align(.stretch)) { ui in pages(&ui) } }
            switch ui[page] {
            case .tasks: ui.part(.fills()) { ui in self.list(&ui) }
            case .glass: ui.part(.fills()) { ui in self.glass(&ui) }
            case .controls: ui.part(.fills()) { ui in self.controls(&ui) }
            case .million: ui.list("Rows", count: 1_000_000, rowHeight: 24) { ui, i in
                ui.row(.padding(14, 4).gap(10).width(.fill)) { ui in ui.text("Row \(i + 1)", .body, .width(.points(130))); ui.text("\((i + 1) * 7919 % 100_003)", TextLook.body.secondary) }
            }
            case .languages: ui.part(.fills()) { ui in self.languages(&ui) }
            }
        }
        if isNarrow {
            // The bar floats over the page, and frosts what goes by under it.
            ui.stack(Style.fills().align(.end)) { ui in
                ui.column(style) { ui in content(&ui) }
                ui.column(.padding(10)) { ui in
                    ui.group("Pages", Style.padding(6).gap(2).radius(24).glass(.floating)) { ui in ui.wrap(Style.gap(2).justify(.center)) { ui in pages(&ui) } }
                }
            }
        } else { ui.row(style) { ui in content(&ui) } }
        for p in Page.allCases { ui.with(id: p) { ui in ui.command("Show \(p.rawValue)") { e in e[self.page] = p } } }
    }

    func pages(_ ui: inout UI) {
        let t = ui.theme
        for p in Page.allCases {
            let isOn = ui[page] == p
            ui.with(id: p) { ui in
                ui.pressable("", isOn ? Style.padding(10, 6).radius(12).glass(.tinted(t.accent)) : Style.padding(10, 6).radius(12).hover(t.hover).pressed(t.press), isSelected: isOn) { ui in
                    ui.text(p.rawValue)
                } action: { e in e[self.page] = p }
            }
        }
    }

    func list(_ ui: inout UI) {
        let count = ui[open]
        ui.scroll("Tasks", .padding(24).gap(10).merges(8)) { ui in
            ui.text("Tasks", .title)
            let left = ui.string("{n} left", count: count)
            ui.text(left, TextLook.body.secondary)
            ui.row(.gap(8).width(.fill).maximum(width: 560)) { ui in
                ui.field("New task", title, placeholder: "What has to be done?")
                ui.button("Add", .prominent, key: .command("n")) { e in self.add(&e) }
            }
            for task in ui[tasks] {
                ui.with(id: task.id) { ui in
                    ui.row(Style.padding(12, 9).gap(10).width(.fill).maximum(width: 560).glass().radius(16).moves(), name: task.title) { ui in
                        ui.button(task.isDone ? "Reopen" : "Done", .plain) { e in
                            e.name = task.isDone ? "Reopen" : "Done"
                            if let i = e[self.tasks].firstIndex(where: { $0.id == task.id }) {
                                var x = e[self.tasks].remove(at: i); x.isDone.toggle(); if x.isDone { e[self.tasks].append(x) } else { e[self.tasks].insert(x, at: 0) }
                            }
                        }
                        ui.text(task.title, task.isDone ? TextLook.body.secondary : .body)
                        ui.spacer()
                        ui.button("Delete", .borderless) { e in e.name = "Delete"; e[self.tasks].removeAll { $0.id == task.id } }
                    }
                }
            }
        }
    }

    func glass(_ ui: inout UI) {
        ui.scroll("Glass", .padding(24).gap(16)) { ui in
            ui.text("Glass", .title)
            ui.group("Settings", Style.padding(16).gap(10).glass().radius(20).width(.fill).maximum(width: 460).align(.stretch)) { ui in
                ui.text("Hours from now", TextLook.caption.secondary)
                ui.slider("Hours from now", shift, in: -12...12)
                ui.text("How far apart", TextLook.caption.secondary)
                ui.slider("How far apart", apart, in: -30...40)
            }
            // On one level, glass runs together, and its pigments mix.
            ui.canvas(.size(420, 110).merges(22)) { ui in
                let gap = ui[apart]
                for (i, c) in [0x1B4FD8, 0xF7D21E, 0xE0567A, 0x17A398].enumerated() {
                    ui.with(id: i) { ui in ui.column(Style.size(76, 76).radius(38).glass(Glass(Color(UInt32(c)), depth: 0.9, frost: 0.8, height: 9)).place(14 + Float(i) * (76 + gap * 0.6), 14).moves()) { _ in } }
                }
            }
            // One over the other, light goes through all of them.
            ui.canvas(.size(420, 190)) { ui in
                for (i, c) in [0x1B9FE8, 0xF7D21E, 0xE8408A].enumerated() {
                    ui.with(id: i) { ui in ui.column(Style.size(170, 110).radius(26).padding(14).glass(Glass(Color(UInt32(c)), depth: 0.45, frost: 0.2, height: 9)).place(10 + Float(i) * 90, 8 + Float(i) * 32)) { ui in ui.text(["Cyan", "Yellow", "Magenta"][i], TextLook(15, Typeface(weight: 600))) } }
                }
            }
            // Over a text, it frosts.
            ui.canvas(.width(.fill).height(190).maximum(width: 560)) { ui in
                ui.text("Glass takes its colour from what is behind it, and from the light of the hour. Where it lies over words, as it does here, two texts would be in each other's way. So it frosts by itself, the more the busier it is there, and what is written on it can be read. Drag it, to see that.", TextLook(17), .width(.fill))
                let at = ui[lens]
                ui.column(Style.size(190, 64).radius(24).padding(16, 12).glass(.floating).place(at.x, at.y)) { ui in
                    ui.text("Read me anywhere", TextLook(15, Typeface(weight: 600)))
                    ui.onDrag { d, e in e[self.lens] += SIMD2(d.dx, d.dy) }
                }
            }
        }
    }

    func controls(_ ui: inout UI) {
        ui.scroll("Controls", .padding(24).gap(16)) { ui in
            ui.text("Controls", .title)
            ui.group("Settings", Style.padding(16).gap(12).glass().radius(20).width(.fill).maximum(width: 460).align(.stretch)) { ui in
                ui.field("Notes", notes, isMultiline: true)
                ui.toggle("Sound", sound)
                ui.slider("Size", size)
                ui.progress("Size", ui[size])
                ui.row(.gap(8)) { ui in
                    ui.column { ui in
                        ui.button("More") { e in e[self.more].toggle() }
                        ui.popover("More", isOpen: more) { ui in
                            for n in ["Rename", "Duplicate", "Share"] {
                                ui.with(id: n) { ui in ui.button(n, .borderless) { e in e[self.more] = false } }
                            }
                        }
                    }
                    ui.enabled(ui[sound]) { ui in ui.button("Play") { _ in } }
                }
            }
            ui.grid(columnWidth: 140, .gap(12).width(.fill)) { ui in
                for i in 0..<8 {
                    ui.with(id: i) { ui in
                        ui.column(Style.height(80 + 60 * ui[size]).radius(18).glass(Glass(Color(0.25 + Float(i) * 0.09, 0.5, 0.95 - Float(i) * 0.09), depth: 0.6, height: 6))) { _ in }
                    }
                }
            }
        }
    }

    func languages(_ ui: inout UI) {
        ui.scroll("Languages", .padding(24).gap(12)) { ui in
            ui.text("Languages", .title)
            for s in ["The quick brown fox jumps over the lazy dog.", "كل إنسان يولد حرا ومتساويا في الكرامة والحقوق.", "כל בני האדם נולדו בני חורין ושווים בערכם ובזכויותיהם.", "すべての人間は、生まれながらにして自由であり、かつ、尊厳と権利とについて平等である。", "सभी मनुष्यों को गौरव और अधिकारों के मामले में जन्मजात स्वतन्त्रता और समानता प्राप्त है।", "มนุษย์ทั้งหลายเกิดมามีอิสระและเสมอภาคกันในเกียรติศักดิ์และสิทธิ", "👩‍🚀 👨‍👩‍👧‍👦 🏳️‍🌈 🇮🇳"] {
                ui.with(id: s) { ui in ui.text(s, TextLook.body.size(17)) }
            }
        }
    }
}
