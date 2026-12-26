// LoomBench/Pages.swift
// Interfaces to measure and to look at.

import GalleryPages
import Loom
import LoomDocuments
import LoomFlow
import LoomViews

struct Settings {
    let name = Cell("Ada Lovelace"), loud = Cell(true), size = Cell<Float>(0.4), count = Cell(0, undoable: true), open = Cell(false)
}

/// Pages to look at, by their names.
@MainActor let gallery: [String: (inout UI) -> Void] = {
    var all: [String: (inout UI) -> Void] = ["everything": everything(Settings()), "basics": { ui in ui.show { Basics() } }, "gallery": { ui in ui.show { GalleryView() } }]
    for p in Page.allCases { all["\(p)"] = { ui in ui.show { p.view } } }
    all["tabs"] = { ui in ui.show { Tabs() } }
    let d = Document(manual)
    all["manual"] = { ui in ui.document(d) }
    return all
}()

/// A bit of everything.
@MainActor func everything(_ s: Settings) -> (inout UI) -> Void {
    { ui in
        let t = ui.theme
        ui.row(.fills().align(.stretch)) { ui in
            ui.group("Sidebar", Style.width(200).height(.fill).padding(12).gap(2).glass().merges(6).align(.stretch)) { ui in
                ui.text("Places", TextLook.caption.bold.secondary, .padding(8, 4))
                for (i, n) in ["Inbox", "Today", "مرحبا بالعالم", "日本語のテキスト", "Archive"].enumerated() {
                    ui.pressable("", i == 1 ? Style.padding(10, 6).radius(12).glass(.tinted(t.accent)) : Style.padding(10, 6).radius(12).hover(t.hover).pressed(t.press), isSelected: i == 1) { ui in
                        ui.text(n)
                    } action: { _ in }
                }
                ui.spacer()
                ui.progress("Storage", 0.62)
                ui.text("6.2 of 10 GB", TextLook.caption.secondary, .padding(0, 4))
            }
            ui.scroll("Content", .padding(24).gap(16)) { ui in
                ui.text("One tree, five readers", .title)
                ui.text("Data flow, layout, drawing, accessibility and agents all read the same nodes, so what an agent sees can't differ from what is on the screen. This paragraph is long enough to need several lines, whatever the width of the window happens to be.")
                ui.row(.gap(8)) { ui in
                    ui.button("Add one", .prominent) { e in e[s.count] += 1 }
                    ui.button("Reset") { e in e[s.count] = 0 }
                    ui.button("Delete…", isGrave: true) { e in e[s.count] = -1 }
                    ui.enabled(false) { ui in ui.button("Not now") { _ in } }
                    ui.text("\(ui[s.count])", .heading)
                    ui.button("More", .borderless) { e in e[s.open].toggle() }
                }
                ui.grid(columnWidth: 150, .gap(12).width(.fill)) { ui in
                    for i in 0..<7 {
                        ui.column(Style.padding(12).gap(4).glass(i % 2 == 0 ? .sheet : Glass(Color([0xF2B233, 0x3BA55D, 0xE0567A][i / 2]), depth: 0.35, frost: 0.4)).radius(18).align(.stretch)) { ui in
                            ui.text("Card \(i + 1)", TextLook.body.bold)
                            ui.text(i == 2 ? "This one has more to say than the others." : "Short", TextLook.caption.secondary)
                        }
                    }
                }
                ui.group("Settings", Style.padding(16).gap(12).glass().radius(20).width(.fill).maximum(width: 420).align(.stretch)) { ui in
                    ui.field("Name", s.name)
                    ui.toggle("Play sounds", s.loud)
                    ui.slider("Size", s.size)
                }
                ui.row(.gap(6).merges(14)) { ui in
                    for (i, c) in [0xF2B233, 0x2F6FED, 0xE0567A, 0x3BA55D].enumerated() {
                        ui.with(id: i) { ui in ui.column(Style.size(54, 54).radius(27).glass(Glass(Color(UInt32(c)), depth: 0.8, frost: 0.8, height: 8))) { _ in } }
                    }
                }
                ui.wrap(.gap(6).width(.fill)) { ui in
                    for w in ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu", "nu", "xi", "omicron"] {
                        ui.with(id: w) { ui in ui.text(w, .caption, Style.padding(8, 3).radius(20).glass(Glass(frost: 0.3, height: 2))) }
                    }
                }
            }
        }
        ui.popover("More", isOpen: s.open) { ui in
            for n in ["Rename", "Duplicate", "Share"] { ui.with(id: n) { ui in ui.button(n, .borderless) { e in e[s.open] = false } } }
        }
        ui.command("New document", key: .command("n")) { _ in }
    }
}

struct Tabs: View {
    var body: some View {
        TabView {
            Tab("Things", symbol: .grid) { Page.things.view }
            Tab("News", symbol: .bell, badge: 3) { Page.answers.view }
            Tab("Rows", symbol: .list) { Page.rows.view }
        }
    }
}

/// Everything that can be in a document, and what is hard to set.
let manual = """
# A manual for what is hard

Words may be **bold**, *italic*, ***both***, ~~wrong~~ or `code`, and [links go on where a line ends, however long they are](https://example.com), as this one does.

## Tasks

- [x] A thing that was done
- [ ] One that wasn't, with a text that is so long that it needs more than one line, which begin below each other
  - Deeper
    1. And deeper
    10. Until here

> A quote with two paragraphs.
>
> > And one in it.
>
> The end of it, with `code`.

| Name | What it says | Size |
|:--|:--|--:|
| First | A text that is long enough that it has to give way to the others when there is little room for it | 1.5 |
| 水 | 漢字 | 200 |

---

```python
# A line that is much longer than there is room for, so that it is pushed aside instead of being broken in the middle
def f(x): return x * 2
```

\((["```swift"] + (0..<60).map { "let line\($0) = \"\($0)\"" } + ["```"]).joined(separator: "\n"))

The end.
"""
