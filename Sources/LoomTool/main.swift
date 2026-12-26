// loom: looks at programs and uses them, from a terminal or a script.
//
//   loom                        the programs that let agents in
//   loom Gallery look           what is in it
//   loom Gallery press @12      see `loom Gallery help`
//   loom Gallery                reads lines from the input, and answers each
//
// Programs let agents in only if they say so, and only those of the same user.

import Foundation
import Network

let folder = NSTemporaryDirectory() + "loom"
let words = Array(CommandLine.arguments.dropFirst())

func fail(_ text: String) -> Never { FileHandle.standardError.write(Data((text + "\n").utf8)); exit(1) }

/// Sockets of programs that still run, with their names.
func programs() -> [(name: String, id: Int32, path: String)] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted().compactMap { f in
        guard let dot = f.lastIndex(of: "."), let id = Int32(f[f.index(after: dot)...]), kill(id, 0) == 0 else { return nil }
        return (String(f[..<dot]), id, "\(folder)/\(f)")
    }
}

guard let name = words.first else {
    let all = programs()
    if all.isEmpty { print("No program lets agents in. One that uses Loom does with Program.run(…, agents: .allowed).") }
    for p in all { print("\(p.name) (\(p.id))") }
    exit(0)
}
if ["help", "--help", "-h"].contains(name) { print("loom, loom <program>, or loom <program> <request>. `loom <program> help` lists the requests."); exit(0) }

let wanted = name.lowercased()
guard let program = programs().first(where: { $0.name.lowercased() == wanted || String($0.id) == wanted }) ?? programs().first(where: { $0.name.lowercased().hasPrefix(wanted) }) else { fail("\(name) doesn't run, or doesn't let agents in") }

let c = NWConnection(to: .unix(path: program.path), using: NWParameters(tls: nil, tcp: NWProtocolTCP.Options()))
c.stateUpdateHandler = { s in if case .failed(let e) = s { fail("\(e)") }; if case .waiting(let e) = s { fail("\(e)") } }
c.start(queue: .global())

/// Lines with answers, as they come.
let answers = AsyncStream<String> { stream in
    @Sendable func read(_ rest: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isDone, error in
            var all = rest + (data ?? Data()), start = all.startIndex
            while let end = all[start...].firstIndex(of: 10) { stream.yield(String(decoding: all[start..<end], as: UTF8.self)); start = end + 1 }
            all = Data(all[start...])
            if isDone || error != nil { stream.finish() } else { read(all) }
        }
    }
    read(Data())
}
/// Asks, and prints the answer. Returns whether it went well.
@MainActor func ask(_ line: String, _ lines: inout AsyncStream<String>.AsyncIterator) async -> Bool {
    // Whoever types in one shell, or runs scripts from it, is one agent, and can undo what they did.
    let line = line.hasPrefix("as ") ? line : "as \(getppid()) " + line
    c.send(content: Data((line + "\n").utf8), completion: .contentProcessed { _ in })
    var isFirst = true, isRight = true
    let isEndless = line.split(separator: " ").contains("watch")
    while let l = await lines.next(isolation: #isolation) {
        if l == "." { if isEndless { continue }; return isRight }
        if isFirst, l.hasPrefix("mistake:") || l.hasPrefix("gone:") || l.hasPrefix("changed in") || l.hasPrefix("disabled:") || l.hasPrefix("this can't") { isRight = false }
        isFirst = false
        FileHandle.standardOutput.write(Data((l + "\n").utf8))
    }
    fail("\(program.name) has ended")
}

/// Puts quotes around what a shell has taken them from.
func quoted(_ s: String) -> String {
    s.contains(where: { $0 == " " || $0 == "\"" || $0 == "\n" }) || s.isEmpty ? "\"" + s.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"").replacing("\n", with: "\\n") + "\"" : s
}

@MainActor func talk() async {
    var lines = answers.makeAsyncIterator()
    if words.count > 1 { exit(await ask(words.dropFirst().map(quoted).joined(separator: " "), &lines) ? 0 : 1) }
    while let line = readLine() { if !line.isEmpty { _ = await ask(line, &lines); FileHandle.standardOutput.write(Data("\n".utf8)) } }
}
await talk()
