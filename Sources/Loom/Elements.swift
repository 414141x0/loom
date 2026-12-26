// Loom/Elements.swift
// What arranges others, and texts.

import FontLayout
public import LoomFlow
import LoomFoundation
package import LoomLayout
import LoomLight

/// Where something is that is shown over everything else.
public enum OverlayPlace: Sendable {
    /// Below what it belongs to, or above that where there is no room, and next to it, as a submenu.
    case below, beside
    /// In the middle of the window, or at one of its edges.
    case center, bottom, trailing
    /// Where the pointer was pressed, or above the finger, which would hide it.
    case pointer
}

extension UI {
    // MARK: - Arranging

    /// An element with others in it. All that arranges is made of this.
    package mutating func container(
        _ style: Style, _ role: Role = .none, _ label: String = "", line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        let n = element(role, line, column)
        apply(style, to: n)
        if role != .none { describe(n, label: label) }
        fill(n, body)
    }

    /// One after another along the line of reading.
    /// - Parameter name: Makes it a group with a name, as `group` does.
    public mutating func row(
        _ style: Style = Style(), name: String = "", line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        container(style.arranged(.row, align: .center), name.isEmpty ? .none : .group, name, line: line, column: column, body)
    }
    /// One below the other.
    public mutating func column(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(style.arranged(.column), line: line, column: column, body)
    }
    /// One over the other.
    public mutating func stack(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(style.arranged(.stack, justify: .center, align: .center), line: line, column: column, body)
    }
    /// Along the line of reading, in as many lines as it takes.
    public mutating func wrap(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(style.arranged(.flow), line: line, column: column, body)
    }
    /// In columns of the same width, as many as there is room for.
    public mutating func grid(
        columnWidth: Float, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        var s = style.arranged(.grid)
        s.box.columnWidth = columnWidth
        container(s, line: line, column: column, body)
    }
    /// In columns of the same width, each child below the one that ends first, for pictures of different heights.
    public mutating func lanes(
        columnWidth: Float, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        var s = style.arranged(.lanes)
        s.box.columnWidth = columnWidth
        container(s, line: line, column: column, body)
    }
    /// In a number of columns, each as wide as what is in it wants to be, one row after the other.
    public mutating func table(
        columns: Int, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        var s = style.arranged(.table, align: .stretch)
        s.box.columns = UInt16(clamping: columns)
        container(s, line: line, column: column, body)
    }
    /// Each at the `place` of its style.
    public mutating func canvas(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(style.arranged(.free), line: line, column: column, body)
    }
    /// Shows the first of its children that has the width it would like, or else the last. All of them are there, so that going from one
    /// to another takes nothing but a layout.
    public mutating func first(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(style.arranged(.first), line: line, column: column, body)
    }
    /// Things that belong together, under a name: what agents and VoiceOver see first, before what is in it.
    public mutating func group(
        _ name: String, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        container(style, .group, name, line: line, column: column, body)
    }
    /// A column that can be larger than the room it has.
    public mutating func scroll(
        _ name: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        var s = style.arranged(.column)
        s.box.scrolls = .vertical
        if s.box.width == .fit { s.box.width = .fill }
        if s.box.height == .fit { s.box.height = .fill }
        container(s, .scroll, name, line: line, column: column, body)
    }
    /// Children side by side, that are pushed along with a finger. It comes to rest where one of them begins.
    ///
    /// How wide they are, `.width(.part(1))` says as a part of what can be seen at once.
    /// - Parameters:
    ///   - share: How much of the width a child takes, so that it can be in the middle, with a part of the next one beside it.
    ///   - current: The child to be at. When that is another one than before, it goes there.
    ///   - stopped: Is told which child a finger has brought.
    public mutating func pages(
        _ name: String = "", _ style: Style = Style(), share: Float = 1, current: Int? = nil, line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void,
        stopped: @escaping (Int, inout Edit) -> Void = { _, _ in }
    ) {
        var s = style.arranged(.row)
        s.box.scrolls = .horizontal; s.box.snaps = true
        if s.box.width == .fit { s.box.width = .fill }
        let last = kept(line: line, column: column) { Stop() }
        container(s, .scroll, name, line: line, column: column) { ui in
            let n = ui.cursor.parent
            ui.with { $0.stop = { last.child = $0; stopped($0, &$1) } }
            var room = Style.width(.part((1 - share) / 2))
            room.box.isExtra = true
            if share < 1 { ui.container(room) { _ in } }
            body(&ui)
            if share < 1 { ui.container(room) { _ in } }
            if let current, last.child != current { last.child = current; ui.tree.goals.append((ui.tree.id(n), current, !ui.tree.nodes[n].flags.contains(.isNew))) }
        }
    }
    private final class Stop { var child = 0 }
    /// Takes the room that the others leave.
    public mutating func spacer(line: UInt32 = #line, column: UInt32 = #column) { container(.fills(), line: line, column: column) { _ in } }
    /// A line between things.
    public mutating func divider(isVertical: Bool = false, line: UInt32 = #line, column: UInt32 = #column) {
        let s = isVertical ? Style.width(1).height(.fill) : Style.width(.fill).height(1)
        container(s.fill(theme.separator), line: line, column: column) { _ in }
    }

    /// Elements in it can be seen and not used while `isOn` is `false`.
    public mutating func enabled(_ isOn: Bool, _ body: (inout UI) -> Void) {
        let outer = surroundings.isEnabled
        surroundings.isEnabled = outer && isOn
        body(&self)
        surroundings.isEnabled = outer
    }

    // MARK: - What depends on room and time

    /// Something that is made for the room it has. It takes all there is, and is made again when that is another.
    public mutating func reader(
        _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column, _ body: @escaping (_ ui: inout UI, _ width: Float, _ height: Float) -> Void
    ) {
        reader(.none, "", style, line, column, body)
    }
    mutating func reader(
        _ role: Role, _ label: String, _ style: Style, _ line: UInt32, _ column: UInt32, _ body: @escaping (inout UI, Float, Float) -> Void
    ) {
        container(style, role, label, line: line, column: column) { ui in
            // Until the first layout, nobody knows how much room there is.
            let n = ui.cursor.parent, size = ui.tree.readers[n] ?? Cell(SIMD2(-1, -1))
            if !ui.tree.readers.has(n) { ui.tree.readers[n] = size }
            ui.part(.fills()) { ui in
                let s = ui[size]
                if s.x >= 0 { body(&ui, s.x, s.y) }
            }
        }
    }
    /// One of several that are shown in the same place. While it isn't, it stays as it is, with all it knows, and costs nothing.
    package mutating func page(
        isShown: Bool, _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        let n = element(.none, line, column)
        var s = style
        s.box.isDetached = !isShown
        s.isWrapper = true
        apply(s, to: n)
        if tree.nodes[n].flags.contains(.isOut) == isShown { tree.nodes[n].flags.set(.isOut, !isShown); tree.turned.append(n) }
        if isShown { fill(n, body) }
    }

    /// Something over everything else, next to the element that is being made. It closes when something outside of it is pressed.
    public mutating func popover(
        _ name: String, isOpen: Cell<Bool>, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void
    ) {
        if self[isOpen] { popover(name, style, line: line, column: column, close: { $0[isOpen] = false }, body) }
    }
    /// The same, there as long as it is called.
    ///
    /// It grows out of the element it belongs to, unless its style has another transition.
    public mutating func popover(
        _ name: String, _ style: Style = Style(), at place: OverlayPlace = .below, line: UInt32 = #line, column: UInt32 = #column,
        close: @escaping Action, _ body: (inout UI) -> Void
    ) {
        // What asks for an answer puts everything else out of focus.
        if place == .center || place == .bottom || place == .trailing { veil(line, column) }
        let n = element(.popover, line, column)
        if place == .pointer, !tree.points.has(n) { tree.points[n] = pointer.start }
        var s = style
        // A drawer has its own glass, which moves with the finger.
        if s.look == Look(), place != .bottom { s = s.padding(6).radius(.card).glass(.floating) }
        s.box.isDetached = true
        if s.manner.transition == nil {
            s = s.transition(place == .bottom ? .move(.bottom).animation(.spring(duration: 0.4)) : place == .trailing ? .move(.trailing).animation(.spring(duration: 0.4))
                : .scale(place == .center ? 1.06 : 0.86).combined(with: .opacity).animation(.spring(duration: 0.28, bounce: 0.12)))
        }
        // It rises with a keyboard.
        if place == .bottom, s.motion == nil { s = s.moves(.spring(duration: 0.4)) }
        // Where it grows from depends on where there is room for it.
        if let known = tree.spaces[n]?.place.pivot { s.pivot = known }
        apply(s, to: n)
        describe(n, label: name)
        tree.actions[n] = Actions(named: [(Actions.close, close)])
        tree.nodes[n].flags.set(.isCentered, place == .center); tree.nodes[n].flags.set(.isBeside, place == .beside)
        tree.nodes[n].flags.set(.isBelow, place == .bottom); tree.nodes[n].flags.set(.isAtSide, place == .trailing)
        lift(n)
        fill(n, body)
    }
    private mutating func veil(_ line: UInt32, _ column: UInt32) {
        with(Identity(rawValue: 0x7E11)) { ui in
            let n = ui.element(.none, line, column), isDark = ui.lighting.isDark
            var s = Style.fill(Color(0, 0, 0, isDark ? 0.4 : 0.16)).glass(Glass(frost: 0.02, height: 0)).transition(.opacity.animation(.spring(duration: 0.3)))
            s.box.isDetached = true
            ui.apply(s, to: n)
            ui.tree.nodes[n].flags.insert(.isVeil)
            ui.lift(n)
            ui.fill(n) { _ in }
        }
    }
    /// Shows an element over everything else.
    mutating func lift(_ n: Int32) {
        if !tree.nodes[n].flags.contains(.isOverlay) { tree.nodes[n].flags.insert(.isOverlay); tree.overlays.append(n); tree.needsPaint = true }
    }

    // MARK: - Texts

    public mutating func text(
        _ string: String, _ look: TextLook = .body, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        let n = element(look.isHeading ? .heading : .text, line, column)
        setText(n, string, look, style)
        describe(n, label: string)
    }
    /// A text that is only a picture of what the element around it says.
    package mutating func caption(_ string: String, _ look: TextLook, _ style: Style = .plain, line: UInt32 = #line, column: UInt32 = #column) {
        // What a control is called is never cut off to make room for something else.
        setText(element(.none, line, column), string, look, style, isWhole: true)
    }

    mutating func setText(_ n: Int32, _ string: String, _ look: TextLook, _ style: Style, _ spans: TextSpans = TextSpans(), isWhole: Bool = false) {
        apply(style, to: n)
        var look = look
        look.color = look.color ?? (look.isSecondary ? theme.secondary : theme.text)
        look.alignment = side(look.alignment)
        if let old = tree.texts[n], old.string == string, old.look.isSet(like: look), old.language == setter.language, old.spans.isSet(like: spans) {
            if old.look.color != look.color || old.spans != spans { tree.texts[n]?.look.color = look.color; tree.texts[n]?.spans = spans; tree.repaint(n) }
            return
        }
        let block = setter.block(string, look, spans)
        tree.texts[n] = block
        tree.boxes.setWidths(n, least: isWhole && look.lines == 1 ? block.natural : block.least, natural: block.natural)
        tree.repaint(n)
    }
    /// Texts start where the interface starts, whichever way they run themselves.
    func side(_ a: TextAlignment) -> TextAlignment {
        switch a {
        case .start: surroundings.isMirrored ? .right : .left
        case .end: surroundings.isMirrored ? .left : .right
        default: a
        }
    }

    /// A text whose letters come and go one by one when it changes, as the wheels of a counter do.
    ///
    /// They are told apart by how far they are from the end, so that in a number, the ones stay the ones.
    public mutating func rolling(_ string: String, _ look: TextLook = .body, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column) {
        let last = kept(line: line, column: column) { Before(string) }
        let isUp = (string.count, string) >= (last.string.count, last.string), way = look.size * 0.7
        last.string = string
        func roll(_ y: Float) -> Transition { .offset(y: y).combined(with: .opacity).animation(.spring(duration: 0.4, bounce: 0.1)) }
        let count = string.count
        container(style.arranged(.row, align: .center), .text, string, line: line, column: column) { ui in
            for (i, c) in string.enumerated() {
                ui.with(id: count - i) { ui in
                    ui.container(Style.plain.arranged(.stack, justify: .center, align: .center)) { ui in
                        // Those that go do so the same way as those that come.
                        ui.tree.redirect(ui.cursor.parent, to: roll(isUp ? -way : way))
                        ui.with(id: c) { ui in
                            // A space at the end of a line takes no room, unless no line may end there.
                            ui.setText(ui.element(.none, #line, #column), c == " " ? "\u{A0}" : String(c), look.tabular.lines(1), Style.transition(.asymmetric(roll(isUp ? way : -way), roll(isUp ? -way : way))), isWhole: true)
                        }
                    }
                }
            }
        }
    }
    private final class Before { var string: String; init(_ s: String) { string = s } }

    // MARK: - For views

    /// Says that the element that is being made is only there to say what the thing in it is.
    package mutating func naming() { tree.nodes[cursor.parent].flags.insert(.names) }
    /// How the element that is being made arranges what is in it.
    package var arrangement: Arrangement { tree.boxes[cursor.parent].style.arrangement }
    /// Whether there is room for only one thing at a time, without anything depending on it.
    package var isNarrowNow: Bool { currentNarrow.value }
    package var hasKeyboardNow: Bool { currentKeyboard.value }
}
