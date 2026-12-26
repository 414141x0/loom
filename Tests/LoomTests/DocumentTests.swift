// From Markdown to blocks, all at once and bit by bit.

import FontLayout
@testable import Loom
@testable import LoomDocuments
import LoomFlow
import Testing

/// A document as short lines, to compare.
@MainActor private func tell(_ d: Document) -> [String] {
    func say(_ t: RichText) -> String {
        let bytes = Array(t.string.utf8)
        return t.spans.indices.map { i in
            let s = t.spans[i], end = i + 1 < t.spans.count ? t.spans[i + 1].start : bytes.count, words = String(decoding: bytes[s.start..<end], as: UTF8.self)
            let marks = [(RichText.Traits.bold, "b"), (.italic, "i"), (.code, "c"), (.struck, "s")].filter { s.traits.contains($0.0) }.map(\.1).joined()
            return marks.isEmpty && s.link == nil ? words : "<\(marks)\(s.link.map { "@" + $0 } ?? ""):\(words)>"
        }.joined()
    }
    return d.blocks.map { b in
        var s = String(repeating: ">", count: b.quotes) + String(repeating: " ", count: b.depth)
        switch b.marker { case .bullet: s += "• "; case .number(let n): s += "\(n). "; case .task(let x): s += x ? "[x] " : "[ ] "; case nil: break }
        switch b.kind {
        case .paragraph: s += say(b.text)
        case .heading(let n): s += "h\(n) " + say(b.text)
        case .code(let l): s += "code(\(l)) " + b.text.string.replacing("\n", with: "⏎")
        case .rule: s += "rule"
        case .table(let rows, _): s += "table " + rows.map { $0.map(say).joined(separator: "|") }.joined(separator: "⏎")
        }
        return s
    }
}

@Suite("Documents") @MainActor struct DocumentTests {
    @Test("Blocks", arguments: [
        ("# One\ntwo\nthree\n\nfour  \nfive", ["h1 One", "two three", "four\nfive"]),
        ("Title\n===\nOther\n---\n***\n## Closed ##", ["h1 Title", "h2 Other", "rule", "h2 Closed"]),
        ("- a\n- b\n  - c\n    more\n- d\n\n  second\n\n1. x\n1. y", [" • a", " • b", "  • c more", " • d", " second", " 1. x", " 2. y"]),
        ("3) three\n4) four", [" 3. three", " 4. four"]),
        ("- [ ] open\n- [x] done", [" [ ] open", " [x] done"]),
        ("> quote\nlazy\n> > deep\n\nout", [">quote lazy", ">>deep", "out"]),
        ("```swift\nlet a = 1\n\n  b\n```\nafter", ["code(swift) let a = 1⏎⏎  b", "after"]),
        ("- item\n  ```\n  code\n  ```\n- next", [" • item", " code() code", " • next"]),
        ("    indented\n    more\n\ntext", ["code() indented⏎more", "text"]),
        ("| a | b |\n|:--|--:|\n| 1 | `x|y` |\n| 2 |\n\nend", ["table a|b⏎1|<c:x|y>⏎2|", "end"]),
        ("In 2010. it was\n2010. no list\n- a list", ["In 2010. it was 2010. no list", " • a list"]),
        ("-\n  late\n-", [" • late", " • "]),
        ("- a\n\n  > q\n\nb", [" • a", ">q", "b"]),
    ]) func blocks(text: String, wanted: [String]) { #expect(tell(Document(text)) == wanted) }

    @Test("Within a paragraph", arguments: [
        ("a *b* **c** ***d*** ~~e~~ `f *g*`", "a <i:b> <b:c> <bi:d> <s:e> <c:f *g*>"),
        ("**bold *and italic* too**", "<b:bold ><bi:and italic><b: too>"),
        ("snake_case_name and _this_, 2 * 3 * 4", "snake_case_name and <i:this>, 2 * 3 * 4"),
        ("[a **b**](http://x.y \"t\") ![pic](p.png)", "<@http://x.y:a ><b@http://x.y:b> <@p.png:pic>"),
        ("see https://a.b/c_(d). <mailto:x@y.z> <b>", "see <@https://a.b/c_(d):https://a.b/c_(d)>. <@mailto:x@y.z:mailto:x@y.z> <b>"),
        (#"\*no\* &amp; &lt;3 &#x2192; [not] a link"#, "*no* & <3 → [not] a link"),
        ("これは**「重要」**です", "これは<b:「重要」>です"),
        ("*a _b* c_", "<i:a _b> c_"),
        ("``a ` b``", "<c:a ` b>"),
        ("**not closed", "**not closed"),
    ]) func inline(text: String, wanted: String) { #expect(tell(Document(text)) == [wanted]) }

    /// Everything that can be in a document.
    private static let all = """
    # Title with `code`

    A paragraph with **bold**, *italic* and a [link](https://example.com/a_b).
    It goes on in the next line.

    - one
    - two with
      more of it
        1. deep
        2. deeper

      a paragraph in it
    - [x] three

    > A quote
    > with **two** lines
    >
    > - and a list

    | Name | Number |
    |------|-------:|
    | a    | 1      |
    | b    | 2      |

    Heading below
    -------------

    ```python
    def f(x):
        return x * 2

    print(f(3))
    ```
    \((0..<100).map { "    line \($0)\n" }.joined())
    ~~~
    \((0..<130).map { "row \($0)\n" }.joined())~~~

    1. first
    1. second

    The end.
    """

    @Test("Bit by bit comes to the same") func growing() {
        let whole = tell(Document(Self.all))
        #expect(whole.count == 23, "\(whole)")
        var dice = Dice(7)
        for most in [1, 3, 20, 400] {
            let d = Document(), letters = Array(Self.all)
            var i = 0
            while i < letters.count { let n = min(Int.random(in: 1...most, using: &dice), letters.count - i); d.append(String(letters[i..<i + n])); i += n }
            d.finish()
            #expect(tell(d) == whole)
        }
    }

    @Test("What is there already doesn't turn into something else while more comes") func calm() {
        // As if somebody read along: signs that will be gone are never seen.
        for text in ["Some **bold words** here", "A [link](https://example.com) here", "Use `code here` now", "~~gone~~ here", "| a | b |\n|---|---|\n| 1 | 2 |", "Text\n- item\n- [ ] task", "```swift\nlet a = 1\n```\nx", "# Head\n\ntext\n\n---\n\nmore"] {
            let d = Document()
            for c in text {
                d.append(String(c))
                let seen = tell(d).joined(separator: "\n")
                for sign in ["*", "[", "`", "~", "|--", "--\n", "#"] { #expect(!seen.contains(sign) || seen.contains("table") && sign == "|--" || seen.contains("[ ]"), "\(seen) in \(text)") }
            }
        }
    }

    @Test("Long code is in several blocks") func longCode() {
        let d = Document("```\n" + (0..<100).map { "\($0)" }.joined(separator: "\n") + "\n```\nend")
        #expect(d.blocks.map(\.continues) == [false, true, true, false])
        #expect(d.blocks.prefix(3).map(\.text.string).joined(separator: "\n").split(separator: "\n").count == 100)
        #expect(d.blocks.map(\.id) == [0, 1, 2, 3])
    }

    @Test("Colours don't change what is written, and can be read") func colouring() {
        let code = "let a = \"b\\\"c\" // it's\nif x > 0x1F { 'q' } /* on\nand on */ Type.name `raw`\n# no\n'unclosed"
        for language in ["swift", "python", "diff", "sql", "text", "", "nobody knows"] { #expect(Colouring.color(code, language: language, .dark).string == code) }
        func told(_ t: RichText, _ c: Color) -> [String] {
            let bytes = Array(t.string.utf8)
            return t.spans.indices.filter { t.spans[$0].color == c }.map { String(decoding: bytes[t.range($0)], as: UTF8.self) }
        }
        let c = CodeColors.dark, t = Colouring.color(code, language: "swift", c)
        #expect(told(t, c.word) == ["let", "if"] && told(t, c.type) == ["Type"] && told(t, c.number) == ["0x1F"])
        #expect(told(t, c.text) == ["\"b\\\"c\"", "'q'", "`raw`"] && told(t, c.comment) == ["// it's", "/* on\nand on */"])
    }

    /// A conversation in a window.
    private func window(_ c: Conversation) -> UI { UI(fonts: fonts) { $0.conversation(c) } }

    @Test("A conversation is copied as it was written, and stays at its end") func conversation() throws {
        let c = Conversation()
        c.append("Which ones?", isOwn: true)
        c.append("These:\n\n1. **one**\n2. two\n   - deep\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```\nlet a = 1\n  b\n```")
        var ui = window(c), t = 0.0
        func settle() { for _ in 0..<60 { t += 0.02; ui.update(width: 500, height: 400, scale: 2, time: t) } }
        settle()
        check(ui.selectAllText())
        check(ui.selectedText() == "Which ones?\nThese:\n1. one\n2. two\n• deep\na\tb\n1\t2\nlet a = 1\n  b")
        // Somebody writes, and what is new is always in sight.
        let d = c.append()
        for i in 0..<30 {
            d.append("Sentence \(i) of an answer that is getting longer.\n\n")
            settle()
            let last = ui.outline().elements.last { $0.role == .text }
            check(last?.label.hasPrefix("Sentence \(i) ") == true && (last?.frame.y ?? 999) < 400)
        }
        d.finish()
        settle()
        check(!ui.needsTicks)
    }

    @Test("Columns of a table are as wide as what is in them") func tables() throws {
        let d = Document("| a | much longer words | c |\n|---|---|--:|\n| 1 | x | 1000 |\n| 2 | y | 5 |")
        var ui = UI(fonts: fonts) { $0.document(d) }
        ui.update(width: 500, height: 400, scale: 2, time: 0)
        func frame(_ s: String) throws -> UI.Frame { let f = ui.outline().elements.first { $0.label == s }?.frame; return try #require(f) }
        let a = try frame("a"), one = try frame("1"), long = try frame("much longer words"), x = try frame("x"), high = try frame("1000"), five = try frame("5")
        #expect(a.x == one.x && a.y < one.y && x.y == one.y)
        #expect(long.x == x.x && high.x == five.x)
        #expect(high.x > long.x + long.width)
        // Where there is little room, the long ones are broken, and nothing sticks out.
        ui.update(width: 170, height: 400, scale: 2, time: 1)
        let b = try frame("much longer words"), c = try frame("1000")
        #expect(b.height > long.height * 1.8)
        #expect(c.x + c.width <= 155)
    }
}
