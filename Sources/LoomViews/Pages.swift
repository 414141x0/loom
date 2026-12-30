// LoomViews/Pages.swift
// Pages, and what lies over them.

public import Loom
import LoomFlow
import LoomLayout
public import VectorSymbols

// MARK: - Over everything

/// How high a sheet at the lower edge is.
public enum SheetHeight: Sendable {
    /// As high as what is in it.
    case fitted
    /// A part of the window.
    case part(Float)
}

extension View {
    /// Shows something next to it, that grows out of it. It closes when something else is pressed.
    public func popover(_ name: String = "", isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        presenting(name, isPresented, .below, Style.padding(6).gap(6).radius(.card).glass(.floating), content)
    }
    /// Shows something that wants all attention: in the middle, or at the lower edge where there is little room. There, it can be pulled away.
    public func sheet(
        _ name: String = "", isPresented: Binding<Bool>, height: SheetHeight = .fitted, @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        Presenting(content: self, name: name, height: height, isPresented: isPresented, over: content)
    }
    /// Shows something at the side where reading ends, for what goes with the rest and not over it.
    public func inspector(_ name: String = "", isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        presenting(name, isPresented, .trailing, Style.padding(18).gap(12).radius(0).glass(.floating).width(320).height(.part(1)), content)
    }
    fileprivate func presenting(_ name: String, _ isPresented: Binding<Bool>, _ place: OverlayPlace, _ style: Style, @ViewBuilder _ over: @escaping () -> some View) -> some View {
        made { view, box, ui in
            ui.container(box.holder) { ui in
                view.make(in: &ui)
                guard Scope.reading(&ui, { isPresented.wrappedValue }) else { return }
                ui.popover(name, style, at: place, close: Scope.action { isPresented.wrappedValue = false }) { $0.make(Box(), over) }
            }
        }
    }
    /// Asks something. The buttons in `actions` close it. Ask only what can't be taken back: everything else is better undone.
    public func alert(_ title: String, isPresented: Binding<Bool>, message: String = "", @ViewBuilder actions: @escaping () -> some View) -> some View {
        let style = Style.padding(20).gap(12).radius(.sheet).glass(.floating).minimum(width: 260).maximum(width: 380).align(.center)
        return presenting(title, isPresented, .center, style) {
            Text(title).font(.heading)
            if !message.isEmpty { Text(message).secondary() }
            HStack { actions() }.around { $0.done = { isPresented.wrappedValue = false } }
        }
    }
    /// A title over a page.
    public func navigationTitle(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(title).font(.title).padding(.horizontal, 4); self }
    }
    /// What can be done with it, shown by the other button of the mouse or a finger that stays. Agents find it as `menu`.
    public func contextMenu(@ViewBuilder _ items: () -> some View) -> some View { ContextMenu(content: self, items: items()) }
}

private struct Presenting<Content: View, Over: View>: View {
    let content: Content, name: String, height: SheetHeight
    @Binding var isPresented: Bool
    let over: () -> Over
    @Environment({ $0.isNarrow }) private var isNarrow
    var body: some View {
        if isNarrow { content.presenting(name, $isPresented, .bottom, Style.width(.part(1)).align(.stretch), { Drawer(height: height, isPresented: $isPresented, content: over) }) }
        else { content.presenting(name, $isPresented, .center, Style.padding(20).gap(12).radius(.sheet).glass(.floating).minimum(width: 260).align(.center), over) }
    }
}
/// A sheet at the lower edge, which follows the finger that pulls at it.
private struct Drawer<Content: View>: Primitive {
    let height: SheetHeight
    @Binding var isPresented: Bool
    let content: () -> Content
    func _make(_ box: Box, _ ui: inout UI) {
        let pulled = ui.state(Float(0)), y = ui[pulled]
        var s = Style.width(.fill).glass(.floating).radius(.sheet).padding(Edges(start: 18, top: 0, end: 18, bottom: 28)).align(.stretch).offset(0, y).moves(.smooth)
        if case .part(let k) = height { s = s.height(.points(ui.height * k)) }
        let close = Scope.action { isPresented = false }
        ui.container(s) { ui in
            ui.onDrag { d, e in
                // Down it follows the finger. Up there is nothing to see, and it gives only a little.
                e[pulled] = d.dy > 0 ? d.dy : -14 * (1 - 1 / (1 - d.dy / 80))
                if d.phase == .ended { if d.predictedTranslation.y > d.height / 2 { close(&e) } else { e[pulled] = 0 } }
            }
            ui.container(Style.width(.fill).padding(0, 8).align(.center)) { $0.container(Style.size(36, 5).radius(2.5).fill($0.theme.text.opacity(0.25))) { _ in } }
            ui.make(Box(), content)
        }
    }
}

// MARK: - Menus

/// A button with more buttons behind it. In another menu, it opens next to it.
///
///     Menu("Share", symbol: .share) { Button("Copy link", symbol: .link) { … } }
public struct Menu<Content: View>: View {
    @State private var isOpen = false
    @Environment({ _ in Scope.around.isInMenu }) private var isInMenu
    let title: String, symbol: Symbol?, content: Content
    /// - Parameter symbol: Is shown instead of the title, which is said to those who can't see it.
    public init(_ title: String, symbol: Symbol? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.symbol = symbol; self.content = content() }
    public var body: some View {
        if isInMenu {
            MenuRow(title: title, symbol: symbol, isOpen: isOpen) { isOpen = true }
                .presenting(title, $isOpen, .beside, .menu, { MenuItems(content: content, isOpen: $isOpen) })
        } else {
            Button(title, action: { isOpen.toggle() }) {
                if let symbol { Image(symbol) } else { HStack(spacing: 5) { Text(title).fontWeight(500); Image(.chevronDown).symbolStyle(.symbol(11).bold) } }
            }
            .presenting(title, $isOpen, .below, .menu) { MenuItems(content: content, isOpen: $isOpen) }
        }
    }
}
/// What opens a submenu. It opens when the pointer rests there, and stays open on the way into it.
private struct MenuRow: Primitive {
    let title: String, symbol: Symbol?, isOpen: Bool, open: () -> Void
    func _make(_ box: Box, _ ui: inout UI) {
        let t = ui.theme, s = Style.width(.fill).padding(9, 5).radius(.concentric).gap(8).hover(t.hover).pressed(t.press).arranged(.row, align: .center), act = Scope.action(open)
        ui.pressable(title, isOpen ? s.fill(t.hover) : s, { ui in
            ui.onHover { isOver, e in if isOver { act(&e) } }
            if let symbol { ui.symbol(symbol, .symbol(16)) }
            ui.text(title, TextLook.body.lines(1)); ui.spacer(); ui.symbol(.chevronForward, .symbol(11).bold)
        }, action: act)
    }
}
struct ContextMenu<Content: View, Items: View>: View {
    @State private var isOpen = false
    let content: Content, items: Items
    var body: some View {
        content.accessibilityAction(named: "menu") { isOpen = true }
            .presenting("menu", $isOpen, .pointer, .menu) { MenuItems(content: items, isOpen: $isOpen) }
    }
}
/// A button in a menu closes it, and all menus it is in.
struct MenuItems<Content: View>: Primitive {
    let content: Content
    @Binding var isOpen: Bool
    func _make(_ box: Box, _ ui: inout UI) {
        let outer = Scope.around.isInMenu ? Scope.around.done : nil
        let items = content.around { $0.done = { isOpen = false; outer?() }; $0.isInMenu = true; $0.look.button = .borderless }
        ui.column(Style.width(.fill).minimum(width: 150).gap(1).align(.stretch)) { items.make(in: &$0) }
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
            if !path.isEmpty {
                Button(path.count > 1 ? path[path.count - 2].title : "Back", symbol: .chevronBack) { path.removeLast() }
                    .buttonStyle(.borderless).keyboardShortcut(.command("[")).transition(.offset(x: 12).combined(with: .opacity))
            }
            // What is under a page stays as it was left.
            ForEach(0..<(path.count + 1)) { i in
                Staying(isShown: i == path.count) { if i == 0 { root } else { path[i - 1].content() } }
                    .transition(i == 0 ? .opacity : .offset(x: 48).combined(with: .opacity).animation(.spring(duration: 0.32)))
            }
        }
        .around { [$path] in $0.push = { $path.wrappedValue.append($0) } }
    }
}

/// Leads to another page. By itself, it is a row with an arrow. With a `label`, it is whatever that is.
public struct NavigationLink<Destination: View, Label: View>: Primitive {
    let title: String, symbol: Symbol?, destination: () -> Destination, label: Label?
    /// - Parameter title: What the page is called, also for those who can't see the label.
    public init(_ title: String, @ViewBuilder destination: @escaping () -> Destination, @ViewBuilder label: () -> Label) {
        self.title = title; symbol = nil; self.destination = destination; self.label = label()
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around, page = Page(title: title) { AnyView(destination()) }, t = ui.theme
        if let label {
            return ui.pressable(title, box.holder, { $0.make(Box()) { label } }, action: Scope.action { around.push?(page) })
        }
        let own = Style.width(.fill).padding(8, 6).radius(.control).hover(t.hover).pressed(t.press)
        ui.pressable(title, box.layers.isEmpty ? own : box.holder, { ui in
            ui.row(.width(.fill).gap(8)) { ui in
                if let symbol { ui.symbol(symbol, .symbol(16)) }
                ui.text(title, around.look.text); ui.spacer(); ui.symbol(.chevronForward, .symbol(11).bold.color(t.secondary))
            }
        }, action: Scope.action { around.push?(page) })
    }
}
extension NavigationLink where Label == EmptyView {
    public init(_ title: String, symbol: Symbol? = nil, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title; self.symbol = symbol; self.destination = destination; label = nil
    }
}

/// A page of a ``TabView``.
public struct Tab {
    let title: String, symbol: Symbol?, badge: Int, content: () -> AnyView
    var isChosen: (() -> Bool)?, choose: () -> Void = {}
    /// - Parameter badge: How much is new there.
    public init(_ title: String, symbol: Symbol? = nil, badge: Int = 0, @ViewBuilder content: @escaping () -> some View) {
        self.title = title; self.symbol = symbol; self.badge = badge; self.content = { AnyView(content()) }
    }
    /// One that is shown while `selection` is `value`, so that the program can go there, too.
    public init<Value: Hashable>(_ title: String, symbol: Symbol? = nil, value: Value, badge: Int = 0, selection: Binding<Value?>, @ViewBuilder content: @escaping () -> some View) {
        self.init(title, symbol: symbol, badge: badge, content: content)
        isChosen = { selection.wrappedValue == value }; choose = { selection.wrappedValue = value }
    }
}
@resultBuilder public enum TabBuilder { public static func buildBlock(_ t: Tab...) -> [Tab] { t } }

/// Several pages, of which one is shown. The bar floats over it where there is little room, and frosts what goes by under it.
///
/// A page is made when it is shown for the first time. While another one is shown, it stays as it is and costs nothing.
public struct TabView: View {
    @State private var last = 0
    @Environment({ $0.isNarrow }) private var isNarrow
    @Environment({ $0.hasKeyboard }) private var isWriting
    let tabs: [Tab]
    private var selected: Int { tabs.firstIndex { $0.isChosen?() ?? false } ?? last }
    public init(@TabBuilder tabs: () -> [Tab]) { self.tabs = tabs() }

    private var bar: some View {
        // Under a thumb, it reaches the edges of the screen: nothing can be pressed beside it by mistake.
        Choices(tabs.map { Choices.Option(name: $0.title, symbol: $0.symbol, badge: $0.badge) }, selected: selected, padding: 4, radius: isNarrow ? 0 : .card, isTall: isNarrow, glass: .floating) { last = $0; tabs[$0].choose() }
            .group("Tabs").padding(isNarrow ? 0 : 10)
    }
    private var page: some View { ZStack { ForEach(tabs.indices) { i in Staying(isShown: i == selected, fills: true) { tabs[i].content() } } } }
    public var body: some View {
        if isNarrow { ZStack(alignment: .bottom) { page.around { $0.look.room = isWriting ? 0 : 58 }; if !isWriting { bar } } } else { VStack(spacing: 0) { bar; page } }
    }
}

/// A list of places at the side, and what is at the one that was chosen.
///
/// Where there is little room, there is one of both at a time. Which one, `selection` says: `nil` is the list. What is shown stays the same
/// when a window gets wider or narrower.
public struct NavigationSplitView<Value: Hashable, Sidebar: View, Detail: View>: View {
    @Binding var selection: Value?
    @State private var isHidden = false
    @Environment({ $0.isNarrow }) private var isNarrow
    let sidebar: Sidebar, detail: (Value) -> Detail
    /// - Parameter detail: Is asked again for each value. As long as nothing is chosen, there is nothing on that side.
    public init(selection: Binding<Value?>, @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: @escaping (Value) -> Detail) {
        _selection = selection; self.sidebar = sidebar(); self.detail = detail
    }
    public var body: some View {
        if isNarrow {
            ZStack(alignment: .topLeading) {
                Staying(isShown: selection == nil, fills: true) { ScrollView { sidebar.padding(12) } }
                if let selection {
                    VStack(alignment: .leading, spacing: 0) {
                        Button("Back", symbol: .chevronBack) { self.selection = nil }.buttonStyle(.borderless).keyboardShortcut(.command("[")).padding(8)
                        detail(selection)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.offset(x: 60).combined(with: .opacity).animation(.spring(duration: 0.32)))
                }
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                if !isHidden {
                    ScrollView("Sidebar") { sidebar.padding(8) }.frame(width: 220).styled(.surface) { $0.glass().bleeds() }
                        .transition(.move(.leading).combined(with: .opacity))
                }
                ZStack(alignment: .topLeading) {
                    if let selection { detail(selection).id(selection).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) }
                }
                .animation()
            }
            // It can always be brought back, also when there is nothing of it to see.
            .wrapped { $0.command("Show or hide the sidebar", key: .command("s", .option), action: Scope.action { isHidden.toggle() }) }
        }
    }
}
/// A place in a sidebar.
public struct SidebarItem<Value: Hashable>: Primitive {
    let title: String, symbol: Symbol, value: Value, badge: Int
    @Binding var selection: Value?
    public init(_ title: String, symbol: Symbol, value: Value, badge: Int = 0, selection: Binding<Value?>) {
        self.title = title; self.symbol = symbol; self.value = value; self.badge = badge; _selection = selection
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let isOn = Scope.reading(&ui) { selection == value }, t = ui.theme
        let s = Style.width(.fill).padding(9, 7).radius(.concentric).gap(9).hover(t.hover).pressed(t.press).arranged(.row, align: .center)
        ui.pressable(title, isOn ? s.fill(t.accent.opacity(t.isLight ? 0.34 : 0.16)) : s, isSelected: isOn, { ui in
            ui.symbol(symbol, .symbol(17).color(isOn ? t.accentText : nil).weight(isOn ? 650 : 500))
            ui.text(title, isOn ? TextLook.body.bold.lines(1) : TextLook.body.lines(1)); ui.spacer()
            if badge > 0 { ui.text("\(badge)", TextLook.caption.secondary.tabular) }
        }, action: Scope.action { selection = value })
    }
}
