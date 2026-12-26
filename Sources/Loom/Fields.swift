// Loom/Fields.swift
// Texts that can be changed.

public import FontLayout
import FontCore
public import LoomFlow
import LoomLayout

/// A text that is being edited. An object, so that it isn't copied.
final class FieldText {
    var editor: TextEditor
    var string: String
    var width = Float.infinity
    init(_ text: StyledText, _ string: String, isSingleLine: Bool) { editor = TextEditor(text); self.string = string; editor.isSingleLine = isSingleLine }
}
struct Field { var text: FieldText, set: (String, inout Edit) -> Void, look: TextLook, placeholder: Int32 }

extension UI {
    /// A text that can be changed. It grows with its content if it has more than one line.
    public mutating func field(
        _ title: String, _ text: Cell<String>, placeholder: String = "", _ look: TextLook = .body, isMultiline: Bool = false, _ style: Style? = nil,
        line: UInt32 = #line, column: UInt32 = #column
    ) {
        field(title, self[text], placeholder: placeholder, look, isMultiline: isMultiline, style, line: line, column: column) { s, edit in edit[text] = s }
    }
    /// The same for a text that is kept in some other way. `set` gets the new one.
    public mutating func field(
        _ title: String, _ string: String, placeholder: String = "", _ look: TextLook = .body, isMultiline: Bool = false, _ style: Style? = nil,
        line: UInt32 = #line, column: UInt32 = #column, set: @escaping (String, inout Edit) -> Void
    ) {
        let t = theme, n = element(.field, line, column), i = Int(n)
        var look = look
        if look.color == nil { look.color = t.text }
        look.alignment = side(look.alignment)
        apply(style ?? Style.width(.fill).padding(8, 6).glass(.hollow).radius(7).minimum(width: 40, height: look.size * 1.3 + 12).clipped(), to: n)
        nodes[i].flags.insert(.canFocus)
        if nodes[i].field < 0 {
            nodes[i].field = fields.add(Field(text: FieldText(StyledText(string, setter.style(look), paragraph: ParagraphStyle(look.alignment)), string, isSingleLine: !isMultiline), set: set, look: look, placeholder: -1))
            boxes.setWidths(n, least: 0, natural: 160)
        }
        guard let f = fields.all[Int(nodes[i].field)] else { return }
        if f.text.string != string {
            // Somebody else has changed it.
            f.text.editor = TextEditor(StyledText(string, setter.style(look), paragraph: ParagraphStyle(look.alignment)))
            f.text.editor.isSingleLine = !isMultiline
            f.text.string = string; f.text.width = .infinity
            boxes.mark(n); repaint(n)
        }
        fields.all[Int(nodes[i].field)]?.set = set
        if f.look != look { fields.all[Int(nodes[i].field)]?.look = look; repaint(n) }
        describe(n, label: title, value: string.isEmpty ? "" : string)
        setActions(n, Actions(set: set))
        if !placeholder.isEmpty { fill(n) { ui in if string.isEmpty { ui.caption(placeholder, look.color(t.secondary.opacity(0.7))) } } } else { fill(n) { _ in } }
    }

    private func field(_ n: Int32) -> Field? { let f = nodes[Int(n)].field; return f < 0 ? nil : fields.all[Int(f)] }

    /// Breaks the lines of a field, and returns how high it is.
    mutating func fitField(_ n: Int32, width w: Float) -> Float {
        guard let f = field(n) else { return 0 }
        if !f.text.editor.isSingleLine, f.text.width != w { f.text.width = w; f.text.editor.resize(to: w) }
        return Float(f.text.editor.layout.height).rounded(.up)
    }

    /// Changes the text that has the keys. Returns `false` if there is none.
    @discardableResult
    public mutating func editText(_ change: (inout TextEditor) -> Void) -> Bool {
        guard isAlive(focus), let f = field(focus.index) else { return false }
        change(&f.text.editor)
        let s = f.text.editor.text.string, n = focus.index
        if s != f.text.string {
            f.text.string = s
            boxes.mark(n); touch(n)
            perform { f.set(s, &$0) }
        }
        repaint(n); needsSpaces = true
        return true
    }
    /// Looks at the text that has the keys.
    public func withFocusedText<R>(_ body: (borrowing TextEditor) -> R) -> R? {
        guard isAlive(focus), let f = field(focus.index) else { return nil }
        return body(f.text.editor)
    }
    /// Where the caret is in the window.
    public var caretFrame: Frame? {
        guard isAlive(focus), let f = field(focus.index) else { return nil }
        let c = f.text.editor.caret.frame, o = frame(of: focus.index), p = boxes[focus.index].style.padding
        return Frame(x: o.x + p.start - shift(f, boxes[focus.index]) + Float(c.x), y: o.y + p.top + Float(c.y), width: Float(c.width), height: Float(c.height))
    }

    mutating func clickField(_ n: Int32, _ p: SIMD2<Float>, _ clicks: Int, _ isExtending: Bool) {
        guard let f = field(n) else { return }
        let q = inText(n, f, p)
        f.text.editor.click(atX: q.x, y: q.y, count: clicks, extending: isExtending)
        repaint(n)
    }
    mutating func dragField(_ n: Int32, _ p: SIMD2<Float>) {
        guard let f = field(n) else { return }
        let q = inText(n, f, p)
        f.text.editor.drag(toX: q.x, y: q.y)
        repaint(n)
    }
    private func inText(_ n: Int32, _ f: Field, _ p: SIMD2<Float>) -> SIMD2<Double> {
        let o = frame(of: n), pad = boxes[n].style.padding
        return SIMD2(Double(p.x - o.x - pad.start + shift(f, boxes[n])), Double(p.y - o.y - pad.top))
    }
    /// How far a long line is moved, so that the caret is in sight.
    private func shift(_ f: Field, _ b: Boxes.Box) -> Float {
        guard f.text.editor.isSingleLine else { return 0 }
        let room = b.size.x - b.style.padding.start - b.style.padding.end
        return max(0, min(Float(f.text.editor.caret.frame.x) - room * 0.8, f.text.editor.layout.width - room + 2))
    }

    /// Adds a field's selection, text and caret.
    mutating func paintField(_ n: Int32, at p: SIMD2<Int32>, space: Int) -> Bool {
        guard let f = field(n) else { return false }
        let t = inks(n), isActive = focus.index == n && isAlive(focus), p = p &- pixels(SIMD2(shift(f, boxes[n]), 0))
        func box(_ r: LayoutRect, _ c: Color, least: Int32 = 0) -> Instance.Record {
            let a = p &+ pixels(SIMD2(Float(r.x), Float(r.y))), b = p &+ pixels(SIMD2(Float(r.maxX), Float(r.maxY)))
            return Instance(.box, quarters(a, SIMD2(max(b.x, a.x &+ least), b.y)), c, space: space).record
        }
        if isActive { for r in f.text.editor.selectedAreas { painter.next.append(box(r, t.accent.opacity(0.28))) } }
        let isPartial = glyphs(f.text.editor.layout, at: p, f.look.color ?? t.text, space: space)
        if isActive, f.text.editor.selection.isEmpty { painter.next.append(box(f.text.editor.caret.frame, t.accent, least: Int32(max(2 * scale, 1)))) }
        return isPartial
    }
}
