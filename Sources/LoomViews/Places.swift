// LoomViews/Places.swift
// Pages, and what lies over them.

public import Loom
import LoomFlow
import LoomLayout

// MARK: - Over everything

/// Something that is shown over a view while `isPresented` is `true`.
struct Presented<Content: View, Over: View>: Primitive {
    let content: Content, isPresented: Binding<Bool>, name: String, isCentered: Bool, over: () -> Over
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        let around = Scope.around, b = view.isPresented
        ui.container(.none, box.holder, "", 1, 22) { ui in
            Content._make(view.content, Box(), &ui)
            guard Scope.reading(&ui, { b.wrappedValue }) else { return }
            let s = view.isCentered ? Style.padding(20).gap(12).radius(26).glass(.floating).minimum(width: 260).align(.center) : Style.padding(10).gap(6).radius(18).glass(.floating)
            ui.popover(view.name, s, isCentered: view.isCentered, line: 1, column: 23, close: { Scope.act(&$0) { b.wrappedValue = false } }) { ui in
                Scope.within(around) { let v = Scope.reading(&ui, view.over); Over._make(v, Box(), &ui) }
            }
        }
    }
}

extension View {
    /// Shows something next to it. It closes when something else is pressed.
    public func popover(_ name: String = "", isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        Presented(content: self, isPresented: isPresented, name: name, isCentered: false, over: content)
    }
    /// Shows something in the middle of the window.
    public func sheet(_ name: String = "", isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        Presented(content: self, isPresented: isPresented, name: name, isCentered: true, over: content)
    }
    /// Asks something. The buttons in `actions` close it.
    public func alert(_ title: String, isPresented: Binding<Bool>, message: String = "", @ViewBuilder actions: @escaping () -> some View) -> some View {
        sheet(title, isPresented: isPresented) {
            Text(title).font(.heading)
            if !message.isEmpty { Text(message).secondary() }
            HStack { actions() }
        }
    }
    /// A title over a page.
    public func navigationTitle(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(title).font(.title).padding(.horizontal, 4); self }
    }
}

// MARK: - Menus

/// Something in a menu closes it when it has done what it does.
struct Closing<Content: View>: Primitive {
    let content: Content, close: () -> Void
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        var a = Scope.around
        a.done = view.close; a.look.button = .borderless
        Scope.within(a) { ui.column(Style.width(.fill).gap(2).align(.stretch), line: 1, column: 27) { Content._make(view.content, Box(), &$0) } }
    }
}
/// A button with more buttons behind it.
public struct Menu<Content: View>: View {
    @State private var isOpen = false
    let title: String, content: Content
    public init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public var body: some View {
        let isOpen = $isOpen
        Button(title + " ▾") { isOpen.wrappedValue.toggle() }.popover(title, isPresented: isOpen) { Closing(content: content) { isOpen.wrappedValue = false } }
    }
}
struct ContextMenu<Content: View, Items: View>: View {
    @State private var isOpen = false
    let content: Content, items: Items
    var body: some View {
        let isOpen = $isOpen
        Named(name: "menu", content: content) { isOpen.wrappedValue = true }.popover("menu", isPresented: isOpen) { Closing(content: items) { isOpen.wrappedValue = false } }
    }
}
/// Something that can be done with a view without a button for it.
struct Named<Content: View>: Primitive {
    let name: String, content: Content, action: () -> Void
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        ui.container(.group, box.holder, "", 1, 28) { ui in ui.action(view.name) { Scope.act(&$0, view.action) }; Content._make(view.content, Box(), &ui) }
    }
}
extension View {
    /// What can be done with it, shown by the other button of the mouse or a finger that stays. Agents find it as `menu`.
    public func contextMenu(@ViewBuilder _ items: () -> some View) -> some View { ContextMenu(content: self, items: items()) }
    /// Something agents and VoiceOver can do with it, by its name.
    public func accessibilityAction(named name: String, _ action: @escaping () -> Void) -> some View { Named(name: name, content: self, action: action) }
}

// MARK: - Pages

public struct Page { let title: String, content: () -> AnyView }

/// A page, from which links lead to others and back.
public struct NavigationStack<Root: View>: View {
    @State private var path: [Page] = []
    let root: Root
    public init(@ViewBuilder root: () -> Root) { self.root = root() }
    public var body: some View {
        let path = $path
        VStack(alignment: .leading, spacing: 10) {
            if !self.path.isEmpty {
                Button("‹ Back") { path.wrappedValue.removeLast() }.keyboardShortcut(.command("["))
            }
            // What is under a page stays as it was left.
            ForEach(0..<(self.path.count + 1)) { i in Staying(isShown: i == self.path.count) { if i == 0 { root } else { self.path[i - 1].content() } } }
        }
        .modified(.around { $0.push = { path.wrappedValue.append($0) } })
    }
}
/// Leads to another page.
public struct NavigationLink<Destination: View>: Primitive {
    let title: String, destination: () -> Destination
    public init(_ title: String, @ViewBuilder destination: @escaping () -> Destination) { self.title = title; self.destination = destination }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        let push = Scope.around.push, page = Page(title: view.title) { AnyView(view.destination()) }, t = ui.theme
        ui.pressable(view.title, box.isEmpty ? Style.width(.fill).padding(8, 6).radius(10).hover(t.hover).pressed(t.press) : box.holder, line: 1, column: 24, { ui in
            ui.row(.width(.fill), line: 1, column: 1) { ui in
                ui.text(view.title, Scope.around.look.text, line: 1, column: 1); ui.spacer(line: 1, column: 2); ui.text("›", TextLook.body.secondary, line: 1, column: 3)
            }
        }, action: { Scope.act(&$0) { push?(page) } })
    }
}

public struct Tab {
    let title: String, content: () -> AnyView
    public init(_ title: String, @ViewBuilder content: @escaping () -> some View) { self.title = title; self.content = { AnyView(content()) } }
}
@resultBuilder public enum TabBuilder { public static func buildBlock(_ t: Tab...) -> [Tab] { t } }

/// Several pages, of which one is shown. The bar floats over it where there is little room, and frosts what goes by under it.
///
/// A page is made when it is shown for the first time. While another one is shown it stays as it is, and is neither laid out nor painted.
public struct TabView: View {
    @State private var selected = 0
    @Environment(\.isNarrow) private var isNarrow
    let tabs: [Tab]
    public init(@TabBuilder tabs: () -> [Tab]) { self.tabs = tabs() }

    private var bar: some View {
        HStack(spacing: 2) { ForEach(tabs.indices, id: \.self) { i in Choice(name: tabs[i].title, isOn: i == selected) { selected = i } } }.padding(5).glass(.floating, radius: 21).accessibilityLabel("Tabs").padding(10)
    }
    private var page: some View { ZStack { ForEach(tabs.indices) { i in Staying(isShown: i == selected, fills: true) { tabs[i].content() } } } }
    public var body: some View {
        if isNarrow { ZStack(alignment: .bottom) { page.modified(.around { $0.look.room = 64 }); bar } } else { VStack(spacing: 0) { bar; page } }
    }
}

/// Something that stays as it is while it isn't shown.
struct Staying<Content: View>: Primitive {
    let isShown: Bool, fills: Bool, content: () -> Content
    init(isShown: Bool, fills: Bool = false, @ViewBuilder content: @escaping () -> Content) { self.isShown = isShown; self.fills = fills; self.content = content }
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        var s = box.holder
        if view.fills { s = s.fills(); s.box.arrangement = .stack; s.box.justify = .center }
        ui.page(isShown: view.isShown, s, line: 1, column: 26) { ui in let v = Scope.reading(&ui, view.content); Content._make(v, Box(), &ui) }
    }
}

/// Makes a view another one when `id` is.
struct Identified<Content: View>: Primitive {
    let content: Content, id: AnyHashable
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { ui.with(id: view.id) { Content._make(view.content, box, &$0) } }
}
extension View {
    /// Tells it apart from the one that was in the same place before. With another `id`, it starts anew.
    public func id(_ id: some Hashable) -> some View { Identified(content: self, id: AnyHashable(id)) }
}
