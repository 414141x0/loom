// LoomViews/Arranging.swift
// Views that arrange others.

public import Loom
import LoomFoundation
import LoomLayout

/// Where narrower views go in a column.
public enum HorizontalAlignment: Sendable { case leading, center, trailing }
/// Where lower views go in a row.
public enum VerticalAlignment: Sendable { case top, center, bottom, firstTextBaseline }
/// Where smaller views go in a room, in both directions.
public struct Alignment: Equatable, Sendable {
    var x: LoomLayout.Alignment, y: LoomLayout.Alignment
    public static let center = Alignment(x: .center, y: .center), leading = Alignment(x: .start, y: .center), trailing = Alignment(x: .end, y: .center)
    public static let top = Alignment(x: .center, y: .start), bottom = Alignment(x: .center, y: .end)
    public static let topLeading = Alignment(x: .start, y: .start), topTrailing = Alignment(x: .end, y: .start)
    public static let bottomLeading = Alignment(x: .start, y: .end), bottomTrailing = Alignment(x: .end, y: .end)
}

extension View {
    /// Makes an element in which the view is arranged.
    func arranged(_ a: Arrangement, _ box: Box, _ ui: inout UI, _ change: (inout Style) -> Void) {
        var s = box.holder
        s.box.arrangement = a
        change(&s)
        ui.container(s) { make(in: &$0) }
    }
}

/// One below the other.
public struct VStack<Content: View>: Primitive {
    let alignment: LoomLayout.Alignment, spacing: Float, content: Content
    public init(alignment: HorizontalAlignment = .center, spacing: Float = 8, @ViewBuilder content: () -> Content) {
        self.alignment = switch alignment { case .leading: .start; case .center: .center; case .trailing: .end }
        self.spacing = spacing; self.content = content()
    }
    public func _make(_ box: Box, _ ui: inout UI) { content.arranged(.column, box, &ui) { $0.box.gap = spacing; $0.box.align = alignment } }
}
/// One after another, along the line of reading.
public struct HStack<Content: View>: Primitive {
    let alignment: LoomLayout.Alignment, spacing: Float, content: Content
    public init(alignment: VerticalAlignment = .center, spacing: Float = 8, @ViewBuilder content: () -> Content) {
        self.alignment = switch alignment { case .top: .start; case .center: .center; case .bottom: .end; case .firstTextBaseline: .baseline }
        self.spacing = spacing; self.content = content()
    }
    public func _make(_ box: Box, _ ui: inout UI) { content.arranged(.row, box, &ui) { $0.box.gap = spacing; $0.box.align = alignment } }
}
/// One over the other. Glass that isn't the lowest frosts what is behind it.
public struct ZStack<Content: View>: Primitive {
    let alignment: Alignment, content: Content
    public init(alignment: Alignment = .center, @ViewBuilder content: () -> Content) { self.alignment = alignment; self.content = content() }
    public func _make(_ box: Box, _ ui: inout UI) {
        content.arranged(.stack, box, &ui) { $0.box.justify = alignment.x; $0.box.align = alignment.y }
    }
}
/// In columns of the same width, as many as there is room for.
public struct Grid<Content: View>: Primitive {
    let width: Float, spacing: Float, content: Content
    public init(columnWidth: Float, spacing: Float = 8, @ViewBuilder content: () -> Content) {
        width = columnWidth; self.spacing = spacing; self.content = content()
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        content.arranged(.grid, box, &ui) { $0 = $0.gap(spacing).width(.fill).align(.stretch); $0.box.columnWidth = width }
    }
}
/// Along the line of reading, in as many lines as it takes.
public struct Flow<Content: View>: Primitive {
    let spacing: Float, content: Content
    public init(spacing: Float = 8, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }
    public func _make(_ box: Box, _ ui: inout UI) { content.arranged(.flow, box, &ui) { $0 = $0.gap(spacing) } }
}

/// Glass in it is of one liquid: where two pieces come nearer than `spacing`, they run together, and their colours mix as paint does.
public struct GlassGroup<Content: View>: Primitive {
    let spacing: Float, content: Content
    public init(spacing: Float = 10, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }
    public func _make(_ box: Box, _ ui: inout UI) {
        ui.apart(box) { content.arranged(.column, Box(), &$0) { $0 = $0.merges(spacing); $0.isWrapper = false } }
    }
}

/// Views that are taken as one. Modifiers go to each of them.
public struct Group<Content: View>: Primitive {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public func _make(_ box: Box, _ ui: inout UI) { content._make(box, &ui) }
}
/// Things that belong together, on a sheet of glass and under a name.
public struct Section<Content: View>: Primitive {
    let title: String, content: Content
    public init(_ title: String = "", @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public func _make(_ box: Box, _ ui: inout UI) {
        ui.apart(box) { ui in
            ui.container(Style.width(.fill).gap(6).align(.stretch), title.isEmpty ? .none : .group, title) { ui in
                if !title.isEmpty { ui.text(title, TextLook.caption.secondary.bold, .padding(12, 0)) }
                ui.container(Style.padding(14).gap(10).radius(18).glass().align(.stretch)) { content.make(in: &$0) }
            }
        }
    }
}

/// Takes the room that the others in a row or column leave.
public struct Spacer: Primitive {
    let least: Float
    public init(minLength: Float = 0) { least = minLength }
    public func _make(_ box: Box, _ ui: inout UI) {
        let isRow = ui.arrangement == .row, isColumn = ui.arrangement == .column
        let s = Style.minimum(width: isColumn ? 0 : least, height: isRow ? 0 : least)
        ui.container(s.width(isColumn ? .fit : .fill).height(isRow ? .fit : .fill)) { _ in }
    }
}
/// A thin line across the row or column it is in.
public struct Divider: Primitive {
    public init() {}
    public func _make(_ box: Box, _ ui: inout UI) {
        let isRow = ui.arrangement == .row
        ui.apart(box) { $0.divider(isVertical: isRow) }
    }
}
extension Color: Primitive {
    public func _make(_ box: Box, _ ui: inout UI) { ui.apart(box) { $0.container(Style.fills().fill(self)) { _ in } } }
}

// MARK: - Many

/// A view for each thing. `id` tells them apart, so that they stay the same when the order changes.
///
///     ForEach(words, id: \.self) { Text($0) }
public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content: View>: Primitive {
    let data: Data, id: (Data.Element) -> ID, content: (Data.Element) -> Content
    public init(_ data: Data, id: @escaping (Data.Element) -> ID, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.data = data; self.id = id; self.content = content
    }
    public func _make(_ box: Box, _ ui: inout UI) { for e in data { ui.with(id: id(e)) { $0.make(box) { content(e) } } } }
}
extension ForEach where Data.Element: Identifiable, ID == Data.Element.ID {
    public init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) { self.init(data, id: { $0.id }, content: content) }
}
extension ForEach where Data == Range<Int>, ID == Int {
    public init(_ data: Range<Int>, @ViewBuilder content: @escaping (Int) -> Content) { self.init(data, id: { $0 }, content: content) }
}

/// A row for each thing, of which those in sight exist. A million are as quick as ten.
public struct List<Data: RandomAccessCollection, ID: Hashable, Row: View>: Primitive {
    let data: Data, id: (Data.Element) -> ID, rowHeight: Float, name: String, row: (Data.Element) -> Row
    private var options: ListOptions = []
    /// - Parameter rowHeight: About how high a row is. It doesn't have to be right.
    public init(
        _ data: Data, id: @escaping (Data.Element) -> ID, name: String = "", rowHeight: Float = 36, @ViewBuilder row: @escaping (Data.Element) -> Row
    ) {
        self.data = data; self.id = id; self.name = name; self.rowHeight = rowHeight; self.row = row
    }
    /// Lets it begin at its end and stay there while rows are added, unless a person has scrolled away from it. For conversations and logs.
    public func staysAtEnd(_ v: Bool = true) -> List { var l = self; if v { l.options.insert(.staysAtEnd) } else { l.options.remove(.staysAtEnd) }; return l }
    /// Finds out how high all rows are, a few at a time, so that the scroll bar is right although they differ.
    public func measuresRows(_ v: Bool = true) -> List { var l = self; if v { l.options.insert(.measuresRows) } else { l.options.remove(.measuresRows) }; return l }

    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around
        func element(_ i: Int) -> Data.Element { data[data.index(data.startIndex, offsetBy: i)] }
        ui.apart(box) { ui in
            let style = Style.fills().padding(Edges(bottom: around.look.room)).selectable(around.look.isSelectable)
            ui.list(name, count: data.count, rowHeight: rowHeight, id: { id(element($0)) }, style, options: options) { ui, i in
                Scope.within(around) { ui.container(Style.width(.fill).padding(around.look.insets.x, around.look.insets.y)) { $0.make { row(element(i)) } } }
            }
        }
    }
}
extension List where Data.Element: Identifiable, ID == Data.Element.ID {
    public init(_ data: Data, name: String = "", rowHeight: Float = 36, @ViewBuilder row: @escaping (Data.Element) -> Row) {
        self.init(data, id: { $0.id }, name: name, rowHeight: rowHeight, row: row)
    }
}

/// Lets what is in it be longer than the room there is.
public struct ScrollView<Content: View>: Primitive {
    let name: String, content: Content
    public init(_ name: String = "", @ViewBuilder content: () -> Content) { self.name = name; self.content = content() }
    public func _make(_ box: Box, _ ui: inout UI) {
        var s = Box().holder.padding(Edges(bottom: Scope.around.look.room))
        s.isWrapper = false
        ui.apart(box) { $0.scroll(name, s) { content.make(in: &$0) } }
    }
}

// MARK: - Room

/// Shows the first view in it that fits, or else the last.
///
/// All of them are there, and which one is shown is decided where the widths are: nothing is made again when the window gets narrower.
public struct ViewThatFits<Content: View>: Primitive {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public func _make(_ box: Box, _ ui: inout UI) { content.arranged(.first, box, &ui) { _ in } }
}

/// How much room there is for a view, in points.
public struct GeometryProxy: Equatable, Sendable { public let width: Float, height: Float }
/// Makes a view for the room there is. It is made again when that is another, so prefer `ViewThatFits`, `Flow` and `Grid`, which aren't.
public struct GeometryReader<Content: View>: Primitive {
    let content: (GeometryProxy) -> Content
    public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) { self.content = content }
    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around
        ui.apart(box) { ui in
            ui.reader { ui, width, height in Scope.within(around) { ui.make { content(GeometryProxy(width: width, height: height)) } } }
        }
    }
}
/// Sections one below the other.
public struct Form<Content: View>: View {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View { ScrollView { VStack(spacing: 18) { content }.padding() } }
}
