// loom: looks at programs and uses them, from a terminal or a script.
//
//   loom                        the programs that let agents in
//   loom Gallery look           what is in it; if several run, it takes the number instead of the name
//   loom Gallery press @12      see `loom Gallery help`
//   loom run Gallery            builds it and starts it, and again whenever its sources change; it goes on where it was
//   loom Gallery                reads lines from the input, and answers each
//
// Programs let agents in only if they say so, and only those of the same user.

import LoomSystem

/// Asks, and prints the answer. Returns whether it went well.
func ask(_ line: String, _ program: Meeting.Program, _ client: inout LineClient) -> Bool {
    // Whoever types in one shell, or runs scripts from it, is one agent, and can undo what they did.
    let line = line.hasPrefix("as ") ? line : "as \(Process.parent) " + line
    let isEndless = line.split(separator: " ").contains("watch")
    var isFirst = true, isRight = client.send(line)
    while let answer = client.receive() {
        if answer == "." { if isEndless { continue }; return isRight }
        if isFirst { isRight = !["mistake:", "gone:", "changed in", "disabled:", "this can't"].contains { answer.hasPrefix($0) } }
        isFirst = false
        Descriptor.output.write(answer + "\n")
    }
    Process.fail("\(program.name) has ended")
}

/// Asks each line of the input.
func answerInput(_ program: Meeting.Program, _ client: inout LineClient) {
    var input = Lines(.input)
    while let line = input.next() {
        if line.isEmpty { continue }
        _ = ask(line, program, &client)
        Descriptor.output.write("\n")
    }
}

/// Puts quotes around what a shell has taken them from.
func quoted(_ word: String) -> String {
    guard word.isEmpty || word.utf8.contains(where: { $0 == 0x20 || $0 == 0x22 || $0 == 0x0A }) else { return word }
    var s = "\""
    for c in word.unicodeScalars {
        switch c {
        case "\"", "\\": s += "\\"; s.unicodeScalars.append(c)
        case "\n": s += "\\n"
        default: s.unicodeScalars.append(c)
        }
    }
    return s + "\""
}

let words = Array(Process.arguments.dropFirst()), programs = Meeting.programs
guard let name = words.first else {
    if programs.isEmpty { print("No program lets agents in. One that uses Loom does with Program.run(…, agents: .allowed).") }
    for p in programs { print("\(p.name) (\(p.id))") }
    Process.end()
}
if name == "run" { run(Array(words.dropFirst())) }
if ["help", "--help", "-h"].contains(name) {
    print("loom, loom run <product>, loom <program>, or loom <program> <request>. `loom <program> help` lists the requests.")
    Process.end()
}

let wanted = name.lowercased()
let sameName = programs.filter { $0.name.lowercased() == wanted }, same = sameName.isEmpty ? programs.filter { $0.name.lowercased().hasPrefix(wanted) } : sameName
let program = programs.first { String($0.id) == wanted } ?? same.first
// One of them may be somebody's own, with something in it that isn't for others.
if same.count > 1 { Process.fail("Several programs are called that. Say which: " + same.map { "\($0.id)" }.joined(separator: ", ")) }
guard let program, var client = LineClient(program.path) else { Process.fail("\(name) doesn't run, or doesn't let agents in") }
if words.count > 1 { Process.end(ask(words.dropFirst().map(quoted).joined(separator: " "), program, &client)) }
answerInput(program, &client)
