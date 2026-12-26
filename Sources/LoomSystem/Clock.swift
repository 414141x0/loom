// LoomSystem/Clock.swift
// The time, and where on Earth it is that.

private import CLoomSystem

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
    /// Says what went wrong, and ends.
    public static func fail(_ text: String) -> Never { Descriptor.errors.write(text + "\n"); end(false) }
}
