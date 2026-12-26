// Loom/Fields.swift
// Texts that can be changed.

public import FontLayout
import FontCore
public import LoomFlow
import LoomFoundation
import LoomLayout

/// What is to be written in a field. The system goes by it when it offers something to fill in, and when it chooses a keyboard.
public enum TextContentType: UInt8, Sendable {
    case text, name, username, password, newPassword, oneTimeCode, emailAddress, telephoneNumber, streetAddress, URL, number
}
/// Which letters are large without anybody asking for it.
public enum TextCapitalization: UInt8, Sendable { case never, words, sentences, characters }

/// What there is to know about a field besides its text.
public struct FieldTraits: Hashable, Sendable {
    public var content = TextContentType.text
    public var capitals = TextCapitalization.sentences
    /// Whether what is spelled wrong is underlined, and corrected where the keyboard does that. By default, it is for what is written, and not
    /// for names, addresses and codes.
    public var checksSpelling: Bool?
    /// Whether nobody may see what is written: not on the screen, not in an outline, and not by copying it.
    public var isSecret = false
    public init(_ content: TextContentType = .text, isSecret: Bool = false) { self.content = content; self.isSecret = isSecret }
    var isChecked: Bool { !isSecret && checksSpelling ?? (content == .text) }
}

/// A text that is being edited. An object, so that it isn't copied.
final class FieldText {
    var editor: TextEditor
    /// What the program knows of it. In a secret field, the editor has a dot for each letter.
    var string: String
    var width = Float.infinity
    let isSecret: Bool
    private let style: TextStyle, alignment: TextAlignment, isSingleLine: Bool
    /// What is spelled wrong, and when to look for that again.
    var mistakes: [Range<Int>] = [], due = Double.infinity

    static let dot = "\u{2022}", dotSize = 3
    init(_ string: String, _ style: TextStyle, _ alignment: TextAlignment, isSingleLine: Bool, isSecret: Bool) {
        self.string = string; self.isSecret = isSecret; self.style = style; self.alignment = alignment; self.isSingleLine = isSingleLine
        editor = Self.editor(isSecret ? String(repeating: Self.dot, count: string.count) : string, style, alignment, isSingleLine)
    }
    private static func editor(_ s: String, _ style: TextStyle, _ alignment: TextAlignment, _ isSingleLine: Bool) -> TextEditor {
        var e = TextEditor(StyledText(s, style, paragraph: ParagraphStyle(alignment)))
        e.isSingleLine = isSingleLine
        return e
    }

    /// Lets something be done with the editor. Returns whether the text is another one.
    func change(_ body: (inout TextEditor) -> Void) -> Bool {
        let start = editor.selection.range.lowerBound, size = editor.text.count
        body(&editor)
        guard isSecret else {
            let s = editor.text.string
            if s == string { return false }
            if !mistakes.isEmpty { follow(from: string.utf8, to: s.utf8) }
            string = s
            return true
        }
        // What was there are dots. New is what lies between where it began and the caret, whether something was written, pasted or deleted.
        if editor.markedRange != nil { editor.unmark() }
        let now = editor.text.string, all = Array(now.utf8), caret = editor.selection.range.upperBound
        if all.count == size, now == String(repeating: Self.dot, count: size / Self.dotSize) { return false }
        let dots = now.prefix { $0 == "\u{2022}" }.count, kept = dots * Self.dotSize == all.count ? min(start, caret) / Self.dotSize : min(dots, caret / Self.dotSize), after = (all.count - caret) / Self.dotSize
        let head = string.prefix(kept) + String(decoding: all[min(kept * Self.dotSize, caret)..<caret], as: UTF8.self)
        string = String(head) + string.suffix(after)
        // A new editor, so that nobody can go back to what was written.
        editor = Self.editor(String(repeating: Self.dot, count: string.count), style, alignment, isSingleLine)
        editor.selection = TextSelection(TextPosition(head.count * Self.dotSize))
        return true
    }
    /// Moves what is known to be wrong along with the text around it. What was touched is no longer known.
    private func follow(from old: String.UTF8View, to new: String.UTF8View) {
        let d = new.count - old.count, start = zip(old, new).prefix { $0 == $1 }.count, most = min(old.count, new.count) - start
        let end = old.count - min(zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count, most)
        mistakes = mistakes.compactMap { r in r.upperBound < start ? r : r.lowerBound > end ? r.lowerBound + d..<r.upperBound + d : nil }
    }
}
struct Field {
    var text: FieldText, look: TextLook, traits = FieldTraits()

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
        _ title: String, _ text: Cell<String>, placeholder: String = "", _ look: TextLook = .body, isMultiline: Bool = false, traits: FieldTraits = FieldTraits(), _ style: Style? = nil,
        line: UInt32 = #line, column: UInt32 = #column
    ) {
        field(title, self[text], placeholder: placeholder, look, isMultiline: isMultiline, traits: traits, style, line: line, column: column) { $1[text] = $0 }
    }
    /// The same for a text that is kept in some other way.
    /// - Parameters:
    ///   - traits: What is to be written, and who may see it.
    ///   - submit: What the key for a new line does, in a field with only one.
    ///   - back: What deleting does when there is nothing left to delete.
    ///   - set: Gets the new text.
    public mutating func field(
        _ title: String, _ string: String, placeholder: String = "", _ look: TextLook = .body, isMultiline: Bool = false, traits: FieldTraits = FieldTraits(), _ style: Style? = nil,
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
        if tree.fields[n]?.text.string != string || tree.fields[n]?.text.isSecret != traits.isSecret {
            if !tree.fields.has(n) { tree.boxes.setWidths(n, least: 0, natural: 160) }
            let text = FieldText(string, setter.style(look), look.alignment, isSingleLine: !isMultiline, isSecret: traits.isSecret)
            tree.fields[n] = Field(text: text, look: look, traits: traits)
            tree.boxes.mark(n); tree.repaint(n)
            if focus == tree.id(n) { text.due = time }
        } else if tree.fields[n]?.traits != traits { tree.fields[n]?.traits = traits; tree.repaint(n) }
        if tree.fields[n]?.look != look { tree.fields[n]?.look = look; tree.repaint(n) }
        // Those who can't see it hear as much as those who can.
        describe(n, label: title, value: traits.isSecret ? String(repeating: FieldText.dot, count: string.count) : string)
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
        if f.text.change(change) {
            tree.boxes.mark(n); tree.touch(n)
            if let set = tree.actions[n]?.set { edit { [s = f.text.string] in set(s, &$0) } }
        }
        // Not while somebody writes, but as soon as they look at it.
        if f.traits.isChecked { f.text.due = time + 0.4 }
        tree.repaint(n); tree.needsSpaces = true
        return true
    }
    /// Looks at the text that has the keys.
    public func withFocusedText<R>(_ body: (borrowing TextEditor) -> R) -> R? { activeField.map { body($0.field.text.editor) } }
    /// What there is to know about the field that has the keys, or `nil` if there is none.
    public var focusedTraits: FieldTraits? { activeField.map { $0.field.traits } }
    /// What is chosen in the field that has the keys, if anybody may have it.
    public var selectedFieldText: String? {
        guard let (_, f) = activeField, !f.traits.isSecret, !f.text.editor.selection.isEmpty else { return nil }
        return f.text.editor.selectedText.string
    }

    // MARK: - Spelling

    /// When to look at the spelling of the field that has the keys.
    var spellingDue: Double { activeField?.field.text.due ?? .infinity }
    /// Looks for words that are spelled wrong. The one that is being written gets the time to become right.
    mutating func checkSpelling() {
        guard let (n, f) = activeField, time >= f.text.due else { return }
        f.text.due = .infinity
        guard f.traits.isChecked, let find = services.misspelled else { return }
        // In a long text, only where somebody writes.
        let e = f.text.editor.text.count, at = f.text.editor.selection.range.upperBound, l = f.text.editor.layout
        let range = e <= 16_384 ? 0..<e : l.paragraphs[l.lines[l.line(at: TextPosition(at))].paragraph].range
        let found = find(f.text.editor.text.string(range)).map { $0.lowerBound + range.lowerBound..<$0.upperBound + range.lowerBound }
        let isWriting = f.text.editor.selection.isEmpty
        let all = f.text.mistakes.filter { $0.upperBound <= range.lowerBound || $0.lowerBound >= range.upperBound } + found.filter { !isWriting || $0.upperBound != at }
        if all != f.text.mistakes { f.text.mistakes = all; tree.repaint(n) }
    }
    /// Puts another word in the place of one that is spelled wrong.
    mutating func correct(_ range: Range<Int>, with word: String) {
        editText { e in
            guard range.upperBound <= e.text.count else { return }
            e.selection = TextSelection(range); e.insert(word)
        }
    }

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
