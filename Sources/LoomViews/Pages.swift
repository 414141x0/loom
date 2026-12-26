// LoomViews/Pages.swift
// Pages, and what lies over them.

public import Loom
import LoomFlow
import LoomLayout

// MARK: - Over everything

extension View {
    /// Shows something next to it. It closes when something else is pressed.
    public func popover(_ name: String = "", isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        presenting(name, isPresented, isCentered: false, Style.padding(10).gap(6).radius(18).glass(.floating), content)
    }
    /// Shows something in the middle of the window.
    public func sheet(_ name: String = "", isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        let style = Style.padding(20).gap(12).radius(26).glass(.floating).minimum(width: 260).align(.center)
        return presenting(name, isPresented, isCentered: true, style, content)
    }
    private func presenting(
        _ name: String, _ isPresented: Binding<Bool>, isCentered: Bool, _ style: Style, _ over: @escaping () -> some View
    ) -> some View {
        made { view, box, ui in
            ui.container(box.holder) { ui in
                view.make(in: &ui)
                guard Scope.reading(&ui, { isPresented.wrappedValue }) else { return }
                ui.popover(name, style, isCentered: isCentered, close: Scope.action { isPresented.wrappedValue = false }) { $0.make(Box(), over) }
            }
        }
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
    /// What can be done with it, shown by the other button of the mouse or a finger that stays. Agents find it as `menu`.
    public func contextMenu(@ViewBuilder _ items: () -> some View) -> some View { ContextMenu(content: self, items: items()) }
}

/// A button with more buttons behind it.
public struct Menu<Content: View>: View {
    @State private var isOpen = false
    let title: String, content: Content
    public init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public var body: some View {
        Button(title + " ▾") { isOpen.toggle() }.popover(title, isPresented: $isOpen) { MenuItems(content: content, isOpen: $isOpen) }
    }
}
struct ContextMenu<Content: View, Items: View>: View {
    @State private var isOpen = false
    let content: Content, items: Items
    var body: some View {
        content.accessibilityAction(named: "menu") { isOpen = true }
            .popover("menu", isPresented: $isOpen) { MenuItems(content: items, isOpen: $isOpen) }
    }
}
/// A button in a menu closes it.
struct MenuItems<Content: View>: Primitive {
    let content: Content
    @Binding var isOpen: Bool
    func _make(_ box: Box, _ ui: inout UI) {
        let items = content.around { $0.done = { isOpen = false }; $0.look.button = .borderless }
        ui.column(Style.width(.fill).gap(2).align(.stretch)) { items.make(in: &$0) }
    }
}

// MARK: - Pages

struct Page { let title: String, content: () -> AnyView }

/// Something that stays as it is while it isn't shown: it is neither made again nor laid out nor painted.
struct Staying<Content: View>: Primitive {
    let isShown: Bool, fills: Bool, content: () -> Content
    init(isShown: Bool, fills: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.isShown = isShown; self.fills = fills; self.content = content
    }
    func _make(_ box: Box, _ ui: inout UI) {
        var s = box.holder
        if fills { s = s.fills(); s.box.arrangement = .stack; s.box.justify = .center }
        ui.page(isShown: isShown, s) { $0.make(Box(), content) }
    }
}

/// A page, from which links lead to others and back.
public struct NavigationStack<Root: View>: View {
    @State private var path: [Page] = []
    let root: Root
    public init(@ViewBuilder root: () -> Root) { self.root = root() }
    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !path.isEmpty { Button("‹ Back") { path.removeLast() }.keyboardShortcut(.command("[")) }
            // What is under a page stays as it was left.
            ForEach(0..<(path.count + 1)) { i in Staying(isShown: i == path.count) { if i == 0 { root } else { path[i - 1].content() } } }
        }
        .around { [$path] in $0.push = { $path.wrappedValue.append($0) } }
    }
}
/// Leads to another page.
public struct NavigationLink<Destination: View>: Primitive {
    let title: String, destination: () -> Destination
    public init(_ title: String, @ViewBuilder destination: @escaping () -> Destination) { self.title = title; self.destination = destination }
    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around, page = Page(title: title) { AnyView(destination()) }, t = ui.theme
        let own = Style.width(.fill).padding(8, 6).radius(10).hover(t.hover).pressed(t.press)
        ui.pressable(title, box.layers.isEmpty ? own : box.holder, { ui in
            ui.row(.width(.fill)) { ui in
                ui.text(title, around.look.text); ui.spacer(); ui.text("›", TextLook.body.secondary)
            }
        }, action: Scope.action { around.push?(page) })
    }
}

/// A page of a ``TabView``.
public struct Tab {
    let title: String, content: () -> AnyView
    public init(_ title: String, @ViewBuilder content: @escaping () -> some View) { self.title = title; self.content = { AnyView(content()) } }
}
@resultBuilder public enum TabBuilder { public static func buildBlock(_ t: Tab...) -> [Tab] { t } }

/// Several pages, of which one is shown. The bar floats over it where there is little room, and frosts what goes by under it.
///
/// A page is made when it is shown for the first time. While another one is shown, it stays as it is and costs nothing.
public struct TabView: View {
    @State private var selected = 0
    @Environment({ $0.isNarrow }) private var isNarrow
    let tabs: [Tab]
    public init(@TabBuilder tabs: () -> [Tab]) { self.tabs = tabs() }

    private var bar: some View {
        var choices = Choices(Array(tabs.indices), isOn: { $0 == selected }, name: { tabs[$0].title }) { selected = $0 }
        choices.spacing = 5
        return choices.glass(.floating, radius: 21).accessibilityLabel("Tabs").padding(10)
    }
    private var page: some View { ZStack { ForEach(tabs.indices) { i in Staying(isShown: i == selected, fills: true) { tabs[i].content() } } } }
    public var body: some View {
        if isNarrow { ZStack(alignment: .bottom) { page.around { $0.look.room = 64 }; bar } } else { VStack(spacing: 0) { bar; page } }
    }
}
