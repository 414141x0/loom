// LoomViews/Controls.swift
// Texts, and what can be used.

public import Loom
public import LocaleKit
import LoomFoundation
import LoomFlow
import LoomLayout
public import VectorSymbols
import SIMDKit

/// A text, in any language and script. It takes as many lines as it needs.
public struct Text: Primitive {
    private(set) var string: String
    private var rich: RichText?
    private var says: ((Locale) -> String)?, joined: ((Locale) -> RichText)?
    private var look: TextLook?, weight: UInt16?, isItalic = false, color: Color?, isSecondary = false, lines: Int?, isTabular = false, rolls = false
    public init(_ string: some StringProtocol) { self.string = String(string) }
    /// With parts that look different or lead somewhere. What they lead to, ``View/onOpenLink(_:)`` gets, or else the system.
    public init(_ text: RichText) { string = text.string; rich = text }

    /// What the language of the interface makes of a value, whichever that is when it is shown.
    private init(_ says: @escaping (Locale) -> String) { string = ""; self.says = says }
    /// A number, in the language of the interface.
    ///
    ///     Text(1234.5, format: .currency("EUR"))        // €1,234.50, or 1.234,50 €
    public init(_ number: Double, format: NumberStyle = .decimal) { self.init { $0.text(number, format) } }
    public init(_ number: Int, format: NumberStyle = .decimal) { self.init { $0.text(number, format) } }
    /// A day.
    ///
    ///     Text(day, format: .dateTime.weekday(.wide).day().month())
    public init(_ day: Day, format: DateStyle = .medium) { self.init { $0.text(day, format) } }
    /// A day and a time.
    public init(_ moment: Moment, format: DateStyle = .medium.time(.short)) { self.init { $0.text(moment, format) } }
    /// From one day to another.
    public init(_ days: ClosedRange<Day>, format: DateStyle = .medium) { self.init { $0.text(days.lowerBound, to: days.upperBound, format) } }
    /// How near something is: "yesterday", "in 3 weeks".
    public init(_ moment: Moment, relativeTo now: Moment) { self.init { $0.text(moment, relativeTo: now) } }
    /// "A, B, and C"
    public init(list: [String], _ kind: Locale.ListKind = .and) { self.init { $0.text(list, kind) } }

    /// One text after the other, in the same paragraph. The size and font are those of the first.
    ///
    ///     Text("It is ") + Text("not").italic() + Text(" what you think.")
    public static func + (a: Text, b: Text) -> Text {
        var t = a
        if a.isLate || b.isLate { t.says = nil; t.joined = { a.asRich($0) + b.asRich($0) } } else { t.rich = a.asRich(nil) + b.asRich(nil) }
        t.weight = nil; t.isItalic = false; t.color = nil
        return t.with { $0.string = $0.rich?.string ?? "" }
    }
    /// Whether what it says depends on the language.
    private var isLate: Bool { says != nil || joined != nil }
    private func asRich(_ l: Locale?) -> RichText {
        if let rich { return rich }
        if let joined, let l { return joined(l) }
        var traits: RichText.Traits = []
        if (weight ?? 0) >= 600 { traits.insert(.bold) }
        if isItalic { traits.insert(.italic) }
        return RichText(l.flatMap { says?($0) } ?? string, traits, color: color)
    }

    private func with(_ change: (inout Text) -> Void) -> Text { var t = self; change(&t); return t }
    public func font(_ look: TextLook) -> Text { with { $0.look = look } }
    /// With digits that are all as wide as each other, for numbers that change or stand below each other.
    public func monospacedDigit() -> Text { with { $0.isTabular = true } }
    /// Lets letters come and go one by one when the text changes, as the wheels of a counter do.
    public func rolling() -> Text { with { $0.rolls = true } }
    /// From 100, which is thin, to 900. 400 is as usual.
    public func fontWeight(_ weight: Int) -> Text { with { $0.weight = UInt16(clamping: weight) } }
    public func bold() -> Text { fontWeight(700) }
    public func italic() -> Text { with { $0.isItalic = true } }
    public func foregroundStyle(_ color: Color) -> Text { with { $0.color = color } }
    /// As faint as it may be to be read everywhere.
    public func secondary() -> Text { with { $0.isSecondary = true } }
    /// What doesn't fit into this many lines is left out. `nil` is no limit.
    public func lineLimit(_ n: Int?) -> Text { with { $0.lines = n ?? 0 } }

    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around.look
        var l = look ?? around.text
        l.color = color ?? look?.color ?? around.color
        if let weight { l.face.weight = weight }
        if isItalic { l.face.isItalic = true }
        if isSecondary { l.isSecondary = true }
        if let lines { l.lines = lines }
        if isTabular { l.isTabular = true }
        let rich = rich ?? joined?(ui.locale), string = says?(ui.locale) ?? string
        if let rich { ui.text(rich, l, box.style, open: Scope.around.openLink.map { Scope.action($0) }) } else if rolls { ui.rolling(string, l, box.style) } else { ui.text(string, l, box.style) }
    }
}

/// Words that lead somewhere.
///
///     Link("Terms of use", destination: "https://example.com/terms")
public struct Link: View {
    let title: String, destination: String
    public init(_ title: String, destination: String) { self.title = title; self.destination = destination }
    public var body: some View { Text(RichText(title, link: destination)) }
}

/// Does something when it is pressed.
/// 
///     Button("Delete", role: .destructive) { notes.remove(at: i) }
public struct Button<Label: View>: Primitive {
    /// What kind of thing it does.
    public enum Role: Sendable {
        /// What it does can't be taken back. Agents have to confirm it.
        case destructive
    }
    private let title: String, symbol: Symbol?, role: Role?, label: Label?, action: () -> Void
    /// - Parameter title: What it is called, for those who can't see `label`. Without it, the texts in it say so.
    public init(_ title: String = "", role: Role? = nil, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.title = title; symbol = nil; self.role = role; self.label = label(); self.action = action
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around, isGrave = role == .destructive, act = Scope.action { around.done?(); action() }
        ui.apart(box) { ui in
            guard let label else { return ui.button(title, symbol: symbol, around.look.button, isGrave: isGrave, fills: around.isInMenu, showsTitle: around.look.showsTitles, key: around.key, action: act) }
            ui.pressable(title, ui.look(of: around.look.button, isGrave: isGrave), isGrave: isGrave, key: around.key, { label.make(in: &$0) }, action: act)
        }
    }
}
extension Button where Label == EmptyView {
    /// - Parameter symbol: Stands before the title. With an empty title, it stands alone, and those who can't see it hear its name.
    public init(_ title: String, symbol: Symbol? = nil, role: Role? = nil, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.role = role; label = nil; self.action = action
    }
}

/// Something that is on or off.
public struct Toggle: Primitive {
    let title: String
    @Binding var isOn: Bool
    public init(_ title: String, isOn: Binding<Bool>) { self.title = title; _isOn = isOn }
    public func _make(_ box: Box, _ ui: inout UI) {
        let now = Scope.reading(&ui) { isOn }
        ui.apart(box) { $0.toggle(title, now, flip: Scope.action { isOn.toggle() }, set: Scope.action { isOn = $0 }) }
    }
}
/// A number in a range, to be moved.
public struct Slider<Value: BinaryFloatingPoint>: Primitive {
    let title: String, range: ClosedRange<Value>
    @Binding var value: Value
    public init(_ title: String = "", value: Binding<Value>, in range: ClosedRange<Value> = 0...1) {
        self.title = title; _value = value; self.range = range
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let now = Float(Scope.reading(&ui) { value })
        ui.apart(box) { $0.slider(title, now, in: Float(range.lowerBound)...Float(range.upperBound), set: Scope.action { value = Value($0) }) }
    }
}
/// A text that can be written.
public struct TextField: Primitive {
    let title: String, isMultiline: Bool
    @Binding var text: String
    fileprivate var isSecret = false
    private var isPlain = false, submit: (() -> Void)?, back: (() -> Void)?
    /// - Parameter title: What it is for. It is shown while the field is empty.
    public init(_ title: String, text: Binding<String>, isMultiline: Bool = false) {
        self.title = title; _text = text; self.isMultiline = isMultiline
    }
    /// Without a hollow of its own, in something that has one.
    public func plain() -> TextField { var f = self; f.isPlain = true; return f }
    /// Does something with the text when the key for a new line is pressed.
    public func onSubmit(_ action: @escaping () -> Void) -> TextField { var f = self; f.submit = action; return f }
    /// Does something when there is nothing left to delete, and somebody deletes.
    public func onDeleteBackward(_ action: @escaping () -> Void) -> TextField { var f = self; f.back = action; return f }
    public func _make(_ box: Box, _ ui: inout UI) {
        let now = Scope.reading(&ui) { text }, look = Scope.around.look.text
        var traits = Scope.around.look.traits
        if isSecret { traits.isSecret = true; if traits.content == .text { traits.content = .password } }
        let plain = Style.width(.fill).minimum(width: 40, height: look.size * 1.3).clipped()
        ui.apart(box) {
            $0.field(
                title, now, placeholder: title, look, isMultiline: isMultiline, traits: traits, isPlain ? plain : nil, submit: submit.map { Scope.action($0) }, back: back.map { Scope.action($0) },
                set: Scope.action { text = $0 })
        }
    }
}
/// A text that nobody sees while it is written, such as a password. It isn't in an outline either, and can't be copied.
public struct SecureField: View {
    private var field: TextField
    /// - Parameter title: What it is for. It is shown while the field is empty.
    public init(_ title: String, text: Binding<String>) { field = TextField(title, text: text); field.isSecret = true }
    /// Does something with the text when the key for a new line is pressed.
    public func onSubmit(_ action: @escaping () -> Void) -> SecureField { var f = self; f.field = field.onSubmit(action); return f }
    public var body: some View { field }
}
/// How much of something is done, or, without a value, that something is being done.
public struct ProgressView: Primitive {
    let title: String, value: Double?
    public init(_ title: String = "") { self.title = title; value = nil }
    public init(_ title: String = "", value: Double, total: Double = 1) {
        self.title = title; self.value = value / max(total, .leastNormalMagnitude)
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let look = Scope.around.look
        ui.apart(box) { ui in
            if let value { ui.progress(title, Float(value)) }
            else { ui.symbol(.spinner, look.symbol.effect(.spin).color(look.symbol.ink ?? look.color), label: title.isEmpty ? "Working" : title) }
        }
    }
}

/// One of a few, all of which can be seen. What is chosen lies on a piece of glass that glides from one to the other.
public struct Picker<Value: Hashable>: View {
    let title: String, options: [Value], name: (Value) -> String
    @Binding var selection: Value
    public init(_ title: String, selection: Binding<Value>, options: [Value], name: @escaping (Value) -> String) {
        self.title = title; _selection = selection; self.options = options; self.name = name
    }
    public var body: some View {
        Choices(options.map { Choices.Option(name: name($0)) }, selected: options.firstIndex(of: selection), padding: 3, radius: 10, glass: .hollow) { selection = options[$0] }
            .group(title)
    }
}
extension Picker where Value: CustomStringConvertible {
    public init(_ title: String, selection: Binding<Value>, options: [Value]) {
        self.init(title, selection: selection, options: options) { $0.description }
    }
}
/// Things to choose from, all as wide as the widest.
struct Choices: Primitive {
    struct Option { var name: String, symbol: Symbol? = nil, badge = 0 }
    let options: [Option], selected: Int?, padding: Float, radius: Float, isTall: Bool, glass: Glass, choose: (Int) -> Void
    init(_ options: [Option], selected: Int?, padding: Float, radius: Float, isTall: Bool = false, glass: Glass, choose: @escaping (Int) -> Void) {
        self.options = options; self.selected = selected; self.padding = padding; self.radius = radius; self.isTall = isTall; self.glass = glass; self.choose = choose
    }
    func _make(_ box: Box, _ ui: inout UI) {
        ui.apart(box) { ui in
            ui.container((radius > 0 ? Style.radius(radius) : Style.width(.fill).bleeds()).padding(padding).glass(glass).arranged(.stack, justify: .start, align: .center)) { ui in
                if let selected, !isTall {
                    var under = Style.fills().arranged(.row, align: .stretch)
                    under.box.isExtra = true
                    ui.container(under) { ui in
                        if selected > 0 { ui.with(id: 1) { $0.container(.width(.fill(Float(selected)))) { _ in } } }
                        ui.container(Style.fills().radius(.concentric).glass(.tinted(ui.theme.accent)).moves(.spring(duration: 0.32, bounce: 0.12))) { _ in }
                        if selected < options.count - 1 { ui.with(id: 2) { $0.container(.width(.fill(Float(options.count - 1 - selected)))) { _ in } } }
                    }
                }
                ui.container(Style.width(.fill).even().arranged(.row, align: .center)) { ui in
                    for (i, o) in options.enumerated() { ui.with(id: i) { ui in option(o, isOn: i == selected, i, &ui) } }
                }
            }
        }
    }
    private func option(_ o: Option, isOn: Bool, _ i: Int, _ ui: inout UI) {
        let t = ui.theme
        var s = Style.width(.fill).padding(isTall ? 14 : 12, isTall ? 6 : 5).gap(isTall ? 2 : 6).radius(radius > 0 ? .concentric : .card - padding).arranged(isTall ? .column : .row, justify: .center, align: .center)
        if !isOn { s = s.hover(t.hover).pressed(t.press) }
        ui.pressable(o.name, s, isSelected: isOn, { ui in
            // On the accent, ink is light whatever the hour is. In a bar at the bottom, the ink itself is the accent, so that the bar stays quiet.
            let ink = isOn ? isTall ? t.accentText : Color.white : isTall ? t.secondary : nil
            if let symbol = o.symbol {
                ui.stack { ui in
                    ui.symbol(symbol, SymbolLook.symbol(isTall ? 22 : 16).color(ink).weight(isOn ? 650 : 500).reaction(.bounce, on: isOn))
                    if isTall, o.badge > 0 {
                        // Beside the symbol, where it takes no room from the others.
                        var beside = Style.fills().shift(18, -4).arranged(.stack, justify: .center, align: .start)
                        beside.box.isExtra = true
                        ui.container(beside) { $0.badge("\(o.badge)") }
                    }
                }
            }
            ui.text(o.name, isTall ? TextLook.caption.bold.lines(1).color(ink) : TextLook(13, Typeface(weight: 500)).lines(1).color(ink))
            if o.badge > 0, !isTall || o.symbol == nil { ui.badge("\(o.badge)") }
        }, action: Scope.action { choose(i) })
    }
}

/// A number that goes up and down in steps.
public struct Stepper<Value: Strideable & Comparable>: View {
    let title: String, range: ClosedRange<Value>, step: Value.Stride
    @Binding var value: Value
    public init(_ title: String, value: Binding<Value>, in range: ClosedRange<Value>, step: Value.Stride = 1) {
        self.title = title; _value = value; self.range = range; self.step = step
    }
    public var body: some View {
        LabeledContent(title) {
            // They touch, so they are one drop.
            GlassGroup(spacing: 8) {
                HStack(spacing: 0) {
                    Button("Less", symbol: .minus) { value = max(value.advanced(by: -step), range.lowerBound) }.disabled(value <= range.lowerBound)
                    Button("More", symbol: .plus) { value = min(value.advanced(by: step), range.upperBound) }.disabled(value >= range.upperBound)
                }
                .around { $0.look.showsTitles = false }
            }
        }
        .group(title)
    }
}

/// Something with what it is called.
public struct LabeledContent<Content: View>: View {
    let title: String, content: Content
    public init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public var body: some View { HStack { Text(title); Spacer(minLength: 8); content } }
}
extension LabeledContent where Content == Text {
    public init(_ title: String, value: String) { self.init(title) { Text(value).secondary() } }
}

/// Something that can be opened to see more. In another one, it is a branch of an outline.
public struct DisclosureGroup<Content: View>: View {
    @State private var isOpen: Bool
    let title: String, symbol: Symbol?, content: Content
    public init(_ title: String, symbol: Symbol? = nil, isOpen: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title; self.symbol = symbol; self.content = content(); _isOpen = State(wrappedValue: isOpen)
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(title, action: { isOpen.toggle() }) {
                HStack(spacing: 6) {
                    Image(.chevronForward).symbolStyle(.symbol(11).bold).rotationEffect(turns: isOpen ? 0.25 : 0).animation(.quick)
                    if let symbol { Label(title, symbol: symbol) } else { Text(title) }
                }
            }
            .buttonStyle(.borderless)
            if isOpen { VStack(alignment: .leading, spacing: 4) { content }.padding(.leading, 18).transition(.offset(y: -8).combined(with: .opacity)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How much there is of something, as a ring around a view: what is left, what is full.
///
///     Gauge("Water", value: hours, in: 0...16) { Image(.cloud) }.tint(.cyan, .blue)
public struct Gauge<Content: View>: View {
    private let title: String, share: Double, content: Content
    private var from: Color?, to: Color?, width: Float = 5
    public init(_ title: String, value: Double, in range: ClosedRange<Double> = 0...1, @ViewBuilder label: () -> Content) {
        self.title = title; content = label()
        share = min(max((value - range.lowerBound) / max(range.upperBound - range.lowerBound, .leastNormalMagnitude), 0), 1)
    }
    /// The colour at its beginning and at its end.
    public func tint(_ from: Color, _ to: Color? = nil) -> Gauge { var g = self; g.from = from; g.to = to ?? from; return g }
    /// How thick the ring is.
    public func lineWidth(_ v: Float) -> Gauge { var g = self; g.width = v; return g }
    @Environment({ $0.theme }) private var theme

    public var body: some View {
        let from = from ?? theme.accent, to = to ?? theme.accent, rest: Color = theme.text.opacity(0.12)
        ZStack {
            Canvas(label: "\(title), \(Int((share * 100).rounded())) %") { d in
                let r = min(d.width, d.height) / 2 - width / 2, middle = SIMD2(d.width, d.height) / 2
                func at(_ v: Double) -> SIMD2<Float> { let a = Maths.sineAndCosine(v * 2 * .pi); return middle + r * SIMD2(Float(a.sine), -Float(a.cosine)) }
                d.line((0...72).map { at(Double($0) / 72) }, rest, width: width)
                // Each piece has one colour. There are enough of them for nobody to see that.
                let n = Int((share * 48).rounded(.up))
                for i in 0..<n {
                    let a = share * Double(i) / Double(n), b = share * Double(i + 1) / Double(n)
                    d.line([at(a), at((a + b) / 2), at(b)], from.blended(with: to, Float(i) / Float(max(n - 1, 1))), width: width)
                }
            }
            content.padding(width + 3)
        }
    }
}
