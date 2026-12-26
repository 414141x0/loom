// LoomFoundation/Text.swift
// What texts are asked most often, without tables of locales.

extension String {
    /// Whether another text is in it, byte by byte. An empty one is in every text.
    public func contains(text other: String) -> Bool {
        let a = utf8.span, b = other.utf8.span
        if b.isEmpty { return true }
        var i = 0
        while i &+ b.count <= a.count {
            var k = 0
            while k < b.count, a[i &+ k] == b[k] { k &+= 1 }
            if k == b.count { return true }
            i &+= 1
        }
        return false
    }
    /// Whether it has another text in it, in capital or small letters: what somebody expects who types into a search field. An empty one finds everything.
    public func matches(search: String) -> Bool { search.isEmpty || lowercased().contains(text: search.lowercased()) }
}

extension BinaryFloatingPoint {
    /// The number with at most three digits after the point, and none that aren't needed: 3, 0.25, -1.125.
    public var shortText: String {
        let n = (Double(self) * 1000).rounded() / 1000
        guard n.magnitude < 1e15 else { return n.isNaN ? "nan" : n < 0 ? "-inf" : "inf" }
        if n == n.rounded() { return "\(Int(n))" }
        let whole = Int(n.magnitude), rest = Int(((n.magnitude - Double(whole)) * 1000).rounded())
        var digits = "\(rest)"
        while digits.utf8.count < 3 { digits = "0" + digits }
        while digits.utf8.last == 0x30 { digits.removeLast() }
        return (n < 0 ? "-" : "") + "\(whole).\(digits)"
    }
}

/// Cuts bytes that come in pieces into lines.
public struct LineReader: Sendable {
    private var rest: [UInt8] = []
    /// A line may not be longer than this.
    public let limit: Int
    public init(limit: Int = 1 << 20) { self.limit = limit }

    /// Takes in what has come, and gives each line that is whole to `body`, without its end.
    /// - Returns: `false` if a line is longer than the limit. Nothing sensible can come after that.
    public mutating func take(_ bytes: Span<UInt8>, _ body: (String) -> Void) -> Bool {
        rest.reserveCapacity(rest.count + bytes.count)
        for i in bytes.indices {
            if bytes[i] != 10 { rest.append(bytes[i]); continue }
            body(String(decoding: rest, as: UTF8.self))
            rest.removeAll(keepingCapacity: true)
        }
        return rest.count <= limit
    }
    /// What has come after the last line, once there is no more.
    public mutating func finish() -> String? {
        defer { rest = [] }
        return rest.isEmpty ? nil : String(decoding: rest, as: UTF8.self)
    }
}
