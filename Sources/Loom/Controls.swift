// Loom/Controls.swift
// What can be used.

public import LoomFlow
import LoomFoundation
import LoomLayout

extension UI {
    /// An element that can be used. All controls are made of this.
    private mutating func control(
        _ role: Role, _ style: Style, _ label: String, value: String = "", state: NodeState = [], _ actions: Actions?, _ line: UInt32, _ column: UInt32,
        _ body: (inout UI) -> Void
    ) {
        let n = element(role, line, column)
        apply(style, to: n)
        describe(n, label: label, value: value, state: state)
        tree.actions[n] = actions
        tree.nodes[n].flags.set(.canFocus, actions != nil && role != .command)
        fill(n, body)
    }

    // MARK: - Buttons

    /// Something that does something when it is pressed. What is in it says what.
    /// - Parameters:
    ///   - label: What it does, for those who can't see it. Without one, it is the text in it.
    ///   - isGrave: Whether it can't be taken back. Agents have to confirm it.
    public mutating func pressable(
        _ label: String = "", _ style: Style = Style(), isSelected: Bool = false, isGrave: Bool = false, key: KeyChord? = nil,
        line: UInt32 = #line, column: UInt32 = #column, _ body: (inout UI) -> Void, action: @escaping Action
    ) {
        var state: NodeState = []
        state.set(.selected, isSelected); state.set(.grave, isGrave)
        control(.button, style, label, state: state, Actions(press: action, key: key), line, column, body)
    }

    public enum ButtonKind: Sendable { case plain, prominent, borderless }

    public mutating func button(
        _ title: String, _ kind: ButtonKind = .plain, isGrave: Bool = false, key: KeyChord? = nil, line: UInt32 = #line, column: UInt32 = #column,
        action: @escaping Action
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
        let s = Style.padding(12, 5).radius(12).arranged(.row, justify: .center, align: .center)
        return switch kind {
        case .plain: s.glass(Glass(frost: 0.4, height: 3))
        case .prominent: s.glass(.tinted(isGrave ? theme.danger : theme.accent))
        case .borderless: s.hover(theme.hover).pressed(theme.press)
        }
    }

    // MARK: - Values

    /// Something that is on or off.
    public mutating func toggle(_ title: String, _ isOn: Cell<Bool>, line: UInt32 = #line, column: UInt32 = #column) {
        toggle(title, self[isOn], line: line, column: column, flip: { $0[isOn].toggle() }) { $1[isOn] = $0 }
    }
    /// The same for a value that is kept in some other way.
    /// - Parameter flip: Gives it the other value, whichever it has by then.
    public mutating func toggle(
        _ title: String, _ isOn: Bool, line: UInt32 = #line, column: UInt32 = #column, flip: @escaping Action, set: @escaping (Bool, inout Edit) -> Void
    ) {
        let accent = theme.accent, actions = Actions(press: flip, set: { set($0 == "on" || $0 == "true" || $0 == "1", &$1) })
        control(.toggle, .gap(8).arranged(.row, align: .center), title, value: isOn ? "on" : "off", state: isOn ? .on : [], actions, line, column) { ui in
            let track = Style.size(36, 20).radius(10).padding(2).glass(isOn ? .tinted(accent).height(-2) : .hollow)
            ui.container(track.align(isOn ? .end : .start)) { $0.container(Style.size(18, 16).radius(8).glass(.knob).moves(.quick)) { _ in } }
            ui.caption(title, .body)
        }
    }

    /// A number between two others.
    public mutating func slider(
        _ title: String, _ value: Cell<Float>, in range: ClosedRange<Float> = 0...1, line: UInt32 = #line, column: UInt32 = #column
    ) {
        slider(title, self[value], in: range, line: line, column: column) { $1[value] = $0 }
    }
    /// The same for a number that is kept in some other way.
    public mutating func slider(
        _ title: String, _ value: Float, in range: ClosedRange<Float> = 0...1, line: UInt32 = #line, column: UInt32 = #column,
        set: @escaping (Float, inout Edit) -> Void
    ) {
        let span = max(range.upperBound - range.lowerBound, .leastNormalMagnitude), k = min(max((value - range.lowerBound) / span, 0), 1)
        let isMirrored = surroundings.isMirrored
        let actions = Actions(
            set: { s, edit in if let x = Float(s) { set(min(max(x, range.lowerBound), range.upperBound), &edit) } },
            drag: { d, edit in
                let x = min(max((d.x - 8) / max(d.width - 16, 1), 0), 1)
                set(range.lowerBound + (isMirrored ? 1 - x : x) * span, &edit)
            })
        let style = Style.width(.fill).height(20).minimum(width: 60).arranged(.stack, justify: .start, align: .center)
        control(.slider, style, title, value: value.shortText, actions, line, column) { ui in
            ui.track(k)
            ui.container(Style.width(.fill).arranged(.row, align: .center)) { ui in
                ui.container(.width(.fill(k))) { _ in }
                ui.container(Style.size(16, 16).radius(8).glass(.knob)) { _ in }
                ui.container(.width(.fill(1 - k))) { _ in }
            }
        }
    }

    /// How far something has come, from 0 to 1.
    public mutating func progress(_ title: String, _ value: Float, line: UInt32 = #line, column: UInt32 = #column) {
        let k = min(max(value, 0), 1)
        control(.progress, .width(.fill), title, value: "\(Int(k * 100 + 0.5))%", nil, line, column) { $0.track(k) }
    }
    /// A hollow that is filled up to a part of it.
    private mutating func track(_ k: Float) {
        let accent = theme.accent, thin = Style.height(6).radius(3)
        container(thin.width(.fill).glass(.hollow)) { $0.container(thin.width(.part(k)).glass(.tinted(accent).height(1))) { _ in } }
    }

    // MARK: - Actions without a control

    /// Something that can be done without there being a button for it: with keys, or by an agent.
    public mutating func command(
        _ name: String, key: KeyChord? = nil, isGrave: Bool = false, line: UInt32 = #line, column: UInt32 = #column, action: @escaping Action
    ) {
        var s = Style.size(0, 0)
        s.box.isDetached = true
        control(.command, s, name, state: isGrave ? .grave : [], Actions(press: action, key: key), line, column) { _ in }
    }
    /// Another thing that can be done with the element that is being made, by its name.
    public mutating func action(_ name: String, _ body: @escaping Action) {
        let n = cursor.parent, isNew = tree.actions[n]?[name] == nil
        if !tree.actions.has(n) { tree.actions[n] = Actions() }
        tree.actions[n]?[name] = body
        if isNew { tree.touch(n) }
    }
    /// Lets the element that is being made follow a finger or a pressed pointer.
    public mutating func onDrag(_ body: @escaping (Drag, inout Edit) -> Void) {
        if !tree.actions.has(cursor.parent) { tree.actions[cursor.parent] = Actions() }
        tree.actions[cursor.parent]?.drag = body
    }
}
