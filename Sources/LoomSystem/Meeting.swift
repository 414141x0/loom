// LoomSystem/Meeting.swift
// Where programs that let agents in are found.

/// A folder that only the user can look into, with a socket of each program: `Notes.4711`.
public enum Meeting {
    static let folder = Files.temporaryFolder + "loom"

    /// A program that agents can talk to.
    public struct Program: Sendable {
        public let name: String, id: Int32, path: String
        public func isProcess(_ id: Int32) -> Bool { self.id == id }
    }
    /// Programs that let agents in and still run.
    public static var programs: [Program] { all.filter { Process.isRunning($0.id) } }
    private static var all: [Program] {
        Files.names(in: folder).compactMap { file in
            guard let dot = file.lastIndex(of: "."), let id = Int32(file[file.index(after: dot)...]) else { return nil }
            return Program(name: String(file[..<dot]), id: id, path: folder + "/" + file)
        }
    }

    /// Where this program can listen. `nil` if there is no place that only the user can look into.
    public static func place(of name: String) -> String? {
        guard Files.makePrivateFolder(folder) else { return nil }
        // Programs that were ended by force have left theirs.
        for p in all where !Process.isRunning(p.id) || p.id == Process.id { Files.remove(p.path) }
        return folder + "/" + name.filter { $0.isLetter || $0.isNumber } + ".\(Process.id)"
    }
}
