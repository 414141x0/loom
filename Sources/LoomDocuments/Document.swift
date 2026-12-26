// LoomDocuments/Document.swift
// A text that is read, and may still be growing.

import Loom
import LoomFlow
import LoomViews

/// A document written in Markdown. It can grow while it is shown, letter by letter if need be: only its last block is read again.
///
///     let answer = Document()
///     for await words in stream { answer.append(words) }
///     answer.finish()
///
/// Everything in it that has begun counts as if it ended where the text does, so that nothing that a person already reads turns into something else.
public final class Document: Identifiable {
    /// The whole text as it was written.
    public private(set) var source = ""
    /// What has been read. The last ones can still change while it grows.
    private(set) var known: [Block] = []
    /// The reader as it was before the text that can still change, and that text.
    private var reader = BlockReader(), tail: [UInt8] = [], settled = 0
    public private(set) var isGrowing = false
    /// Counts the changes, and those of the conversation it is in.
    let version = Cell(0)
    var around: Cell<Int>?

    public init() {}
    public init(_ markdown: String) { read(markdown); close() }

    /// Its blocks. A view that asks for them is made again when there are others.
    public var blocks: [Block] { version.note(); return known }

    /// Adds more of the text.
    public func append(_ markdown: String) {
        if markdown.isEmpty { return }
        isGrowing = true
        read(markdown)
        tell()
    }
    /// Says that no more will come.
    public func finish() {
        guard isGrowing else { return }
        close()
        tell()
    }
    /// Begins anew with another text.
    public func replace(with markdown: String) {
        source = ""; known = []; reader = BlockReader(); tail = []; settled = 0
        read(markdown); close()
        tell()
    }
    private func tell() {
        version.write(version.value &+ 1)
        if let around { around.write(around.value &+ 1) }
    }
    private func close() { isGrowing = false; readTail(isOpen: false) }

    private func read(_ markdown: String) {
        source += markdown
        tail += markdown.utf8
        readTail(isOpen: true)
    }
    /// Reads all that can still change.
    private func readTail(isOpen: Bool) {
        known.removeLast(known.count - settled)
        var r = reader, start = 0, kept = 0
        /// Takes over what can't change any more, and remembers how to go on from there.
        func keep(_ r: inout BlockReader, _ at: Int) { take(r.blocks); r.forget(); settled = known.count; reader = r; kept = at }
        while start < tail.count {
            let end = tail[start...].firstIndex(of: 10)
            if end == nil, isOpen {
                // It may go on. What comes out of it is shown, and forgotten when there is more.
                r.isOpen = true
                r.read(tail[start...])
                break
            }
            let line = tail[start..<(end ?? tail.count)], before = r.isWriting ? r : nil
            r.read(line)
            if var b = before, !r.blocks.isEmpty, !r.isSettled {
                // The paragraph before this line is done.
                b.finish()
                keep(&b, start)
                r = b
                r.read(line)
            }
            start = min((end ?? tail.count) + 1, tail.count)
            if r.isSettled { keep(&r, start) }
        }
        r.isOpen = isOpen
        r.finish()
        take(r.blocks)
        if kept > 0 { tail.removeFirst(kept) }
        if !isOpen { tail = []; settled = known.count }
    }
    private func take(_ new: [Block]) {
        for var b in new {
            b.id = known.count
            if case .code = b.kind { b.columns = b.text.string.split(separator: "\n").reduce(0) { max($0, $1.count) } }
            known.append(b)
        }
    }
}
