// LoomSystem/Files.swift
// Files and folders.

private import CLoomSystem

extension String {
    /// Hands over the text with a zero at its end, as the system wants its paths. Those with a zero in them lead nowhere.
    func withPath<R>(_ body: (RawSpan) -> R) -> R {
        var bytes = utf8.contains(0) ? [] : Array(utf8)
        bytes.append(0)
        return body(bytes.span.bytes)
    }
}

/// Something open, which is closed when nobody has it any more.
public struct Descriptor: ~Copyable, Sendable {
    let number: Int32
    init?(_ number: Int32) { if number < 0 { return nil }; self.number = number }
    deinit { if number > 2 { _ = close(number) } }

    public static var input: Descriptor { Descriptor(standard: 0) }
    public static var output: Descriptor { Descriptor(standard: 1) }
    public static var errors: Descriptor { Descriptor(standard: 2) }
    private init(standard n: Int32) { number = n }

    /// What came of an attempt to read or write.
    enum Outcome { case bytes(Int), later, over }
    private func outcome(_ r: Int, isReading: Bool) -> Outcome { r > 0 || r == 0 && !isReading ? .bytes(r) : r == -2 ? .later : .over }
    func read(into bytes: inout MutableRawSpan) -> Outcome { outcome(sys_read(number, &bytes), isReading: true) }
    func write(_ bytes: RawSpan) -> Outcome { outcome(sys_write(number, bytes), isReading: false) }

    /// Waits for bytes. Returns how many there are, which is 0 at the end.
    public func read(into buffer: inout [UInt8]) -> Int {
        var s = buffer.mutableSpan
        var bytes = s.mutableBytes
        if case .bytes(let n) = read(into: &bytes) { return n }
        return 0
    }
    /// Writes all of a text. Returns whether there was someone to take it.
    @discardableResult public func write(_ text: String) -> Bool { writeAll(text.utf8.span.bytes) }
    func writeAll(_ all: RawSpan) -> Bool {
        var done = 0
        while done < all.byteCount {
            guard case .bytes(let n) = write(all.extracting(droppingFirst: done)) else { return false }
            done += n
        }
        return true
    }
}

/// What is on the disk. Paths are texts, and nothing is thrown: what isn't there is `nil`.
public enum Files {
    /// All that is in a file.
    public static func read(_ path: String) -> [UInt8]? {
        guard let f = Descriptor(path.withPath { sys_open($0) }) else { return nil }
        var all: [UInt8] = [], piece = [UInt8](repeating: 0, count: max(sys_size(f.number), 0) + 1)
        while case let n = f.read(into: &piece), n > 0 { all.append(contentsOf: piece[..<n]) }
        return all
    }
    /// Makes a file, or writes over the one that is there. Returns whether all of it was written.
    /// - Parameter isPrivate: Whether nobody but the user may read a new one.
    @discardableResult public static func write(_ bytes: [UInt8], to path: String, isPrivate: Bool = false) -> Bool {
        guard let f = Descriptor(path.withPath { sys_create($0, isPrivate) }) else { return false }
        return f.writeAll(bytes.span.bytes)
    }
    /// A file that comes with this program: next to it, in the resources of its bundle, or in a bundle that is in one of these.
    /// - Parameter path: Such as `Art/Bird.png`.
    public static func resource(_ path: String) -> [UInt8]? {
        for folder in resourceFolders { if let all = read(folder + "/" + path) { return all } }
        return nil
    }
    private static let resourceFolders: [String] = {
        guard let program = text({ sys_program(&$0) }), let end = program.lastIndex(of: "/") else { return [] }
        let own = String(program[..<end]), places = [own, own + "/../Resources"]
        return places + places.flatMap { p in names(in: p).filter { $0.hasSuffix(".bundle") }.flatMap { [p + "/" + $0, p + "/" + $0 + "/Contents/Resources"] } }
    }()
    public static func remove(_ path: String) { _ = path.withPath { sys_remove($0) } }
    /// Where a link leads to.
    public static func destination(ofLink path: String) -> String? { text { p in path.withPath { sys_link($0, &p) } } }

    /// When any of the files in a folder, or in those in it, was last changed, in seconds since 1970. Hidden ones don't count.
    public static func lastChange(in folder: String, of suffix: String) -> Double {
        names(in: folder).reduce(0) { latest, name in
            if name.hasPrefix(".") { return latest }
            let path = folder + "/" + name, t = path.withPath { sys_changed($0) }
            return max(latest, t < 0 ? lastChange(in: path, of: suffix) : name.hasSuffix(suffix) ? t : 0)
        }
    }
    /// Makes a folder that only the user can look into. Returns whether there is one now.
    public static func makePrivateFolder(_ path: String) -> Bool { path.withPath { sys_make_private_folder($0) } == 0 }
    /// The names of what is in a folder, in order.
    public static func names(in folder: String) -> [String] {
        var bytes = [UInt8](repeating: 0, count: 1 << 14), n = 0
        // Between two attempts, there may have come more.
        while true {
            var s = bytes.mutableSpan
            var b = s.mutableBytes
            n = folder.withPath { sys_names($0, &b) }
            if n <= bytes.count { break }
            bytes = [UInt8](repeating: 0, count: n * 2)
        }
        return bytes.prefix(max(n, 0)).split(separator: 0).map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "." && $0 != ".." }.sorted()
    }
    /// The folder for files that needn't last, with a `/` at its end.
    public static var temporaryFolder: String {
        guard let folder = text({ sys_temporary_folder(&$0) - 1 }), !folder.isEmpty else { return "/tmp/" }
        return folder
    }

}

/// A text that the system writes into the room it is given. It says how long it is, which may be more than that.
func text(_ fill: (inout MutableRawSpan) -> Int) -> String? {
    var bytes = [UInt8](repeating: 0, count: 256)
    while true {
        var s = bytes.mutableSpan
        var b = s.mutableBytes
        let n = fill(&b)
        if n < 0 { return nil }
        if n < bytes.count { return String(decoding: bytes.prefix(n), as: UTF8.self) }
        bytes = [UInt8](repeating: 0, count: max(n + 1, bytes.count * 2))
    }
}
