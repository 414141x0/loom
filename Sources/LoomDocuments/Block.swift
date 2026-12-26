// LoomDocuments/Block.swift
// What a document is made of.

public import Loom

/// A paragraph, a heading, some lines of code: what has a line of its own.
///
/// Blocks aren't in each other. Each says how deep it is in lists and quotes, so that a document is a list of rows, of which only those in sight exist.
public struct Block: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case paragraph
        /// From 1, which is the largest, to 6.
        case heading(Int)
        /// Lines of a program. Long ones are in several blocks, one after the other.
        case code(language: String)
        case rule
        case table([Row], sides: [Side])
    }
    /// A row of a table. The first one has the titles.
    public typealias Row = [RichText]
    /// Where texts of a column stand.
    public enum Side: UInt8, Sendable { case start, center, end }
    /// What stands before an item of a list.
    public enum Marker: Hashable, Sendable { case bullet, number(Int), task(isDone: Bool) }

    /// Its number in the document. It keeps it while the document grows.
    public var id: Int
    public var kind = Kind.paragraph
    public var text = RichText()
    /// In how many quotes and lists it is.
    public var quotes = 0, depth = 0
    public var marker: Marker?
    /// How many letters its longest line has, if it is a part of a program.
    var columns = 0
    /// Whether it goes on where the block before it ends, as parts of a long program do.
    public var continues = false
    /// Whether it is close to the one before, as items of most lists are.
    public var isTight = false

    var isCode: Bool { if case .code = kind { true } else { false } }
}
