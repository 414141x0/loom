// LoomDocuments/Showing.swift
// Documents and conversations on a screen.

import FontLayout
public import Loom
import LoomFlow
import LoomLayout
import VectorSymbols

/// How a document is set.
public struct DocumentLook: Hashable, Sendable {
    /// The size of its letters. All others follow from it.
    public var size: Float
    /// How wide it is at most. Lines that are longer than about 80 letters are hard to go back from.
    public var width: Float
    public init(size: Float = 14, width: Float = 680) { self.size = size; self.width = width }

    var body: TextLook { TextLook(size).leading(1.5) }
    var code: TextLook { TextLook((size * 0.9).rounded(), Typeface(.monospaced)).leading(1.45) }
    var small: TextLook { TextLook((size * 0.82).rounded()) }
    func heading(_ level: Int) -> TextLook {
        let times: Float = switch level { case 1: 1.75; case 2: 1.4; case 3: 1.18; default: 1.04 }
        return TextLook((size * times).rounded(), Typeface(weight: 680)).leading(1.25)
    }
}

extension UI {
    /// A document that is scrolled in. Its blocks are the rows of a list, so that a long one costs as much as a short one.
    public mutating func document(
        _ d: Document, name: String = "Document", _ look: DocumentLook = DocumentLook(), _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        part(style.selectable(), line: line, column: column) { ui in
            _ = ui[d.version]
            ui.list(name, count: d.known.count, rowHeight: look.size * 3, id: { d.known[$0].id }, .fills().padding(0, 20).selectable(), options: .measuresRows) { ui, i in
                if i < d.known.count { ui.centered(look) { $0.block(i, of: d, look) } }
            }
        }
    }

    /// A conversation. It stays at its end while it goes on, unless a person has scrolled away from there to read.
    public mutating func conversation(
        _ c: Conversation, name: String = "Conversation", _ look: DocumentLook = DocumentLook(), _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        part(style.selectable(), line: line, column: column) { ui in
            _ = ui[c.version]
            let size = look.size
            ui.list(
                name, count: c.rows, rowHeight: size * 3, id: { let p = c.place(ofRow: $0); return p.message << 24 | p.block },
                .fills().padding(0, 20).selectable(), options: [.measuresRows, .staysAtEnd]
            ) { ui, i in
                guard i < c.rows else { return }
                let p = c.place(ofRow: i), m = c.messages[p.message], isFirst = p.block == 0 && p.message > 0
                ui.centered(look, above: isFirst ? (size * 1.7).rounded() : 0) { ui in
                    // Who has said it is seen by where it stands. Answers are long, and have no box around them that would take room from them.
                    if m.isOwn {
                        ui.container(.width(.fill).align(.end)) { ui in
                            ui.group("You", Style.padding(size, (size * 0.6).rounded()).radius(size * 1.3).fill(ui.theme.accent.opacity(ui.theme.isLight ? 0.38 : 0.16)).maximum(width: look.width * 0.8)) { ui in
                                for k in m.document.known.indices { ui.with(id: k) { $0.block(k, of: m.document, look) } }
                            }
                        }
                    } else if m.document.known.isEmpty { ui.caption("…", look.body.secondary) } else { ui.block(p.block, of: m.document, look) }
                }
            }
        }
    }

    /// In the middle, and not wider than it can be read.
    private mutating func centered(_ look: DocumentLook, above: Float = 0, _ body: (inout UI) -> Void) {
        container(Style.width(.fill).padding(Edges(start: 16, top: above, end: 16)).align(.center)) { ui in ui.container(.width(.fill).maximum(width: look.width)) { body(&$0) } }
    }

    // MARK: - Blocks

    /// A block with the room above it, and what says how deep it is.
    private mutating func block(_ i: Int, of d: Document, _ look: DocumentLook) {
        let b = d.known[i], before = i > 0 ? d.known[i - 1] : nil, size = look.size, step = (size * 1.6).rounded()
        // Whole points, so that grounds that go on in the next row meet.
        let above: Float = if b.continues || before == nil { 0 } else if case .heading = b.kind { (size * 1.6).rounded() } else if b.isTight { (size * 0.3).rounded() } else { (size * 0.85).rounded() }
        if b.quotes == 0, b.depth == 0 { return container(.width(.fill).padding(Edges(top: above))) { $0.content(i, of: d, look) } }
        container(Style.width(.fill).arranged(.row, align: .stretch)) { ui in
            // The line beside a quote goes on from block to block.
            for k in 0..<b.quotes { ui.container(Style.width(size).padding(Edges(top: k < before?.quotes ?? 0 ? 0 : above))) { $0.container(Style.width(3).height(.fill).fill($0.theme.text.opacity(0.22))) { _ in } } }
            ui.container(Style.width(.fill).padding(Edges(start: step * Float(max(b.depth - 1, 0)), top: above)).arranged(.row)) { ui in
                if b.depth > 0 {
                    // Marks are at the side of what they are for, where the eye finds the next one.
                    ui.container(Style.minimum(width: step).padding(Edges(end: size * 0.45)).align(.end)) { $0.marker(b.marker, look) }
                }
                ui.container(.width(.fill)) { $0.content(i, of: d, look) }
            }
        }
    }
    private mutating func marker(_ m: Block.Marker?, _ look: DocumentLook) {
        switch m {
        case nil: break
        case .bullet: caption("•", look.body.secondary)
        case .number(let n): caption("\(n).", look.body.secondary.tabular)
        case .task(let isDone):
            container(Style.height((look.size * 1.5).rounded()).justify(.center)) { $0.symbol(isDone ? .checkSquare : .square, SymbolLook.symbol((look.size * 1.15).rounded()).color(isDone ? $0.theme.accentText : $0.theme.secondary)) }
        }
    }
    private mutating func content(_ i: Int, of d: Document, _ look: DocumentLook) {
        let b = d.known[i]
        switch b.kind {
        case .paragraph:
            let mark = switch b.marker { case .bullet: "• "; case .number(let n): "\(n). "; case .task(let isDone): isDone ? "[x] " : "[ ] "; case nil: "" }
            text(b.text, look.body, copiedAfter: mark)
        case .heading(let level): text(b.text, look.heading(level))
        case .rule: container(.width(.fill).padding(0, (look.size * 0.7).rounded())) { $0.divider() }
        case .code(let language): code(i, of: d, language, look)
        case .table(let rows, let sides): table(rows, sides, look)
        }
    }

    private mutating func table(_ rows: [Block.Row], _ sides: [Block.Side], _ look: DocumentLook) {
        let t = theme
        container(Style.maximum(width: look.width).radius(10).border(t.separator).clipped()) { ui in
            ui.table(columns: sides.count) { ui in
                for (r, row) in rows.enumerated() {
                    for (c, cell) in row.enumerated() {
                        let side: TextAlignment = switch sides[c] { case .start: .start; case .center: .center; case .end: .end }
                        let l = (r == 0 ? look.body.bold : look.body).leading(1.35).aligned(side)
                        ui.container(Style.padding((look.size * 0.8).rounded(), (look.size * 0.45).rounded()).align(.stretch).fill(t.text.opacity(r == 0 ? 0.09 : r % 2 == 0 ? 0.04 : 0))) { ui in
                            ui.text(cell, c > 0 && sides[c] == .end ? l.tabular : l, .width(.fill))
                        }
                    }
                }
            }
        }
    }

    /// Lines of a program on a ground of their own. Those of a long one are in several rows, whose grounds go on in each other.
    private mutating func code(_ i: Int, of d: Document, _ language: String, _ look: DocumentLook) {
        let b = d.known[i], goesOn = i + 1 < d.known.count && d.known[i + 1].continues, t = theme, pad = look.size.rounded()
        let words = Colouring.color(b.text.string, language: language, t.isLight ? .dark : .light)
        // What is cut off are the corners in the middle.
        container(Style.width(.fill).padding(Edges(top: b.continues ? -pad : 0, bottom: goesOn ? -pad : 0)).clipped()) { ui in
            ui.container(Style.width(.fill).radius(12).fill(t.text.opacity(0.06)).padding(Edges(across: 0, along: pad))) { ui in
                if !b.continues {
                    ui.row(Style.width(.fill).padding(Edges(start: pad, end: 6, bottom: 2)).shift(0, -4)) { ui in
                        ui.caption(language, look.small.secondary); ui.spacer()
                        let isCopied = ui.state(false)
                        ui.after(ui[isCopied] ? 1.6 : nil) { $0[isCopied] = false }
                        ui.button(ui[isCopied] ? "Copied" : "Copy code", symbol: ui[isCopied] ? .check : .copy, .borderless, showsTitle: false) { [services = ui.services] e in
                            services.copy(d.program(at: i)); e[isCopied] = true
                        }
                    }
                }
                // It is easier to push a line aside than to read one that was broken. The parts of a long program go together, all as far as its
                // longest line, wherever that is.
                let whole = d.extent(ofProgramAt: i)
                var s = Style.width(.fill).padding(pad, 0)
                s.box.scrolls = .horizontal
                if whole.count > 1 { s = s.scrolls(with: Program(document: ObjectIdentifier(d), first: whole.lowerBound)) }
                let least = whole.count > 1 ? Float(d.known[whole].reduce(0) { max($0, $1.columns) }) * ui.width(of: "0", look.code) : 0
                ui.container(s) { $0.text(words, look.code, .minimum(width: least)) }
            }
        }
    }
}

private struct Program: Hashable { let document: ObjectIdentifier, first: Int }

extension Document {
    /// The blocks of the program that a block is a part of.
    func extent(ofProgramAt i: Int) -> Range<Int> {
        var a = i, b = i + 1
        while a > 0, known[a].continues { a -= 1 }
        while b < known.count, known[b].continues { b += 1 }
        return a..<b
    }
    /// The whole program that begins with a block.
    func program(at i: Int) -> String {
        var s = known[i].text.string, k = i + 1
        while k < known.count, known[k].continues { s += "\n" + known[k].text.string; k += 1 }
        return s
    }
}
