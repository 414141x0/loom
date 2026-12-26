// LoomViews/Controls.swift
// Texts, and what can be used.

public import Loom
import LoomFlow
import LoomLayout

/// A text, in any language and script. It takes as many lines as it needs.
public struct Text: Primitive {
    let string: String
    private var look: TextLook?, weight: UInt16?, isItalic = false, color: Color?, isSecondary = false, lines: Int?
    public init(_ string: some StringProtocol) { self.string = String(string) }

    private func with(_ change: (inout Text) -> Void) -> Text { var t = self; change(&t); return t }
    public func font(_ look: TextLook) -> Text { with { $0.look = look } }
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
        l.color = color ?? around.color
        if let weight { l.face.weight = weight }
        if isItalic { l.face.isItalic = true }
        if isSecondary { l.isSecondary = true }
        if let lines { l.lines = lines }
        ui.text(string, l, box.style)
    }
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
    private let title: String, role: Role?, label: Label?, action: () -> Void
    public init(role: Role? = nil, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        title = ""; self.role = role; self.label = label(); self.action = action
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around, isGrave = role == .destructive, act = Scope.action { around.done?(); action() }
        ui.apart(box) { ui in
            guard let label else { return ui.button(title, around.look.button, isGrave: isGrave, key: around.key, action: act) }
            ui.pressable("", ui.look(of: around.look.button, isGrave: isGrave), isGrave: isGrave, key: around.key, { label.make(in: &$0) }, action: act)
        }
    }
}
extension Button where Label == EmptyView {
    public init(_ title: String, role: Role? = nil, action: @escaping () -> Void) {
        self.title = title; self.role = role; label = nil; self.action = action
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
    /// - Parameter title: What it is for. It is shown while the field is empty.
    public init(_ title: String, text: Binding<String>, isMultiline: Bool = false) {
        self.title = title; _text = text; self.isMultiline = isMultiline
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let now = Scope.reading(&ui) { text }, look = Scope.around.look.text
        ui.apart(box) { $0.field(title, now, placeholder: title, look, isMultiline: isMultiline, set: Scope.action { text = $0 }) }
    }
}
/// How much of something is done.
public struct ProgressView: Primitive {
    let title: String, value: Double
    public init(_ title: String = "", value: Double, total: Double = 1) {
        self.title = title; self.value = value / max(total, .leastNormalMagnitude)
    }
    public func _make(_ box: Box, _ ui: inout UI) { ui.apart(box) { $0.progress(title, Float(value)) } }
}

/// One of a few, all of which can be seen.
public struct Picker<Value: Hashable>: View {
    let title: String, options: [Value], name: (Value) -> String
    @Binding var selection: Value
    public init(_ title: String, selection: Binding<Value>, options: [Value], name: @escaping (Value) -> String) {
        self.title = title; _selection = selection; self.options = options; self.name = name
    }
    public var body: some View {
        Choices(options, isOn: { $0 == selection }, name: name) { selection = $0 }.glass(.hollow, radius: 14).accessibilityLabel(title)
    }
}
extension Picker where Value: CustomStringConvertible {
    public init(_ title: String, selection: Binding<Value>, options: [Value]) {
        self.init(title, selection: selection, options: options) { $0.description }
    }
}
/// Things to choose from, in a row.
struct Choices<Value: Hashable>: View {
    let options: [Value], isOn: (Value) -> Bool, name: (Value) -> String, choose: (Value) -> Void
    var spacing: Float = 3
    init(_ options: [Value], isOn: @escaping (Value) -> Bool, name: @escaping (Value) -> String, choose: @escaping (Value) -> Void) {
        self.options = options; self.isOn = isOn; self.name = name; self.choose = choose
    }
    var body: some View {
        HStack(spacing: 2) { ForEach(options, id: { $0 }) { o in Choice(name: name(o), isOn: isOn(o)) { choose(o) } } }.padding(spacing)
    }
}
/// Only what is chosen is glass.
struct Choice: Primitive {
    let name: String, isOn: Bool, action: () -> Void
    func _make(_ box: Box, _ ui: inout UI) {
        let t = ui.theme, s = Style.padding(10, 5).radius(12)
        let style = isOn ? s.glass(.tinted(t.accent)) : s.hover(t.hover).pressed(t.press)
        ui.pressable("", style, isSelected: isOn, { $0.text(name, TextLook.body.lines(1)) }, action: Scope.action(action))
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
                    Button("−") { value = max(value.advanced(by: -step), range.lowerBound) }.disabled(value <= range.lowerBound)
                    Button("+") { value = min(value.advanced(by: step), range.upperBound) }.disabled(value >= range.upperBound)
                }
            }
        }
        .accessibilityLabel(title)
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

/// Something that can be opened to see more.
public struct DisclosureGroup<Content: View>: View {
    @State private var isOpen = false
    let title: String, content: Content
    public init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button((isOpen ? "▾ " : "▸ ") + title) { isOpen.toggle() }.buttonStyle(.borderless)
            if isOpen { content.padding(.leading, 18) }
        }
    }
}
