// Loom/Elements.swift
// What arranges others, and texts.

import FontLayout
public import LoomFlow
import LoomFoundation
package import LoomLayout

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
    /// - Parameter isCentered: Whether it is in the middle of the window instead.
    public mutating func popover(
        _ name: String, _ style: Style = Style(), isCentered: Bool = false, line: UInt32 = #line, column: UInt32 = #column,
        close: @escaping Action, _ body: (inout UI) -> Void
    ) {
        let n = element(.popover, line, column)
        var s = style
        if s.look == Look() { s = s.padding(6).radius(16).glass(.floating) }
        s.box.isDetached = true
        apply(s, to: n)
        describe(n, label: name)
        tree.actions[n] = Actions(named: [(Actions.close, close)])
        tree.nodes[n].flags.set(.isCentered, isCentered)
        if !tree.nodes[n].flags.contains(.isOverlay) { tree.nodes[n].flags.insert(.isOverlay); tree.overlays.append(n); tree.needsPaint = true }
        fill(n, body)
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
    mutating func caption(_ string: String, _ look: TextLook, line: UInt32 = #line, column: UInt32 = #column) {
        // What a control is called is never cut off to make room for something else.
        setText(element(.none, line, column), string, look, .plain, isWhole: true)
    }

    private mutating func setText(_ n: Int32, _ string: String, _ look: TextLook, _ style: Style, isWhole: Bool = false) {
        apply(style, to: n)
        var look = look
        look.color = look.color ?? (look.isSecondary ? theme.secondary : theme.text)
        look.alignment = side(look.alignment)
        if let old = tree.texts[n], old.string == string, old.look.isSet(like: look), old.language == setter.language {
            if old.look.color != look.color { tree.texts[n]?.look.color = look.color; tree.repaint(n) }
            return
        }
        let block = setter.block(string, look)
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

    // MARK: - For views

    /// How the element that is being made arranges what is in it.
    package var arrangement: Arrangement { tree.boxes[cursor.parent].style.arrangement }
    /// Whether there is room for only one thing at a time, without anything depending on it.
    package var isNarrowNow: Bool { currentNarrow.value }
}
