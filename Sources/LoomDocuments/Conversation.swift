// LoomDocuments/Conversation.swift
// What several say to each other.

import LoomFlow
import LoomViews

/// A conversation: what a person has said, and what they were answered.
///
///     let talk = Conversation()
///     talk.append("How high is it?", isOwn: true)
///     let answer = talk.append()
///     for await words in stream { answer.append(words) }
///     answer.finish()
public final class Conversation {
    public struct Message: Identifiable {
        public let id: Int, isOwn: Bool, document: Document
    }
    public private(set) var messages: [Message] = []
    let version = Cell(0)
    /// The first row of each message, and how many there are. Those of a person are one row, all others one for each block.
    private var starts: [Int] = [], count = 0, counted = -1

    public init() {}

    /// Adds a message. If there is nothing in it yet, it is one that is being written.
    /// - Parameter isOwn: Whether it is from the person who reads it.
    @discardableResult public func append(_ markdown: String = "", isOwn: Bool = false) -> Document {
        let d = markdown.isEmpty ? Document() : Document(markdown)
        d.around = version
        messages.append(Message(id: messages.count, isOwn: isOwn, document: d))
        version.write(version.value &+ 1)
        return d
    }

    /// How many rows there are now.
    var rows: Int {
        if counted != version.value {
            counted = version.value
            starts.removeAll(keepingCapacity: true); count = 0
            for m in messages { starts.append(count); count += m.isOwn ? 1 : max(m.document.known.count, 1) }
        }
        return count
    }
    /// The message a row belongs to, and which block of it that is.
    func place(ofRow r: Int) -> (message: Int, block: Int) {
        var a = 0, b = starts.count
        while b - a > 1 { let m = (a + b) / 2; if starts[m] <= r { a = m } else { b = m } }
        return (a, r - starts[a])
    }
}
