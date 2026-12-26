// Loom/Fields.swift
// Texts that can be changed.

public import FontLayout
import FontCore
public import LoomFlow
import LoomFoundation
import LoomLayout

/// A text that is being edited. An object, so that it isn't copied.
final class FieldText {
    var editor: TextEditor
    /// What the program knows of it.
    var string: String
    var width = Float.infinity
    init(_ string: String, _ style: TextStyle, _ alignment: TextAlignment, isSingleLine: Bool) {
        editor = TextEditor(StyledText(string, style, paragraph: ParagraphStyle(alignment)))
        editor.isSingleLine = isSingleLine
        self.string = string
    }
}
struct Field {
    var text: FieldText, look: TextLook

    /// How far a long line is moved, so that the caret is in sight.
    func shift(in b: Boxes.Box) -> Float {
        guard text.editor.isSingleLine else { return 0 }
        let room = b.size.x - b.style.padding.start - b.style.padding.end
        return max(0, min(Float(text.editor.caret.frame.x) - room * 0.8, text.editor.layout.width - room + 2))
    }
}

extension UI {
    /// A text that can be changed. It grows with its content if it has more than one line.
    public mutating func field(
        _ title: String, _ text: Cell<String>, placeholder: String = "", _ look: TextLook = .body, isMultiline: Bool = false, _ style: Style? = nil,
        line: UInt32 = #line, column: UInt32 = #column
    ) {
        field(title, self[text], placeholder: placeholder, look, isMultiline: isMultiline, style, line: line, column: column) { $1[text] = $0 }
    }
    /// The same for a text that is kept in some other way.
    /// - Parameters:
    ///   - submit: What the key for a new line does, in a field with only one.
    ///   - back: What deleting does when there is nothing left to delete.
    ///   - set: Gets the new text.
    public mutating func field(
        _ title: String, _ string: String, placeholder: String = "", _ look: TextLook = .body, isMultiline: Bool = false, _ style: Style? = nil,
        line: UInt32 = #line, column: UInt32 = #column, submit: Action? = nil, back: Action? = nil, set: @escaping (String, inout Edit) -> Void
    ) {
        let theme = theme, n = element(.field, line, column)
        var look = look
        look.color = look.color ?? theme.text
        look.alignment = side(look.alignment)
        let sunken = Style.width(.fill).padding(8, 6).glass(.hollow).radius(.control).minimum(width: 40, height: look.size * 1.3 + 12).clipped()
        apply(style ?? sunken, to: n)
        tree.nodes[n].flags.insert(.canFocus)
        // It is new, or somebody else has changed it.
        if tree.fields[n]?.text.string != string {
            if !tree.fields.has(n) { tree.boxes.setWidths(n, least: 0, natural: 160) }
            let text = FieldText(string, setter.style(look), look.alignment, isSingleLine: !isMultiline)
            tree.fields[n] = Field(text: text, look: look)
            tree.boxes.mark(n); tree.repaint(n)
        } else if tree.fields[n]?.look != look { tree.fields[n]?.look = look; tree.repaint(n) }
        describe(n, label: title, value: string)
        tree.actions[n] = Actions(set: set, submit: isMultiline ? nil : submit, back: back)
        fill(n) { ui in if string.isEmpty, !placeholder.isEmpty { ui.caption(placeholder, look.color(theme.secondary.opacity(0.7))) } }
    }

    /// Breaks the lines of a field, and returns how high it is.
    func fit(_ f: Field, width w: Float) -> Float {
        if !f.text.editor.isSingleLine, f.text.width != w { f.text.width = w; f.text.editor.resize(to: w) }
        return Float(f.text.editor.layout.height).rounded(.up)
    }

    // MARK: - The field that has the keys

    private var activeField: (node: Int32, field: Field)? {
        guard tree.isAlive(focus), let f = tree.fields[focus.index] else { return nil }
        return (focus.index, f)
    }
    /// Changes the text that has the keys. Returns `false` if there is none.
    @discardableResult
    public mutating func editText(_ change: (inout TextEditor) -> Void) -> Bool {
        guard let (n, f) = activeField else { return false }
        change(&f.text.editor)
        let s = f.text.editor.text.string
        if s != f.text.string {
            f.text.string = s
            tree.boxes.mark(n); tree.touch(n)
            if let set = tree.actions[n]?.set { edit { set(s, &$0) } }
        }
        tree.repaint(n); tree.needsSpaces = true
        return true
    }
    /// Looks at the text that has the keys.
    public func withFocusedText<R>(_ body: (borrowing TextEditor) -> R) -> R? { activeField.map { body($0.field.text.editor) } }
    /// Where the caret is in the window.
    public var caretFrame: Frame? {
        guard let (n, f) = activeField else { return nil }
        let c = f.text.editor.caret.frame, o = tree.frame(of: n), pad = tree.boxes[n].style.padding
        return Frame(
            x: o.x + pad.start - f.shift(in: tree.boxes[n]) + Float(c.x), y: o.y + pad.top + Float(c.y), width: Float(c.width), height: Float(c.height))
    }

    /// Lets a pointer that is pressed or dragged choose in a field.
    mutating func point(at p: SIMD2<Float>, in n: Int32, clicks: Int = 0, isExtending: Bool = false) {
        guard let f = tree.fields[n] else { return }
        let o = tree.frame(of: n), pad = tree.boxes[n].style.padding
        let x = Double(p.x - o.x - pad.start + f.shift(in: tree.boxes[n])), y = Double(p.y - o.y - pad.top)
        if clicks > 0 { f.text.editor.click(atX: x, y: y, count: clicks, extending: isExtending) } else { f.text.editor.drag(toX: x, y: y) }
        tree.repaint(n)
    }
}
