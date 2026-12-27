// Loom/Controls.swift
// What can be used.

public import LoomFlow
import LoomFoundation
import LoomLayout
public import VectorSymbols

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

    public enum ButtonKind: Sendable {
        case plain, prominent, borderless
        /// Nothing but what is in it, for what looks like something to press already.
        case bare
    }

    /// - Parameters:
    ///   - symbol: Stands before the title.
    ///   - showsTitle: Whether the title can be seen, too. It is always said.
    public mutating func button(
        _ title: String, symbol: Symbol? = nil, _ kind: ButtonKind = .plain, isGrave: Bool = false, fills: Bool = false, showsTitle: Bool = true,
        key: KeyChord? = nil, line: UInt32 = #line, column: UInt32 = #column, action: @escaping Action
    ) {
        let isOn = surroundings.isEnabled
        // The accent asks to be pressed. What can't be pressed doesn't have it.
        var s = look(of: isOn || kind != .prominent ? kind : .plain, isGrave: isGrave)
        // In a menu, titles are below each other.
        if fills { s = s.width(.fill).padding(9, 5).radius(.concentric).justify(.start).gap(8) }
        let isAlone = symbol != nil && (!showsTitle || title.isEmpty), title = title.isEmpty ? symbol?.name ?? "" : title
        if isAlone { s = s.padding(kind == .bare ? 4 : 7, kind == .bare ? 4 : 7) }
        pressable(title, s, isGrave: isGrave, key: key, line: line, column: column, { ui in
            var look = TextLook(13, Typeface(weight: fills ? 400 : 500)).lines(1)
            look.color = isOn ? isGrave && kind != .prominent ? ui.theme.dangerText : nil : ui.theme.text.opacity(0.4)
            // What can't be taken back is said twice: by its colour, and by being bold.
            if isGrave, kind != .prominent { look.face.weight = 700 }
            if let symbol { ui.symbol(symbol, .beside(look)) }
            if isAlone { ui.help(title) } else { ui.caption(title, look) }
        }, action: action)
    }
    /// A button that does nothing until it was held for a while. Meanwhile it fills up, and empties at once if it is let go.
    ///
    /// For what can't be taken back and doesn't need words to be confirmed. Agents and those who can't hold it confirm it instead.
    public mutating func holdButton(
        _ title: String, symbol: Symbol? = nil, seconds: Double = 2, line: UInt32 = #line, column: UInt32 = #column, action: @escaping Action
    ) {
        let danger = theme.dangerText, s = look(of: .plain, isGrave: true)
        control(.button, s.padding(0).clipped().arranged(.stack), title, state: .grave, Actions(press: action, hold: seconds), line, column) { ui in
            let isHeld = ui.state(false)
            ui.with { $0.touch = { $1[isHeld] = $0 } }
            var under = Style.fills()
            under.box.isExtra = true
            ui.container(under) { ui in
                if ui[isHeld] {
                    let fill = Transition.move(.leading)
                    ui.container(Style.fills().fill(danger.opacity(0.35)).transition(.asymmetric(fill.animation(.linear(duration: seconds)), fill.animation(.linear(duration: 0.2))))) { _ in }
                }
            }
            ui.container(Style.padding(12, 5).gap(6).arranged(.row, align: .center)) { ui in
                let look = TextLook(13, Typeface(weight: 700)).lines(1).color(danger)
                if let symbol { ui.symbol(symbol, .beside(look)) }
                ui.caption(title, look)
            }
        }
    }
    /// A small number or word on something, that wants to be seen.
    public mutating func badge(_ text: String, line: UInt32 = #line, column: UInt32 = #column) {
        let s = Style.padding(5, 1).minimum(width: 17).radius(9).fill(theme.danger).arranged(.row, justify: .center).reaction(.bounce, on: text)
        container(s, line: line, column: column) { $0.caption(text, TextLook(10.5, Typeface(weight: 700)).color(.white).tabular) }
    }
    package func look(of kind: ButtonKind, isGrave: Bool) -> Style {
        let s = Style.padding(12, 5).gap(6).radius(.control).arranged(.row, justify: .center, align: .center)
        return switch kind {
        case .plain: s.glass(Glass(frost: 0.4, height: 3))
        case .prominent: s.glass(.tinted(isGrave ? theme.danger : theme.accent))
        case .borderless: s.hover(theme.hover).pressed(theme.press)
        case .bare: { var s = Style.plain.arranged(.row, align: .center); s.hugs = true; return s }()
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
            ui.container(track.align(isOn ? .end : .start)) { $0.container(.knob(18, 16)) { _ in } }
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
                ui.container(.knob(16, 16).moves(.none)) { _ in }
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
    /// Tells when a pointer comes over the element that is being made, and when it goes.
    public mutating func onHover(_ body: @escaping (Bool, inout Edit) -> Void) { with { $0.hover = body } }
    /// Tells where a pointer is over the element that is being made, from its corner, also where something else in it is under the pointer.
    /// It is `nil` once it has left.
    public mutating func onPointerMove(_ body: @escaping (SIMD2<Float>?, inout Edit) -> Void) { tree.hasWays = true; with { $0.way = body } }
    /// Tells when the element that is being made is pressed, and when it is let go.
    public mutating func onTouch(_ body: @escaping (Bool, inout Edit) -> Void) { with { $0.touch = body } }
    /// Says what the element that is being made amounts to: the number behind a bar, for those who can't see it.
    public mutating func value(_ text: String) { let n = cursor.parent; describe(n, label: tree.nodes[n].label, value: text) }
    /// Says what the element that is being made is for, to those who wait over it. The first one makes them wait, those next to it don't.
    public mutating func help(_ text: String) { with { $0.help = text } }
    mutating func with(_ change: (inout Actions) -> Void) {
        let n = cursor.parent
        var a = tree.actions[n] ?? Actions()
        change(&a)
        tree.actions[n] = a
    }

    /// Does something once the element that is being made has been there for a while, unless it goes before that.
    ///
    /// It goes by the time of ``update(width:height:scale:time:)``, so that a test needs no patience.
    /// - Parameters:
    ///   - seconds: How long that is. With `nil`, nothing happens.
    ///   - id: With another one, the time begins anew.
    public mutating func after(_ seconds: Double?, id: some Hashable = 0, _ body: @escaping Action) {
        let n = cursor.parent, id = Identity(id)
        guard let seconds else { if tree.alarms.has(n) { tree.alarms[n] = nil }; return }
        let old = tree.alarms[n]
        tree.alarms[n] = Alarm(id: id, body: body, due: old?.id == id ? old?.due ?? time : time + seconds)
    }

    /// Lets the element that is being made follow a finger or a pressed pointer.
    public mutating func onDrag(_ body: @escaping (Drag, inout Edit) -> Void) {
        if !tree.actions.has(cursor.parent) { tree.actions[cursor.parent] = Actions() }
        tree.actions[cursor.parent]?.drag = body
    }
}
