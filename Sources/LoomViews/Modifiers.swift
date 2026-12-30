// LoomViews/Modifiers.swift
// What views can be changed with.

public import Loom
import _Concurrency
import LoomFlow
import LoomFoundation
import LoomLayout

/// A view whose element has something more: room around it, a surface, or a motion.
struct Styled<Content: View>: Primitive {
    let content: Content, layer: Box.Layers
    let change: (Style) -> Style
    func _make(_ box: Box, _ ui: inout UI) {
        // Within one element, glass is around the padding, and what fades or moves is around both. The other way round takes two.
        if layer == .surface, box.layers.contains(.surface), !box.layers.contains(.padding), let s = box.style.bordering(change(.plain)) {
            var b = box
            b.style = s
            return content._make(b, &ui)
        }
        let blockers: Box.Layers = layer == .padding ? .padding : [.padding, .surface, layer]
        guard box.layers.isDisjoint(with: blockers) else { return ui.container(box.holder) { make(in: &$0) } }
        var b = box
        b.layers.insert(layer)
        b.style = change(b.style)
        content._make(b, &ui)
    }
}

/// A view that is made in some other way.
struct Made<Content: View>: Primitive {
    let content: Content, make: (Content, Box, inout UI) -> Void
    func _make(_ box: Box, _ ui: inout UI) { make(content, box, &ui) }
}

/// Gives a view a size, or limits to it.
struct Framed<Content: View>: Primitive {
    let content: Content, alignment: Alignment
    var width: Float?, height: Float?, least = SIMD2<Float>(0, 0), most: SIMD2<Float>?
    func _make(_ box: Box, _ ui: inout UI) {
        if box.layers.contains(.padding) { return ui.container(box.holder) { make(in: &$0) } }
        content.arranged(.stack, box, &ui) { s in
            s.box.justify = alignment.x; s.box.align = alignment.y
            s.box.minimum = least
            if let width { s.box.width = .points(width) }
            if let height { s.box.height = .points(height) }
            // Up to its limit, it takes what there is.
            if let most, most.x >= 0 { s.box.width = .fill; s.box.maximum.x = most.x }
            if let most, most.y >= 0 { s.box.height = .fill; s.box.maximum.y = most.y }
        }
    }
}

/// Sides of a view. `leading` is where reading starts.
public struct EdgeSet: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let top = EdgeSet(rawValue: 1), leading = EdgeSet(rawValue: 2), bottom = EdgeSet(rawValue: 4), trailing = EdgeSet(rawValue: 8)
    public static let horizontal: EdgeSet = [.leading, .trailing], vertical: EdgeSet = [.top, .bottom], all: EdgeSet = [.horizontal, .vertical]
}

extension View {
    func styled(_ layer: Box.Layers, _ change: @escaping (Style) -> Style) -> Styled<Self> { Styled(content: self, layer: layer, change: change) }
    func made(_ make: @escaping (Self, Box, inout UI) -> Void) -> Made<Self> { Made(content: self, make: make) }
    /// Makes the view in an element around it, about which there is more to say.
    func wrapped(_ change: @escaping (inout UI) -> Void) -> Made<Self> {
        made { view, box, ui in ui.container(box.holder) { change(&$0); view.make(in: &$0) } }
    }
    /// Changes what is said to all views in it.
    func around(_ change: @escaping (inout Around) -> Void) -> Made<Self> {
        made { view, box, ui in
            var a = Scope.around
            change(&a)
            Scope.within(a) { view._make(box, &ui) }
        }
    }

    // MARK: Room

    /// Leaves room around it, on all sides.
    public func padding(_ length: Float = 16) -> some View { padding(.all, length) }
    /// Leaves room around it, on some sides.
    public func padding(_ edges: EdgeSet, _ length: Float = 16) -> some View {
        func at(_ e: EdgeSet) -> Float { edges.contains(e) ? length : 0 }
        let e = Edges(start: at(.leading), top: at(.top), end: at(.trailing), bottom: at(.bottom))
        return styled(.padding) { $0.padding(e) }
    }
    /// Gives it a size, in points. What isn't given is as it would be.
    public func frame(width: Float? = nil, height: Float? = nil, alignment: Alignment = .center) -> some View {
        Framed(content: self, alignment: alignment, width: width, height: height)
    }
    public func frame(
        minWidth: Float = 0, maxWidth: Float? = nil, minHeight: Float = 0, maxHeight: Float? = nil, alignment: Alignment = .center
    ) -> some View {
        Framed(content: self, alignment: alignment, least: SIMD2(minWidth, minHeight), most: SIMD2(maxWidth ?? -1, maxHeight ?? -1))
    }
    /// Something in front of it, which has the room that it has.
    public func overlay(alignment: Alignment = .center, @ViewBuilder _ content: () -> some View) -> some View {
        Layered(content: self, extra: content(), alignment: alignment, isInFront: true)
    }
    /// Something behind it, which has the room that it has.
    public func background(alignment: Alignment = .center, @ViewBuilder _ content: () -> some View) -> some View {
        Layered(content: self, extra: content(), alignment: alignment, isInFront: false)
    }

    // MARK: Look

    /// Lays it on a sheet of glass. Over something else, that frosts by itself.
    public func glass(_ glass: Glass = .sheet, radius: Float = 18) -> some View { styled(.surface) { $0.glass(glass).radius(radius) } }
    /// Lays it on glass of a colour.
    public func glass(_ color: Color, radius: Float = 18) -> some View { glass(Glass(color, depth: 0.5, frost: 0.4), radius: radius) }
    /// Lays it on a colour.
    public func background(_ color: Color, radius: Float = 0) -> some View { styled(.surface) { $0.fill(color).radius(radius) } }
    /// From one colour at the top to another at the bottom.
    public func background(_ top: Color, _ bottom: Color, radius: Float = 0) -> some View { styled(.surface) { $0.fill(top, bottom).radius(radius) } }
    /// Draws a line around it, inside of its edge, over a ground with the same corners that it has.
    public func border(_ color: Color, width: Float = 1, radius: Float = 0) -> some View { styled(.surface) { $0.border(color, width).radius(radius) } }
    /// Cuts off its corners, and everything that is outside.
    public func cornerRadius(_ radius: Float) -> some View {
        // Only what is in an element is cut off, so that it takes one around it.
        made { view, box, ui in ui.apart(box) { $0.container(Box().holder.clipped().radius(radius)) { view.make(in: &$0) } } }
    }
    /// How much can be seen of it, from 0 to 1. At 0, it still has its room.
    public func opacity(_ v: Double) -> some View { styled(.opacity) { $0.opacity(Float(v)) } }
    /// Moves it from where it belongs. The others don't make room for it.
    public func offset(x: Float = 0, y: Float = 0) -> some View { styled(.shift) { $0.offset(x, y) } }
    public func offset(_ by: SIMD2<Float>) -> some View { offset(x: by.x, y: by.y) }
    /// Shows it larger or smaller. The others don't make room for that.
    public func scaleEffect(_ v: Double) -> some View { styled(.scale) { $0.scale(Float(v)) } }
    /// Shows it turned, clockwise, in turns.
    public func rotationEffect(turns v: Double) -> some View { styled(.turn) { $0.turned(Float(v)) } }

    // MARK: Motion

    /// Lets it get to another place, size or opacity little by little.
    public func animation(_ a: Animation = .smooth) -> some View { styled(.motion) { $0.moves(a) } }
    /// How it comes and goes, when what is around it shows it or doesn't.
    public func transition(_ t: Transition) -> some View { styled(.transition) { $0.transition(t) } }
    /// Says that it is the same thing as another view, out of which it comes with the transition ``Transition/zoom``.
    public func matched(_ id: some Hashable) -> some View { styled(.match) { $0.matched(id) } }
    /// Does something short whenever a value is another one than before, so that a person looks there.
    public func reaction(_ r: Reaction, on value: some Hashable) -> some View { styled(.reaction) { $0.reaction(r, on: value) } }

    // MARK: For all that is in it

    /// How texts look that don't say so themselves.
    public func font(_ look: TextLook) -> some View { around { $0.look.text = look } }
    /// The colour of texts and symbols that have none of their own.
    public func foregroundStyle(_ color: Color) -> some View { around { $0.look.color = color } }
    /// Whether buttons in it that have a symbol say in words what they do. Those who can't see the symbol always hear it.
    public func titles(_ isShown: Bool) -> some View { around { $0.look.showsTitles = isShown } }
    /// Whether texts in it can be chosen and copied, across all of them. In lists, that goes for rows that aren't in sight as well.
    public func textSelection(_ isOn: Bool = true) -> some View {
        around { $0.look.isSelectable = isOn }.made { view, box, ui in ui.container(box.holder.selectable(isOn)) { view.make(in: &$0) } }
    }
    /// What to do when a link in a text is pressed. Without it, the system opens it.
    public func onOpenLink(_ open: @escaping (String) -> Void) -> some View { around { $0.openLink = open } }
    /// The room around each row of the lists in it.
    public func listRowInsets(_ x: Float, _ y: Float) -> some View { around { $0.look.insets = SIMD2(x, y) } }
    /// How much the buttons in it stand out.
    public func buttonStyle(_ kind: UI.ButtonKind) -> some View { around { $0.look.button = kind } }
    /// What is to be written in fields in it, so that the system can offer it and bring the right keyboard.
    public func textContentType(_ type: TextContentType) -> some View { around { $0.look.traits.content = type } }
    public func textInputAutocapitalization(_ c: TextCapitalization) -> some View { around { $0.look.traits.capitals = c } }
    /// Leaves the spelling in fields alone.
    public func autocorrectionDisabled(_ isOff: Bool = true) -> some View { around { $0.look.traits.checksSpelling = !isOff } }
    /// Presses the buttons in it with keys, by default with the command key.
    public func keyboardShortcut(_ key: KeyChord) -> some View { around { $0.key = key } }
    /// Whether nothing in it can be used.
    public func disabled(_ isOff: Bool = true) -> some View { made { view, box, ui in ui.enabled(!isOff) { view._make(box, &$0) } } }

    // MARK: For those who can't see it

    /// What it is, for VoiceOver and for agents. A control is called so instead of by its title.
    public func accessibilityLabel(_ label: String) -> some View {
        made { view, box, ui in ui.container(box.holder, .group, label) { $0.naming(); view.make(in: &$0) } }
    }
    /// What several things are together.
    func group(_ label: String) -> some View { made { view, box, ui in ui.container(box.holder, .group, label) { view.make(in: &$0) } } }
    /// Something agents and VoiceOver can do with it, by its name.
    public func accessibilityAction(named name: String, _ action: @escaping () -> Void) -> some View {
        made { view, box, ui in ui.container(box.holder, .group) { $0.action(name, Scope.action(action)); view.make(in: &$0) } }
    }

    // MARK: Identity

    /// Tells it apart from the one that was in the same place before. With another `id`, it starts anew.
    public func id(_ id: some Hashable) -> some View {
        let id = Identity(id)
        return made { view, box, ui in ui.with(id) { view._make(box, &$0) } }
    }

    // MARK: Events

    /// Makes all of it something to press.
    public func onTapGesture(perform action: @escaping () -> Void) -> some View {
        made { view, box, ui in ui.pressable("", box.holder, { view.make(in: &$0) }, action: Scope.action(action)) }
    }
    /// Tells when a pointer comes over it, and when it goes.
    public func onHover(_ action: @escaping (Bool) -> Void) -> some View { wrapped { $0.onHover(Scope.action(action)) } }
    /// Tells where a pointer is over it or over something in it, from its corner, and `nil` once it has left.
    public func onPointerMove(_ action: @escaping (SIMD2<Float>?) -> Void) -> some View { wrapped { $0.onPointerMove(Scope.action(action)) } }
    /// Tells when it is pressed, and when it is let go.
    public func onPress(_ action: @escaping (Bool) -> Void) -> some View { wrapped { $0.onTouch(Scope.action(action)) } }
    /// Says what it is for, to those who wait over it.
    public func help(_ text: String) -> some View { wrapped { $0.help(text) } }
    /// Follows a finger or a pressed pointer. ``Drag`` says how something is moved and thrown with it.
    public func onDrag(_ action: @escaping (Drag) -> Void) -> some View { wrapped { $0.onDrag(Scope.action(action)) } }
    /// Does something when a value is another than before. What it changes is seen in the next frame.
    public func onChange<V: Equatable>(of value: V, _ action: @escaping (_ old: V, _ new: V) -> Void) -> some View {
        wrapped { ui in
            let last = ui.kept { Last(value) }, old = last.value
            if old != value { last.value = value; action(old, value) }
        }
    }
    /// Begins something when it appears, or when `id` is another one, and cancels it when it goes away.
    public func task(id: some Hashable = 0, _ body: @escaping () async -> Void) -> some View {
        let id = Identity(id), store = Scope.around.store
        return wrapped { ui in
            let job = ui.kept { Job() }
            if job.id == id { return }
            job.task?.cancel()
            job.id = id
            // Not `Task.immediate`: it must not see an interface that is only half made.
            job.task = Scope.belonging(to: store) { Task { await body() } }
        }
    }
    /// Does something once it has been there for a while, unless it goes before that.
    /// - Parameters:
    ///   - seconds: How long that is. With `nil`, nothing happens.
    ///   - id: With another one, the time begins anew.
    public func after(_ seconds: Double?, id: some Hashable = 0, perform action: @escaping () -> Void) -> some View {
        wrapped { $0.after(seconds, id: id, Scope.action(action)) }
    }
    /// Does something once, when it is there.
    public func onAppear(perform action: @escaping () -> Void) -> some View { task { action() } }
}

/// A value from the last time.
private final class Last<Value> { var value: Value; init(_ v: Value) { value = v }; nonisolated deinit {} }
/// Something that goes on as long as it is kept.
private final class Job { var id: Identity?, task: Task<Void, Never>?; init() {}; deinit { task?.cancel() } }

/// Two views in the same place, of which one says how large both are.
struct Layered<Content: View, Extra: View>: Primitive {
    let content: Content, extra: Extra, alignment: Alignment, isInFront: Bool
    func _make(_ box: Box, _ ui: inout UI) {
        var s = box.holder, e = Style.fills()
        s.box.arrangement = .stack
        e.box.arrangement = .stack; e.box.justify = alignment.x; e.box.align = alignment.y
        e.box.isExtra = true; e.isWrapper = true
        ui.container(s) { ui in
            if isInFront { content.make(in: &ui) }
            ui.container(e) { extra.make(in: &$0) }
            if !isInFront { content.make(in: &ui) }
        }
    }
}
