// Loom/Elements.swift
// What an interface is made of.

import FontLayout
public import LoomFlow
import LoomLayout

extension UI {
    // MARK: - Arranging

    package mutating func container(_ role: Role, _ style: Style, _ label: String, _ line: UInt32, _ column: UInt32, _ body: (inout UI) -> Void) {
        let n = element(role, line, column)
        apply(style, to: n)
        if role != .none || !label.isEmpty { describe(n, label: label) }
        fill(n, body)
    }

    /// One after another along the line of reading.
    /// - Parameter name: Makes it a group with a name, as `group` does.
    public mutating func row(_ style: Style = Style(), name: String = "", line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(name.isEmpty ? .none : .group, style.arranged(.row, align: .center), name, line, column, body)
    }
    /// One below the other.
    public mutating func column(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(.none, style.arranged(.column), "", line, column, body)
    }
    /// One over the other.
    public mutating func stack(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(.none, style.arranged(.stack, justify: .center, align: .center), "", line, column, body)
    }
    /// Along the line of reading, in as many lines as it takes.
    public mutating func wrap(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(.none, style.arranged(.flow), "", line, column, body)
    }
    /// In columns of the same width, as many as there is room for.
    public mutating func grid(columnWidth: Float, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        var s = style.arranged(.grid)
        s.box.columnWidth = columnWidth
        container(.none, s, "", line, column, body)
    }
    /// Each at the `place` of its style.
    public mutating func canvas(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(.none, style.arranged(.free), "", line, column, body)
    }
    /// Shows the first of its children that has the width it would like, or else the last. All of them are there, so that going from one to another takes nothing but a layout.
    public mutating func first(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(.none, style.arranged(.first), "", line, column, body)
    }
    /// Something that is made for the room it has. It takes all there is, and is made again when that is another.
    public mutating func reader(_ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column, _ body: @escaping (_ ui: inout UI, _ width: Float, _ height: Float) -> Void) {
        reader(.none, "", style, line, column, body)
    }
    mutating func reader(_ role: Role, _ label: String, _ style: Style, _ line: UInt32, _ column: UInt32, _ body: @escaping (inout UI, Float, Float) -> Void) {
        let n = element(role, line, column)
        apply(style, to: n)
        if role != .none { describe(n, label: label) }
        fill(n) { ui in
            let size = ui.state(SIMD2<Float>(-1, -1), line: 0, column: 3), id = ui.id(n)
            if !ui.readers.contains(where: { $0.node == id }) { ui.readers.append((id, size)) }
            ui.part(.fills(), line: 0, column: 4) { ui in
                let s = ui[size]
                // Until the first layout, nobody knows.
                if s.x >= 0 { body(&ui, s.x, s.y) }
            }
        }
    }
    /// One of several that are shown in the same place. While it isn't, it stays as it is, with all it knows, and costs nothing.
    package mutating func page(isShown: Bool, _ style: Style = .fills(), line: UInt32, column: UInt32, _ body: (inout UI) -> Void) {
        let n = element(.none, line, column)
        var s = style
        s.box.isDetached = !isShown
        s.isWrapper = true
        apply(s, to: n)
        if nodes[Int(n)].flags.contains(.isOut) == isShown { nodes[Int(n)].flags.formSymmetricDifference(.isOut); turned.append(n) }
        if isShown { fill(n, body) }
    }
    /// Things that belong together, under a name: what agents and VoiceOver see first, before what is in it.
    public mutating func group(_ name: String, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        container(.group, style, name, line, column, body)
    }
    /// A column that can be larger than the room it has.
    public mutating func scroll(_ name: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        var s = style.arranged(.column)
        s.box.scrolls = .vertical
        if s.box.width == .fit { s.box.width = .fill }
        if s.box.height == .fit { s.box.height = .fill }
        container(.scroll, s, name, line, column, body)
    }
    /// Takes the room that the others leave.
    public mutating func spacer(line: UInt32 = #line, column: UInt32 = #column) { apply(.fills(), to: element(.none, line, column)) }
    /// A line between things.
    public mutating func divider(isVertical: Bool = false, line: UInt32 = #line, column: UInt32 = #column) {
        let c = theme.separator
        apply((isVertical ? Style.width(1).height(.fill) : Style.width(.fill).height(1)).fill(c), to: element(.none, line, column))
    }

    /// Elements in it can be seen and not used while `isOn` is `false`.
    public mutating func enabled(_ isOn: Bool, _ body: (inout UI) -> Void) {
        let outer = surroundings.isEnabled
        surroundings.isEnabled = outer && isOn
        body(&self)
        surroundings.isEnabled = outer
    }

    // MARK: - Texts and pictures

    public mutating func text(_ string: String, _ look: TextLook = .body, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column) {
        let n = element(look.size >= 15 || look.face.weight >= 600 && look.size > 13 ? .heading : .text, line, column)
        setText(n, string, look, style)
        describe(n, label: string)
    }

    /// - Parameter isWhole: Whether it is what a control is called, which is never cut off to make room for something else.
    mutating func setText(_ n: Int32, _ string: String, _ look: TextLook, _ style: Style, isWhole: Bool = false) {
        apply(style, to: n)
        let t = nodes[Int(n)].text, theme = theme
        var look = look
        if look.color == nil { look.color = look.isSecondary ? theme.secondary : theme.text }
        look.alignment = side(look.alignment)
        if t >= 0, let old = texts.all[Int(t)], old.string == string, old.look.isSet(like: look), old.language == setter.language {
            if old.look.color != look.color { texts.all[Int(t)]?.look.color = look.color; repaint(n) }
            return
        }
        let block = setter.block(string, look)
        if t >= 0 { texts.all[Int(t)] = block } else { nodes[Int(n)].text = texts.add(block) }
        boxes.setWidths(n, least: isWhole && look.lines == 1 ? block.natural : block.least, natural: block.natural)
        repaint(n)
    }

    // MARK: - Controls

    /// Something that does something when it is pressed. What is in it says what.
    /// - Parameters:
    ///   - label: What it does, for those who can't see it. Without one, it is the text in it.
    ///   - isGrave: Whether it can't be taken back. Agents have to confirm it.
    public mutating func pressable(
        _ label: String = "", _ style: Style = Style(), isSelected: Bool = false, isGrave: Bool = false, key: KeyChord? = nil,
        line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void, action: @escaping (inout Edit) -> Void
    ) {
        let n = element(.button, line, column)
        apply(style, to: n)
        var state: NodeState = isSelected ? .selected : []
        if isGrave { state.insert(.grave) }
        describe(n, label: label, state: state)
        setActions(n, Actions(press: action, key: key))
        nodes[Int(n)].flags.insert(.canFocus)
        fill(n, body)
    }

    public enum ButtonKind: Sendable { case plain, prominent, borderless }

    public mutating func button(
        _ title: String, _ kind: ButtonKind = .plain, isGrave: Bool = false, key: KeyChord? = nil, line: UInt32 = #line, column: UInt32 = #column,
        action: @escaping (inout Edit) -> Void
    ) {
        let isOn = surroundings.isEnabled
        pressable(title, look(of: kind, isGrave: isGrave), isGrave: isGrave, key: key, line: line, column: column, { ui in
            var look = TextLook(13, Typeface(weight: 500)).lines(1)
            look.color = isOn ? nil : ui.theme.text.opacity(0.4)
            // What can't be taken back is said twice: by its colour, and by being bold.
            if isGrave, kind != .prominent { look.face.weight = 700 }
            ui.caption(title, look)
        }, action: action)
    }
    package func look(of kind: ButtonKind, isGrave: Bool) -> Style {
        let t = theme
        var s = Style.padding(12, 5).radius(12).arranged(.row, justify: .center, align: .center)
        switch kind {
        case .plain: s = s.glass(Glass(frost: 0.4, height: 3))
        case .prominent: s = s.glass(.tinted(isGrave ? t.danger : t.accent))
        case .borderless: s = s.hover(t.hover).pressed(t.press)
        }
        return s
    }
    /// A text that is only a picture of what the element around it says.
    mutating func caption(_ string: String, _ look: TextLook, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column) {
        let n = element(.none, line, column)
        setText(n, string, look, style, isWhole: true)
    }
    /// Texts start where the interface starts, whichever way they run themselves.
    func side(_ a: TextAlignment) -> TextAlignment {
        switch a { case .start: surroundings.isMirrored ? .right : .left; case .end: surroundings.isMirrored ? .left : .right; default: a }
    }
    /// Something that is on or off.
    public mutating func toggle(_ title: String, _ isOn: Cell<Bool>, line: UInt32 = #line, column: UInt32 = #column) {
        toggle(title, self[isOn], line: line, column: column, flip: { $0[isOn].toggle() }) { v, edit in edit[isOn] = v }
    }
    /// The same for a value that is kept in some other way.
    /// - Parameter flip: Gives it the other value, whichever it has by then.
    public mutating func toggle(_ title: String, _ on: Bool, line: UInt32 = #line, column: UInt32 = #column, flip: @escaping (inout Edit) -> Void, set: @escaping (Bool, inout Edit) -> Void) {
        let t = theme, n = element(.toggle, line, column)
        apply(.gap(8).arranged(.row, align: .center), to: n)
        describe(n, label: title, value: on ? "on" : "off", state: on ? .on : [])
        setActions(n, Actions(press: flip, set: { v, edit in set(v == "on" || v == "true" || v == "1", &edit) }))
        nodes[Int(n)].flags.insert(.canFocus)
        fill(n) { ui in
            ui.column(Style.size(36, 20).radius(10).padding(2).glass(on ? .tinted(t.accent).height(-2) : .hollow).align(on ? .end : .start)) { ui in
                ui.column(Style.size(18, 16).radius(8).glass(.knob).moves(.quick)) { _ in }
            }
            ui.caption(title, .body)
        }
    }

    /// A number between two others.
    public mutating func slider(_ title: String, _ value: Cell<Float>, in range: ClosedRange<Float> = 0...1, line: UInt32 = #line, column: UInt32 = #column) {
        slider(title, self[value], in: range, line: line, column: column) { v, edit in edit[value] = v }
    }
    public mutating func slider(_ title: String, _ v: Float, in range: ClosedRange<Float> = 0...1, line: UInt32 = #line, column: UInt32 = #column, set: @escaping (Float, inout Edit) -> Void) {
        let t = theme, span = max(range.upperBound - range.lowerBound, .leastNormalMagnitude), k = min(max((v - range.lowerBound) / span, 0), 1)
        let n = element(.slider, line, column), isMirrored = surroundings.isMirrored
        apply(Style.width(.fill).height(20).minimum(width: 60).arranged(.stack, justify: .start, align: .center), to: n)
        describe(n, label: title, value: short(v))
        setActions(n, Actions(set: { s, edit in if let x = Float(s) { set(min(max(x, range.lowerBound), range.upperBound), &edit) } }, drag: { d, edit in
            let x = min(max((d.x - 8) / max(d.width - 16, 1), 0), 1)
            set(range.lowerBound + (isMirrored ? 1 - x : x) * span, &edit)
        }))
        nodes[Int(n)].flags.insert(.canFocus)
        fill(n) { ui in
            ui.column(Style.width(.fill).height(6).radius(3).glass(.hollow)) { ui in ui.column(Style.width(.part(k)).height(6).radius(3).glass(.tinted(t.accent).height(1))) { _ in } }
            ui.row(.width(.fill)) { ui in
                ui.column(.width(.fill(k))) { _ in }
                ui.column(Style.size(16, 16).radius(8).glass(.knob)) { _ in }
                ui.column(.width(.fill(1 - k))) { _ in }
            }
        }
    }

    /// How far something has come, from 0 to 1.
    public mutating func progress(_ title: String, _ value: Float, line: UInt32 = #line, column: UInt32 = #column) {
        let t = theme, k = min(max(value, 0), 1), n = element(.progress, line, column)
        apply(Style.width(.fill).height(6).radius(3).glass(.hollow), to: n)
        describe(n, label: title, value: "\(Int(k * 100 + 0.5))%")
        fill(n) { ui in ui.column(Style.width(.part(k)).height(6).radius(3).glass(.tinted(t.accent).height(1))) { _ in } }
    }

    /// Something that can be done without there being a button for it: with keys, or by an agent.
    public mutating func command(_ name: String, key: KeyChord? = nil, isGrave: Bool = false, line: UInt32 = #line, column: UInt32 = #column, action: @escaping (inout Edit) -> Void) {
        let n = element(.command, line, column)
        var s = Style.size(0, 0)
        s.box.isDetached = true
        apply(s, to: n)
        describe(n, label: name, state: isGrave ? .grave : [])
        setActions(n, Actions(press: action, key: key))
    }

    /// Another thing that can be done with the element that is being made, by its name.
    public mutating func action(_ name: String, _ body: @escaping (inout Edit) -> Void) {
        if nodes[Int(parent)].actions < 0 { nodes[Int(parent)].actions = actions.add(Actions()) }
        let a = Int(nodes[Int(parent)].actions)
        if let i = actions.all[a]?.named.firstIndex(where: { $0.name == name }) { actions.all[a]?.named[i].body = body } else { actions.all[a]?.named.append((name, body)); touch(parent) }
    }
    /// Lets the element that is being made follow a finger or a pressed pointer.
    public mutating func onDrag(_ body: @escaping (Drag, inout Edit) -> Void) {
        if nodes[Int(parent)].actions < 0 { nodes[Int(parent)].actions = actions.add(Actions()) }
        actions.all[Int(nodes[Int(parent)].actions)]?.drag = body
    }

    /// Something over everything else, next to the element that is being made. It closes when something outside of it is pressed.
    public mutating func popover(_ name: String, isOpen: Cell<Bool>, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void) {
        if self[isOpen] { popover(name, style, line: line, column: column, close: { $0[isOpen] = false }, body) }
    }
    /// The same, there as long as it is called.
    /// - Parameter isCentered: Whether it is in the middle of the window instead.
    public mutating func popover(_ name: String, _ style: Style = Style(), isCentered: Bool = false, line: UInt32 = #line, column: UInt32 = #column, close: @escaping (inout Edit) -> Void, _ body: (inout UI) -> Void) {
        let n = element(.popover, line, column)
        var s = style
        if s.look == Look() { s = s.padding(6).radius(16).glass(.floating) }
        s.box.isDetached = true
        apply(s, to: n)
        describe(n, label: name)
        setActions(n, Actions(named: [("close", close)]))
        if isCentered { nodes[Int(n)].flags.insert(.isCentered) }
        if !nodes[Int(n)].flags.contains(.isOverlay) { nodes[Int(n)].flags.insert(.isOverlay); overlays.append(n); needsPaint = true }
        fill(n, body)
    }

    /// A number with as few digits as it takes.
    func short(_ v: Float) -> String {
        let n = (Double(v) * 1000).rounded() / 1000
        if n == n.rounded(), n.magnitude < 1e15 { return "\(Int(n))" }
        let whole = Int(n.magnitude), rest = Int(((n.magnitude - Double(whole)) * 1000).rounded())
        var digits = "\(rest)"
        while digits.utf8.count < 3 { digits = "0" + digits }
        while digits.utf8.last == 0x30 { digits.removeLast() }
        return (n < 0 ? "-" : "") + "\(whole).\(digits)"
    }
}
