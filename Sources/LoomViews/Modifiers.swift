// LoomViews/Modifiers.swift
// What views can be changed with.

public import Loom
import LoomFlow
import LoomLayout

public struct Modified<Content: View>: Primitive {
    enum Change {
        case padding(Edges), glass(Glass, Float), fill(Color, Color?, Float), opacity(Float), moves(Spring), offset(Float, Float), rounded(Float), border(Color, Float, Float)
        case around((inout Around) -> Void), disabled(Bool), name(String), tapped(() -> Void)
    }
    let content: Content, change: Change

    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        // Within one element, glass is around the padding. The other way round takes two.
        func fits(_ has: Bool) -> Bool { !box.hasPadding && !has }
        func pass(_ isFitting: Bool, _ change: (inout Box) -> Void) {
            if !isFitting { return ui.container(.none, box.holder, "", 3, 1) { Self._make(view, Box(), &$0) } }
            var b = box
            change(&b)
            Content._make(view.content, b, &ui)
        }
        switch view.change {
        case .padding(let e): pass(fits(false)) { $0.style = $0.style.padding(e); $0.hasPadding = true }
        case .glass(let g, let r): pass(fits(box.hasGlass || box.hasFill)) { $0.style = $0.style.glass(g).radius(r); $0.hasGlass = true }
        case .fill(let c, let below, let r): pass(fits(box.hasGlass || box.hasFill)) { $0.style = (below.map { [s = $0.style] in s.fill(c, $0) } ?? $0.style.fill(c)).radius(r); $0.hasFill = true }
        case .border(let c, let w, let r): pass(fits(box.hasGlass || box.hasFill)) { $0.style = $0.style.border(c, w).radius(r); $0.hasFill = true }
        // Only what is in an element is cut off, so that it takes one around it.
        case .rounded(let r): apart(box, &ui) { ui in ui.container(.none, Box().holder.clipped().radius(r), "", 3, 2) { Content._make(view.content, Box(), &$0) } }
        case .opacity(let v): pass(box.isOpen && !box.hasOpacity) { $0.style = $0.style.opacity(v); $0.hasOpacity = true }
        case .moves(let s): pass(box.isOpen && !box.hasMotion) { $0.style = $0.style.moves(s); $0.hasMotion = true }
        case .offset(let x, let y): pass(box.isOpen && !box.hasShift) { $0.style = $0.style.shift(x, y); $0.hasShift = true }
        case .around(let f):
            var a = Scope.around
            f(&a)
            Scope.within(a) { Content._make(view.content, box, &ui) }
        case .disabled(let isOff): ui.enabled(!isOff) { Content._make(view.content, box, &$0) }
        case .name(let s): ui.container(.group, box.holder, s, 1, 18) { Content._make(view.content, Box(), &$0) }
        case .tapped(let action): apart(box, &ui) { ui in ui.pressable("", box.isEmpty ? box.holder : .plain, line: 1, column: 19, { Content._make(view.content, Box(), &$0) }, action: { Scope.act(&$0, action) }) }
        }
    }
}

/// Gives a view a size, or limits to it.
public struct Framed<Content: View>: Primitive {
    let content: Content, alignment: Alignment
    var width: Float?, height: Float?, least = SIMD2<Float>(0, 0), most: SIMD2<Float>?
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        if box.hasPadding { return apart(box, &ui) { Self._make(view, Box(), &$0) } }
        var s = box.holder
        s.box.arrangement = .stack
        s.box.justify = view.alignment.x; s.box.align = view.alignment.y
        s.box.minimum = view.least
        if let w = view.width { s.box.width = .points(w) }
        if let h = view.height { s.box.height = .points(h) }
        // Up to its limit, it takes what there is.
        if let m = view.most { if m.x >= 0 { s.box.width = .fill; s.box.maximum.x = m.x }; if m.y >= 0 { s.box.height = .fill; s.box.maximum.y = m.y } }
        ui.container(.none, s, "", 1, 20) { Content._make(view.content, Box(), &$0) }
    }
}

public struct EdgeSet: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let top = EdgeSet(rawValue: 1), leading = EdgeSet(rawValue: 2), bottom = EdgeSet(rawValue: 4), trailing = EdgeSet(rawValue: 8)
    public static let horizontal: EdgeSet = [.leading, .trailing], vertical: EdgeSet = [.top, .bottom], all: EdgeSet = [.horizontal, .vertical]
}

extension View {
    func modified(_ c: Modified<Self>.Change) -> Modified<Self> { Modified(content: self, change: c) }

    // MARK: Room

    public func padding(_ length: Float = 16) -> some View { padding(.all, length) }
    public func padding(_ edges: EdgeSet, _ length: Float = 16) -> some View {
        func at(_ e: EdgeSet) -> Float { edges.contains(e) ? length : 0 }
        return modified(.padding(Edges(start: at(.leading), top: at(.top), end: at(.trailing), bottom: at(.bottom))))
    }
    public func frame(width: Float? = nil, height: Float? = nil, alignment: Alignment = .center) -> some View { Framed(content: self, alignment: alignment, width: width, height: height) }
    public func frame(minWidth: Float = 0, maxWidth: Float? = nil, minHeight: Float = 0, maxHeight: Float? = nil, alignment: Alignment = .center) -> some View {
        Framed(content: self, alignment: alignment, least: SIMD2(minWidth, minHeight), most: SIMD2(maxWidth ?? -1, maxHeight ?? -1))
    }

    // MARK: Look

    /// Lays it on a sheet of glass. Over something else, that frosts by itself.
    public func glass(_ glass: Glass = .sheet, radius: Float = 18) -> some View { modified(.glass(glass, radius)) }
    public func glass(_ color: Color, radius: Float = 18) -> some View { modified(.glass(Glass(color, depth: 0.5, frost: 0.4), radius)) }
    public func background(_ color: Color, radius: Float = 0) -> some View { modified(.fill(color, nil, radius)) }
    /// From one colour at the top to another at the bottom.
    public func background(_ top: Color, _ bottom: Color, radius: Float = 0) -> some View { modified(.fill(top, bottom, radius)) }
    public func border(_ color: Color, width: Float = 1, radius: Float = 0) -> some View { modified(.border(color, width, radius)) }
    /// Cuts off its corners, and everything that is outside.
    public func cornerRadius(_ radius: Float) -> some View { modified(.rounded(radius)) }
    public func opacity(_ v: Double) -> some View { modified(.opacity(Float(v))) }
    /// Moves it from where it belongs. The others don't make room for it.
    public func offset(x: Float = 0, y: Float = 0) -> some View { modified(.offset(x, y)) }
    /// Lets it glide to where it belongs when that is somewhere else than before, and fade when its opacity is another.
    public func moves(_ spring: Spring = .smooth) -> some View { modified(.moves(spring)) }

    // MARK: For all that is in it

    public func font(_ look: TextLook) -> some View { modified(.around { $0.look.text = look }) }
    public func foregroundStyle(_ color: Color) -> some View { modified(.around { $0.look.color = color }) }
    public func buttonStyle(_ kind: UI.ButtonKind) -> some View { modified(.around { $0.look.button = kind }) }
    public func disabled(_ isOff: Bool = true) -> some View { modified(.disabled(isOff)) }
    /// Presses the buttons in it with keys, by default with the command key.
    public func keyboardShortcut(_ key: KeyChord) -> some View { modified(.around { $0.key = key }) }
    /// What it is, for those who can't see it, and for agents.
    public func accessibilityLabel(_ label: String) -> some View { modified(.name(label)) }

    // MARK: Events

    public func onTapGesture(perform action: @escaping () -> Void) -> some View { modified(.tapped(action)) }
    /// Begins something when it appears, or when `id` is another one, and cancels it when it goes away.
    public func task(id: some Hashable = 0, _ body: @escaping @MainActor () async -> Void) -> some View { Busy(content: self, id: AnyHashable(id), body: body) }
    public func onAppear(perform action: @escaping () -> Void) -> some View { task { action() } }
}

/// Runs something as long as a view is there.
struct Busy<Content: View>: Primitive {
    final class Job { var id: AnyHashable?, task: Task<Void, Never>?; deinit { task?.cancel() } }
    let content: Content, id: AnyHashable
    let run: @MainActor () async -> Void
    init(content: Content, id: AnyHashable, body: @escaping @MainActor () async -> Void) { self.content = content; self.id = id; run = body }
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        ui.container(.none, box.holder, "", 1, 21) { ui in
            let job = ui.state(Job(), line: 0, column: 1).value
            if job.id != view.id {
                job.task?.cancel()
                let run = view.run
                job.id = view.id; job.task = Task { await run() }
            }
            Content._make(view.content, Box(), &ui)
        }
    }
}
