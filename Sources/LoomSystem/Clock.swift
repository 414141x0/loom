// LoomSystem/Clock.swift
// The time, and where on Earth it is that.

private import CLoomSystem
public import LocaleKit

/// What time it is.
public enum Clock {
    /// Seconds since the beginning of 1970, in Greenwich.
    public static var now: Double { sys_now() }
    /// Seconds that this computer was awake. It never jumps, and frames are counted by it.
    public static var uptime: Double { sys_uptime() }
}

/// The time zone this computer is in.
public enum Zone {
    /// Its name, such as `Europe/Berlin`.
    public static var name: String? {
        guard let path = Files.destination(ofLink: "/etc/localtime") else { return nil }
        let parts = path.split(separator: "/")
        guard let i = parts.firstIndex(of: "zoneinfo"), i + 1 < parts.count else { return nil }
        return parts[(i + 1)...].joined(separator: "/")
    }
    /// Hours it is ahead of Greenwich in winter.
    public static var offset: Double { Double(sys_zone_offset()) / 3600 }
    /// When its clocks change, and by how much. In Greenwich if nobody has said where this computer is.
    public static var current: TimeZone { Files.read("/etc/localtime").flatMap { TimeZone(file: $0.span) } ?? .greenwich }
    /// The zone of a place, such as `Asia/Tokyo`.
    public static func named(_ name: String) -> TimeZone? { has(name) ? Files.read("/usr/share/zoneinfo/" + name).flatMap { TimeZone(file: $0.span) } : nil }
    /// Names have letters, and nothing that leads to another folder.
    private static func has(_ name: String) -> Bool { !name.isEmpty && name.utf8.allSatisfy { $0 == 45 || $0 == 43 || $0 == 47 || $0 == 95 || $0 &- 48 < 10 || ($0 | 32) &- 97 < 26 } }
    /// Where the city is that it is named after, as in ISO 6709: `+5230+01322`.
    public static var place: String? {
        guard let name, let table = Files.read("/usr/share/zoneinfo/zone.tab") else { return nil }
        for line in table.split(separator: 10) where line.first != 0x23 {
            let parts = line.split(separator: 9)
            if parts.count >= 3, parts[2].elementsEqual(name.utf8) { return String(decoding: parts[1], as: UTF8.self) }
        }
        return nil
    }
}

/// This program, and others.
public enum Process {
    /// The words it was started with. The first is its own name.
    public static var arguments: [String] {
        var all: [String] = []
        while let word = text({ sys_argument(Int32(all.count), &$0) }) { all.append(word) }
        return all
    }
    public static var id: Int32 { getpid() }
    /// The one that has started this one, such as a shell.
    public static var parent: Int32 { getppid() }
    public static func isRunning(_ id: Int32) -> Bool { sys_is_running(id) }
    public static func end(_ isRight: Bool = true) -> Never { exit(isRight ? 0 : 1) }
    /// Hands over words with a zero after each. None may have one inside.
    static func withWords<R>(_ words: [String], _ body: (RawSpan) -> R) -> R {
        var bytes: [UInt8] = []
        for w in words { bytes += w.utf8.filter { $0 != 0 }; bytes.append(0) }
        return body(bytes.span.bytes)
    }
    /// Sets a variable of the environment for all that is started from now on.
    public static func set(_ name: String, _ value: String) { _ = withWords([name, value]) { sys_set($0) } }
    /// What a variable of the environment says.
    public static func variable(_ name: String) -> String? { text { p in name.withPath { sys_variable($0, &p) } } }
    public static func sleep(_ seconds: Double) { sys_sleep(seconds) }
    /// Says what went wrong, and ends.
    public static func fail(_ text: String) -> Never { Descriptor.errors.write(text + "\n"); end(false) }
}

/// A program that this one has started.
public struct Child: Sendable {
    public let id: Int32
    /// Starts a program that is looked for as a shell does. It has the same input and output.
    public init?(_ words: [String]) {
        id = Process.withWords(words) { sys_spawn($0) }
        if id < 0 { return nil }
    }
    /// What came of it, and `nil` as long as it runs.
    public var outcome: Int32? { let r = sys_outcome(id, false); return r == -2 ? nil : r }
    /// Waits for its end. Returns whether it went well.
    public func waits() -> Bool { sys_outcome(id, true) == 0 }
    public func stop() { _ = sys_stop(id) }
}
