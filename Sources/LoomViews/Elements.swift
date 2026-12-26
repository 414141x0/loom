// LoomViews/Elements.swift
// The views that others are made of.

public import Loom
import LoomFlow
import LoomLayout

public enum HorizontalAlignment: Sendable { case leading, center, trailing }
public enum VerticalAlignment: Sendable { case top, center, bottom, firstTextBaseline }
public struct Alignment: Equatable, Sendable {
    var x: LoomLayout.Alignment, y: LoomLayout.Alignment
    public static let center = Alignment(x: .center, y: .center), leading = Alignment(x: .start, y: .center), trailing = Alignment(x: .end, y: .center)
    public static let top = Alignment(x: .center, y: .start), bottom = Alignment(x: .center, y: .end)
    public static let topLeading = Alignment(x: .start, y: .start), topTrailing = Alignment(x: .end, y: .start)
    public static let bottomLeading = Alignment(x: .start, y: .end), bottomTrailing = Alignment(x: .end, y: .end)
}

// MARK: - Texts

public struct Text: Primitive {
    let string: String
    private var look: TextLook?, weight: UInt16?, isItalic = false, color: Color?, isSecondary = false, lines: Int?
    public init(_ string: some StringProtocol) { self.string = String(string) }

    private func with(_ change: (inout Text) -> Void) -> Text { var t = self; change(&t); return t }
    public func font(_ look: TextLook) -> Text { with { $0.look = look } }
    public func fontWeight(_ weight: Int) -> Text { with { $0.weight = UInt16(clamping: weight) } }
    public func bold() -> Text { fontWeight(700) }
    public func italic() -> Text { with { $0.isItalic = true } }
    public func foregroundStyle(_ color: Color) -> Text { with { $0.color = color } }
    /// As faint as it may be to be read everywhere.
    public func secondary() -> Text { with { $0.isSecondary = true } }
    public func lineLimit(_ n: Int?) -> Text { with { $0.lines = n ?? 0 } }

    public static func _make(_ view: Text, _ box: Box, _ ui: inout UI) {
        let around = Scope.around.look
        var l = view.look ?? around.text
        l.color = view.color ?? around.color
        if let w = view.weight { l.face.weight = w }
        if view.isItalic { l.face.isItalic = true }
        if view.isSecondary { l.isSecondary = true }
        if let n = view.lines { l.lines = n }
        ui.text(view.string, l, box.style, line: 1, column: 2)
    }
}

// MARK: - Arranging

/// Makes something that arranges views.
private func arrange<V: View>(_ a: Arrangement, _ views: V, _ box: Box, _ ui: inout UI, role: Role = .none, _ name: String = "", _ change: (inout Style) -> Void) {
    var s = box.holder
    s.box.arrangement = a
    change(&s)
    ui.container(role, s, name, 1, 3) { V._make(views, Box(), &$0) }
}

public struct VStack<Content: View>: Primitive {
    let alignment: HorizontalAlignment, spacing: Float, content: Content
    public init(alignment: HorizontalAlignment = .center, spacing: Float = 8, @ViewBuilder content: () -> Content) { self.alignment = alignment; self.spacing = spacing; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        arrange(.column, view.content, box, &ui) { $0.box.gap = view.spacing; $0.box.align = switch view.alignment { case .leading: .start; case .center: .center; case .trailing: .end } }
    }
}
public struct HStack<Content: View>: Primitive {
    let alignment: VerticalAlignment, spacing: Float, content: Content
    public init(alignment: VerticalAlignment = .center, spacing: Float = 8, @ViewBuilder content: () -> Content) { self.alignment = alignment; self.spacing = spacing; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        arrange(.row, view.content, box, &ui) { $0.box.gap = view.spacing; $0.box.align = switch view.alignment { case .top: .start; case .center: .center; case .bottom: .end; case .firstTextBaseline: .baseline } }
    }
}
/// One over the other. Glass that isn't the lowest frosts what is behind it.
public struct ZStack<Content: View>: Primitive {
    let alignment: Alignment, content: Content
    public init(alignment: Alignment = .center, @ViewBuilder content: () -> Content) { self.alignment = alignment; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { arrange(.stack, view.content, box, &ui) { $0.box.justify = view.alignment.x; $0.box.align = view.alignment.y } }
}
/// In columns of the same width, as many as there is room for.
public struct Grid<Content: View>: Primitive {
    let width: Float, spacing: Float, content: Content
    public init(columnWidth: Float, spacing: Float = 8, @ViewBuilder content: () -> Content) { width = columnWidth; self.spacing = spacing; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        arrange(.grid, view.content, box, &ui) { $0.box.columnWidth = view.width; $0.box.gap = view.spacing; $0.box.lineGap = view.spacing; $0.box.width = .fill; $0.box.align = .stretch }
    }
}
/// Along the line of reading, in as many lines as it takes.
public struct Flow<Content: View>: Primitive {
    let spacing: Float, content: Content
    public init(spacing: Float = 8, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { arrange(.flow, view.content, box, &ui) { $0.box.gap = view.spacing; $0.box.lineGap = view.spacing } }
}

/// Glass in it is of one liquid: where two pieces come nearer than `spacing`, they run together, and their colours mix as paint does.
public struct GlassGroup<Content: View>: Primitive {
    let spacing: Float, content: Content
    public init(spacing: Float = 10, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { apart(box, &ui) { ui in arrange(.column, view.content, Box(), &ui) { $0 = $0.merges(view.spacing); $0.isWrapper = false } } }
}

/// Views that are taken as one. Modifiers go to each of them.
public struct Group<Content: View>: Primitive {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { Content._make(view.content, box, &ui) }
}
/// Things that belong together, on a sheet of glass and under a name.
public struct Section<Content: View>: Primitive {
    let title: String, content: Content
    public init(_ title: String = "", @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        apart(box, &ui) { ui in
            ui.container(.group, Style.width(.fill).gap(6).align(.stretch), view.title, 1, 4) { ui in
                if !view.title.isEmpty { ui.text(view.title, TextLook.caption.secondary.bold, .padding(12, 0), line: 1, column: 5) }
                ui.container(.none, Style.padding(14).gap(10).radius(18).glass().align(.stretch), "", 1, 6) { Content._make(view.content, Box(), &$0) }
            }
        }
    }
}

public struct Spacer: Primitive {
    let least: Float
    public init(minLength: Float = 0) { least = minLength }
    public static func _make(_ view: Spacer, _ box: Box, _ ui: inout UI) {
        var s = Style.plain
        if ui.arrangement != .column { s = s.width(.fill).minimum(width: view.least) }
        if ui.arrangement != .row { s = s.height(.fill).minimum(height: view.least) }
        ui.column(s, line: 1, column: 7) { _ in }
    }
}
public struct Divider: Primitive {
    public init() {}
    public static func _make(_ view: Divider, _ box: Box, _ ui: inout UI) { let isRow = ui.arrangement == .row; apart(box, &ui) { $0.divider(isVertical: isRow, line: 1, column: 8) } }
}
extension Color: Primitive {
    public static func _make(_ view: Color, _ box: Box, _ ui: inout UI) { apart(box, &ui) { $0.column(Style.fills().fill(view), line: 1, column: 9) { _ in } } }
}

// MARK: - Many

/// A view for each thing. `id` tells them apart, so that they stay the same when the order changes.
public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content: View>: Primitive {
    let data: Data, id: KeyPath<Data.Element, ID>, content: (Data.Element) -> Content
    public init(_ data: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder content: @escaping (Data.Element) -> Content) { self.data = data; self.id = id; self.content = content }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        for e in view.data { ui.with(id: e[keyPath: view.id]) { ui in let v = Scope.reading(&ui) { view.content(e) }; Content._make(v, box, &ui) } }
    }
}
extension ForEach where Data.Element: Identifiable, ID == Data.Element.ID {
    public init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) { self.init(data, id: \.id, content: content) }
}
extension ForEach where Data == Range<Int>, ID == Int {
    public init(_ data: Range<Int>, @ViewBuilder content: @escaping (Int) -> Content) { self.init(data, id: \.self, content: content) }
}

public struct ScrollView<Content: View>: Primitive {
    let name: String, content: Content
    public init(_ name: String = "", @ViewBuilder content: () -> Content) { self.name = name; self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        apart(box, &ui) { ui in
            arrange(.column, view.content, Box(), &ui, role: .scroll, view.name) {
                $0.box.width = .fill; $0.box.height = .fill; $0.box.scrolls = .vertical; $0.isWrapper = false
                // Room for what floats over the end.
                $0.box.padding.bottom = Scope.around.look.room
            }
        }
    }
}

/// A row for each thing, of which those in sight exist. A million are as quick as ten.
public struct List<Data: RandomAccessCollection, ID: Hashable, Row: View>: Primitive {
    let data: Data, id: KeyPath<Data.Element, ID>, rowHeight: Float, name: String, row: (Data.Element) -> Row
    /// - Parameter rowHeight: About how high a row is. It doesn't have to be right.
    public init(_ data: Data, id: KeyPath<Data.Element, ID>, name: String = "", rowHeight: Float = 36, @ViewBuilder row: @escaping (Data.Element) -> Row) {
        self.data = data; self.id = id; self.name = name; self.rowHeight = rowHeight; self.row = row
    }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        let around = Scope.around, data = view.data
        func element(_ i: Int) -> Data.Element { data[data.index(data.startIndex, offsetBy: i)] }
        apart(box, &ui) { ui in
            ui.list(view.name, count: data.count, rowHeight: view.rowHeight, id: { element($0)[keyPath: view.id] }, Style.fills().padding(Edges(bottom: around.look.room)), line: 1, column: 10) { ui, i in
                Scope.within(around) {
                    let v = Scope.reading(&ui) { view.row(element(i)) }
                    ui.container(.none, Style.width(.fill).padding(14, 6), "", 1, 11) { Row._make(v, Box(), &$0) }
                }
            }
        }
    }
}
extension List where Data.Element: Identifiable, ID == Data.Element.ID {
    public init(_ data: Data, name: String = "", rowHeight: Float = 36, @ViewBuilder row: @escaping (Data.Element) -> Row) { self.init(data, id: \.id, name: name, rowHeight: rowHeight, row: row) }
}

// MARK: - Controls

public struct Button<Label: View>: Primitive {
    public enum Role: Sendable {
        /// What it does can't be taken back. Agents have to confirm it.
        case destructive
    }
    let title: String, role: Role?, label: Label?, action: () -> Void
    public init(role: Role? = nil, action: @escaping () -> Void, @ViewBuilder label: () -> Label) { title = ""; self.role = role; self.label = label(); self.action = action }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        let around = Scope.around, isGrave = view.role == .destructive, act: (inout Edit) -> Void = { e in Scope.act(&e) { around.done?(); view.action() } }
        apart(box, &ui) { ui in
            guard let label = view.label else { return ui.button(view.title, around.look.button, isGrave: isGrave, key: around.key, line: 1, column: 12, action: act) }
            ui.pressable("", ui.look(of: around.look.button, isGrave: isGrave), isGrave: isGrave, key: around.key, line: 1, column: 12, { Label._make(label, Box(), &$0) }, action: act)
        }
    }
}
extension Button where Label == EmptyView {
    public init(_ title: String, role: Role? = nil, action: @escaping () -> Void) { self.title = title; self.role = role; label = nil; self.action = action }
}

public struct Toggle: Primitive {
    let title: String, isOn: Binding<Bool>
    public init(_ title: String, isOn: Binding<Bool>) { self.title = title; self.isOn = isOn }
    public static func _make(_ view: Toggle, _ box: Box, _ ui: inout UI) {
        let b = view.isOn
        apart(box, &ui) { ui in
            let v = Scope.reading(&ui) { b.wrappedValue }
            ui.toggle(view.title, v, line: 1, column: 13, flip: { Scope.act(&$0) { b.wrappedValue.toggle() } }) { v, e in Scope.act(&e) { b.wrappedValue = v } }
        }
    }
}
public struct Slider<Value: BinaryFloatingPoint>: Primitive {
    let title: String, value: Binding<Value>, range: ClosedRange<Value>
    public init(_ title: String = "", value: Binding<Value>, in range: ClosedRange<Value> = 0...1) { self.title = title; self.value = value; self.range = range }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        let b = view.value
        apart(box, &ui) { ui in
            let v = Scope.reading(&ui) { b.wrappedValue }
            ui.slider(view.title, Float(v), in: Float(view.range.lowerBound)...Float(view.range.upperBound), line: 1, column: 14) { v, e in Scope.act(&e) { b.wrappedValue = Value(v) } }
        }
    }
}
public struct TextField: Primitive {
    let title: String, text: Binding<String>, isMultiline: Bool
    /// - Parameter title: What it is for. It is shown while the field is empty.
    public init(_ title: String, text: Binding<String>, isMultiline: Bool = false) { self.title = title; self.text = text; self.isMultiline = isMultiline }
    public static func _make(_ view: TextField, _ box: Box, _ ui: inout UI) {
        let b = view.text, look = Scope.around.look.text
        apart(box, &ui) { ui in
            let s = Scope.reading(&ui) { b.wrappedValue }
            ui.field(view.title, s, placeholder: view.title, look, isMultiline: view.isMultiline, line: 1, column: 15) { s, e in Scope.act(&e) { b.wrappedValue = s } }
        }
    }
}
public struct ProgressView: Primitive {
    let title: String, value: Double
    public init(_ title: String = "", value: Double, total: Double = 1) { self.title = title; self.value = value / max(total, .leastNormalMagnitude) }
    public static func _make(_ view: ProgressView, _ box: Box, _ ui: inout UI) { apart(box, &ui) { $0.progress(view.title, Float(view.value), line: 1, column: 16) } }
}

/// One of a few, all of which can be seen.
public struct Picker<Value: Hashable>: View {
    let title: String, options: [Value], name: (Value) -> String
    @Binding var selection: Value
    public init(_ title: String, selection: Binding<Value>, options: [Value], name: @escaping (Value) -> String = { "\($0)" }) { self.title = title; _selection = selection; self.options = options; self.name = name }
    public var body: some View {
        HStack(spacing: 2) { ForEach(options, id: \.self) { o in Choice(name: name(o), isOn: o == selection) { selection = o } } }.padding(3).glass(.hollow, radius: 14).accessibilityLabel(title)
    }
}
/// Something to choose. Only what is chosen is glass.
struct Choice: Primitive {
    let name: String, isOn: Bool, action: () -> Void
    static func _make(_ view: Choice, _ box: Box, _ ui: inout UI) {
        let t = ui.theme, s = Style.padding(10, 5).radius(12)
        ui.pressable("", view.isOn ? s.glass(.tinted(t.accent)) : s.hover(t.hover).pressed(t.press), isSelected: view.isOn, line: 1, column: 17, { $0.text(view.name, TextLook.body.lines(1), line: 1, column: 1) }, action: { Scope.act(&$0, view.action) })
    }
}
public struct Stepper<Value: Strideable & Comparable>: View {
    let title: String, range: ClosedRange<Value>, step: Value.Stride
    @Binding var value: Value
    public init(_ title: String, value: Binding<Value>, in range: ClosedRange<Value>, step: Value.Stride = 1) { self.title = title; _value = value; self.range = range; self.step = step }
    public var body: some View {
        HStack {
            Text(title)
            Spacer()
            // They touch, so they are one drop.
            GlassGroup(spacing: 8) {
                HStack(spacing: 0) {
                    Button("−") { value = max(value.advanced(by: -step), range.lowerBound) }.disabled(value <= range.lowerBound)
                    Button("+") { value = min(value.advanced(by: step), range.upperBound) }.disabled(value >= range.upperBound)
                }
            }
        }
        .accessibilityLabel(title)
    }
}
