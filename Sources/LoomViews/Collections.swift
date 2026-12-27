// LoomViews/Collections.swift
// Things that are pushed along, put in order, or looked up in columns.

public import Loom
import LocaleKit
import LoomFlow
import LoomFoundation
import LoomLayout
import VectorSymbols

// MARK: - Pages side by side

/// Views side by side, one of them in the middle. They are pushed along with a finger and come to rest where one begins.
public struct Carousel<Data: RandomAccessCollection, ID: Hashable, Content: View>: Primitive {
    let data: Data, id: (Data.Element) -> ID, share: Float, content: (Data.Element) -> Content
    @Binding var current: Int
    /// - Parameters:
    ///   - current: The one in the middle, counted from 0.
    ///   - share: How much of the width one takes. Those next to it show in the rest, and are a little farther away.
    public init(_ data: Data, id: @escaping (Data.Element) -> ID, current: Binding<Int>, share: Double = 0.8, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.data = data; self.id = id; self.share = Float(min(max(share, 0.1), 1)); _current = current; self.content = content
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around, now = Scope.reading(&ui) { current }
        ui.apart(box) { ui in
            ui.pages("Pages", Style.fills().align(.stretch), share: share, current: now, { ui in
                for e in data {
                    ui.with(id: id(e)) { ui in
                        Scope.within(around) { ui.container(Style.width(.part(share)).align(.stretch).receding(share < 1 ? 0.14 : 0)) { $0.make { content(e) } } }
                    }
                }
            }, stopped: Scope.action { current = min(max($0, 0), data.count - 1) })
        }
    }
}
extension Carousel where Data.Element: Identifiable, ID == Data.Element.ID {
    public init(_ data: Data, current: Binding<Int>, share: Double = 0.8, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.init(data, id: { $0.id }, current: current, share: share, content: content)
    }
}

/// Dots that say which of a few pages is shown. For more than ten, say it with a number.
public struct PageControl: View {
    let count: Int
    @Binding var current: Int
    @Environment({ $0.theme }) private var theme
    public init(count: Int, current: Binding<Int>) { self.count = count; _current = current }
    public var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count) { i in
                Button("Page \(i + 1)", action: { current = i }) {
                    // The dot is small. What can be pressed isn't.
                    EmptyView().frame(width: i == current ? 18 : 7, height: 7).background(theme.text.opacity(i == current ? 0.8 : 0.3), radius: 3.5).padding(5)
                }
                .buttonStyle(.bare)
            }
        }
    }
}

// MARK: - Rows with more behind them

extension View {
    /// Buttons behind the end of a row. A finger pushes the row aside to get to them.
    ///
    /// They are there for those who know them. Whatever they do can be done in another way as well, such as with a context menu.
    public func swipeActions(@ViewBuilder _ actions: @escaping () -> some View) -> some View {
        made { view, box, ui in
            let around = Scope.around
            ui.apart(box) { ui in
                ui.pages("", Style.width(.fill).align(.center)) { ui in
                    ui.container(Style.width(.part(1)).align(.stretch)) { view.make(in: &$0) }
                    ui.container(Style.padding(8, 0).gap(6).arranged(.row, align: .center)) { ui in Scope.within(around) { ui.make(Box(), actions) } }
                }
            }
        }
    }
}

/// A column of things that a person can put in another order. The one that is held is lifted, and the others make room.
public struct ReorderableStack<Item: Identifiable, Row: View>: View {
    @Binding var items: [Item]
    let spacing: Float, row: (Item) -> Row
    @State private var held: Item.ID?
    /// How far it is from where it belongs now, and how many places it has gone since it was taken.
    @State private var away: Float = 0
    @State private var steps = 0
    public init(_ items: Binding<[Item]>, spacing: Float = 8, @ViewBuilder row: @escaping (Item) -> Row) { _items = items; self.spacing = spacing; self.row = row }

    private func move(_ id: Item.ID, by d: Int) {
        guard let i = items.firstIndex(where: { $0.id == id }), items.indices.contains(i + d) else { return }
        items.insert(items.remove(at: i), at: i + d)
    }
    private func drag(_ id: Item.ID, _ d: Drag) {
        if d.phase == .ended { held = nil; away = 0; steps = 0; return }
        held = id
        let step = d.height + spacing, i = items.firstIndex { $0.id == id } ?? 0
        // It changes places when it has covered half of the way.
        let wanted = min(max(Int((d.dy / step).rounded(.toNearestOrAwayFromZero)), steps - i), steps + items.count - 1 - i)
        if wanted != steps { let now = wanted > steps ? 1 : -1; for _ in 0..<abs(wanted - steps) { move(id, by: now) }; steps = wanted }
        away = d.dy - Float(steps) * step
    }
    public var body: some View {
        VStack(spacing: spacing) {
            ForEach(items) { item in
                let isHeld = held == item.id
                Lifted(isHeld: isHeld, away: isHeld ? away : 0, content: row(item))
                    .onDrag { drag(item.id, $0) }
                    .accessibilityAction(named: "Move up") { move(item.id, by: -1) }
                    .accessibilityAction(named: "Move down") { move(item.id, by: 1) }
            }
        }
    }
}
private struct Lifted<Content: View>: Primitive {
    let isHeld: Bool, away: Float, content: Content
    func _make(_ box: Box, _ ui: inout UI) {
        var s = box.holder.width(.fill).align(.stretch).offset(0, away).moves(.smooth).raised(isHeld).radius(.card)
        if isHeld { s = s.shadow(Shadow(Color(0, 0, 0, 0.3), blur: 18, y: 8)) }
        ui.container(s) { ui in
            ui.container(Style.width(.fill).align(.stretch).scale(isHeld ? 1.03 : 1).moves(.quick)) { content.make(in: &$0) }
        }
    }
}

/// Pictures of people, one partly behind the other. Under a pointer they fan out.
public struct AvatarStack<Data: RandomAccessCollection, Content: View>: View where Data.Element: Identifiable {
    let data: Data, content: (Data.Element) -> Content
    @State private var isOpen = false
    public init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) { self.data = data; self.content = content }
    public var body: some View {
        HStack(spacing: isOpen ? 6 : -12) { ForEach(data) { e in content(e).animation(.spring(duration: 0.35, bounce: 0.2)) } }
            .onHover { isOpen = $0 }.group("\(data.count) people")
    }
}

// MARK: - Looking for something

/// A field to look for something in. What is found should be there while the person still writes.
public struct SearchField: View {
    let title: String
    @Binding var text: String
    public init(_ title: String = "Search", text: Binding<String>) { self.title = title; _text = text }
    public var body: some View {
        HStack(spacing: 7) {
            Image(.search).symbolStyle(.symbol(15))
            TextField(title, text: $text).plain().autocorrectionDisabled()
            if !text.isEmpty {
                Button("Clear", symbol: .cross) { text = "" }.titles(false).buttonStyle(.borderless).transition(.scale(0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 10).frame(minHeight: 32).glass(.hollow, radius: .control)
    }
}

/// A field for several short things, such as tags or people. Each becomes a piece of its own when it is written.
public struct TokenField: View {
    let title: String
    @Binding var tokens: [String]
    @State private var text = ""
    public init(_ title: String, tokens: Binding<[String]>) { self.title = title; _tokens = tokens }
    public var body: some View {
        Flow(spacing: 6) {
            ForEach(tokens, id: { $0 }) { t in
                HStack(spacing: 2) {
                    Text(t).font(TextLook(12, Typeface(weight: 500)))
                    Button("Remove \(t)", symbol: .cross) { tokens.removeAll { $0 == t } }.titles(false).buttonStyle(.bare).symbolStyle(.symbol(11).bold)
                }
                .padding(.leading, 9).padding(.trailing, 5).padding(.vertical, 3)
                .glass(radius: .control).animation(.quick).transition(.scale(0.7).combined(with: .opacity))
            }
            TextField(title, text: $text).plain()
                .onSubmit {
                    let new = text
                    text = ""
                    if !new.isEmpty, !tokens.contains(new) { tokens.append(new) }
                }
                .onDeleteBackward { _ = tokens.popLast() }
                .autocorrectionDisabled().frame(width: 120, height: 24)
        }
        .padding(7).frame(maxWidth: .infinity, alignment: .leading).glass(.hollow, radius: .card)
    }
}

/// Where something is: each part leads to what it is the name of.
public struct PathControl: View {
    let parts: [String], open: (Int) -> Void
    public init(_ parts: [String], open: @escaping (Int) -> Void) { self.parts = parts; self.open = open }
    public var body: some View {
        HStack(spacing: 2) {
            ForEach(parts.indices) { i in
                HStack(spacing: 2) {
                    if i > 0 { Image(.chevronForward).symbolStyle(.symbol(10).bold) }
                    if i == parts.count - 1 { Text(parts[i]).fontWeight(600).padding(.horizontal, 6) } else { Button(parts[i]) { open(i) }.buttonStyle(.borderless) }
                }
            }
        }
    }
}

// MARK: - Tables

/// A column of a ``Table``.
public struct TableColumn<Row> {
    let title: String, width: Float, isNumber: Bool, text: (Row) -> String, isBefore: ((Row, Row) -> Bool)?, isAlphabetical: Bool
    /// - Parameters:
    ///   - isNumber: Numbers stand at the end of their column, with digits of the same width.
    ///   - isBefore: How to put rows in order by this column. Without it, its title can't be pressed.
    public init(_ title: String, width: Float = 140, isNumber: Bool = false, isBefore: ((Row, Row) -> Bool)? = nil, text: @escaping (Row) -> String) {
        self.title = title; self.width = width; self.isNumber = isNumber; self.isBefore = isBefore; self.text = text; isAlphabetical = false
    }
    /// A column that can put rows in the order of its texts, as the language of the interface has it.
    /// - Parameter isAlphabetical: Numbers in the texts count by what they are worth.
    public init(_ title: String, width: Float = 140, isAlphabetical: Bool, text: @escaping (Row) -> String) {
        self.title = title; self.width = width; isNumber = false; isBefore = nil; self.text = text; self.isAlphabetical = isAlphabetical
    }
    var isSortable: Bool { isAlphabetical || isBefore != nil }
}
/// Rows with several texts each. A press on a title puts them in order by it, and the lines between titles can be moved.
public struct Table<Row: Identifiable>: View {
    let name: String, rows: [Row], columns: [TableColumn<Row>]
    private let one: Binding<Row.ID?>?, many: Binding<Set<Row.ID>>?, open: ((Row) -> Void)?
    @State private var order: Order?
    @State private var widths: [Float] = []
    /// How wide a column was when its edge was taken.
    @State private var before: Float = 0
    @Environment({ $0.theme }) private var theme
    @Environment({ $0.locale }) private var locale
    private struct Order: Hashable { var column: Int, isDown: Bool }
    /// - Parameter onOpen: What a double click on a row does, and the enter key.
    public init(_ name: String, rows: [Row], selection: Binding<Row.ID?>, columns: [TableColumn<Row>], onOpen: ((Row) -> Void)? = nil) {
        self.name = name; self.rows = rows; one = selection; many = nil; self.columns = columns; open = onOpen
    }
    public init(_ name: String, rows: [Row], selection: Binding<Set<Row.ID>>, columns: [TableColumn<Row>], onOpen: ((Row) -> Void)? = nil) {
        self.name = name; self.rows = rows; one = nil; many = selection; self.columns = columns; open = onOpen
    }
    private func width(_ i: Int) -> Float { widths.indices.contains(i) ? widths[i] : columns[i].width }
    private func resize(_ i: Int, _ d: Drag) {
        if d.phase == .began { before = width(i) }
        if widths.isEmpty { widths = columns.map(\.width) }
        widths[i] = max(before + d.dx, 40)
    }
    private var sorted: [Row] {
        guard let order else { return rows }
        let c = columns[order.column]
        if c.isAlphabetical {
            let all = Collator(locale, isNumeric: true).sorted(rows, by: c.text)
            return order.isDown ? all.reversed() : all
        }
        guard let isBefore = c.isBefore else { return rows }
        return order.isDown ? rows.sorted { isBefore($1, $0) } : rows.sorted(by: isBefore)
    }
    private func head(_ i: Int) -> some View {
        HStack(spacing: 0) {
            Button(columns[i].title, action: { order = Order(column: i, isDown: order?.column == i && order?.isDown == false) }) {
                HStack(spacing: 4) {
                    if columns[i].isNumber { Spacer() }
                    Text(columns[i].title).font(TextLook.caption.bold).lineLimit(1)
                    if order?.column == i { Image(.chevronUp).symbolStyle(.symbol(10).bold).rotationEffect(turns: order?.isDown == true ? 0.5 : 0).animation(.quick) }
                    if !columns[i].isNumber { Spacer() }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bare).disabled(!columns[i].isSortable)
            theme.separator.frame(width: 1, height: 14).padding(.horizontal, 4).onDrag { resize(i, $0) }
        }
        .frame(width: width(i))
    }
    public var body: some View {
        let rows = sorted
        VStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(columns.indices) { head($0) }; Spacer() }.padding(.horizontal, 10).padding(.vertical, 6)
            Divider()
            if let one { list(rows, List(rows.indices, id: { rows[$0].id }, selection: one, name: name, rowHeight: 28) { row(rows[$0], $0) }) }
            else if let many { list(rows, List(rows.indices, id: { rows[$0].id }, selection: many, name: name, rowHeight: 28) { row(rows[$0], $0) }) }
        }
    }
    private func list(_ rows: [Row], _ l: List<Range<Int>, Row.ID, some View>) -> some View {
        var l = l.named { i in columns.first?.text(rows[i]) ?? "" }
        if let open { l = l.onOpen { open(rows[$0]) } }
        return l.listRowInsets(4, 1)
    }
    private func row(_ row: Row, _ i: Int) -> some View {
        let isChosen = one?.wrappedValue == row.id || many?.wrappedValue.contains(row.id) == true
        return HStack(spacing: 0) {
            ForEach(columns.indices) { c in
                Text(columns[c].text(row)).cell(isNumber: columns[c].isNumber).padding(.trailing, 9).frame(width: width(c), alignment: columns[c].isNumber ? .trailing : .leading)
            }
            Spacer()
        }
        // Every other row is a little darker, so that the eye stays in one.
        .padding(.horizontal, 6).padding(.vertical, 5).background(i % 2 == 1 && !isChosen ? theme.text.opacity(0.045) : .clear, radius: .control)
    }
}
extension Text { fileprivate func cell(isNumber: Bool) -> Text { isNumber ? lineLimit(1).monospacedDigit() : lineLimit(1) } }

// MARK: - Two sides

/// Two views, and a line between them that can be moved.
public struct SplitView<First: View, Second: View>: View {
    let first: First, second: Second, range: ClosedRange<Float>
    @State private var width: Float
    @State private var before: Float = 0
    @Environment({ $0.isMirrored }) private var isMirrored
    @Environment({ $0.theme }) private var theme
    /// - Parameters:
    ///   - width: How wide the first one is at first.
    ///   - range: How narrow and how wide it can be made.
    public init(width: Float = 260, in range: ClosedRange<Float> = 160...480, @ViewBuilder first: () -> First, @ViewBuilder second: () -> Second) {
        self.first = first(); self.second = second(); self.range = range; _width = State(wrappedValue: width)
    }
    public var body: some View {
        HStack(alignment: .top, spacing: 0) {
            first.frame(width: width).frame(maxHeight: .infinity, alignment: .top)
            // The line is thin. What can be taken isn't.
            theme.separator.frame(width: 1).frame(maxHeight: .infinity).padding(.horizontal, 4).onDrag { d in
                if d.phase == .began { before = width }
                width = min(max(before + (isMirrored ? -d.dx : d.dx), range.lowerBound), range.upperBound)
            }
            .accessibilityLabel("Divider")
            second.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
