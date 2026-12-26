// Runs a program while somebody works on it.

import LoomSystem

/// Builds a program and starts it. When its sources change, it is built again, and goes on where it was.
///
/// The new one is started by itself, so that whatever was changed is what runs: types, stored properties, other packages. What the views knew is
/// handed over: their state, how far they were scrolled, and where the windows were. If it can't be built, the old one stays.
///
/// Between both, that is in a file that only the user can read. The new program removes it as soon as it has read it.
func run(_ words: [String]) -> Never {
    let swift = words.first == "--swift" ? words[1] : "swift", words = words.first == "--swift" ? Array(words.dropFirst(2)) : words
    guard let product = words.first else { Process.fail("loom run needs the name of a program in this package") }
    let folder = "Sources", state = Files.temporaryFolder + "loom-\(Process.id).json"
    // Where something is in an interface is told by hashes, which are other ones each time a program runs, unless it is told not to do so.
    Process.set("SWIFT_DETERMINISTIC_HASHING", "1"); Process.set("LOOM_STATE", state)

    func build() -> Bool { Child([swift, "build", "--product", product])?.waits() ?? false }
    func start() -> Child {
        guard let c = Child([swift, "run", "--skip-build", product] + words.dropFirst()) else { Process.fail("\(swift) can't be started") }
        return c
    }
    var seen = Files.lastChange(in: folder, of: ".swift")
    if !build() { Process.end(false) }
    var child = start()
    while true {
        Process.sleep(0.3)
        if let r = child.outcome { Files.remove(state); Process.end(r == 0) }
        let now = Files.lastChange(in: folder, of: ".swift")
        if now <= seen { continue }
        seen = now
        let began = Clock.uptime
        if !build() { continue }
        end(child)
        child = start()
        print("\(product) goes on, \(Int((Clock.uptime - began) * 1000)) ms after the change")
    }
}

/// Lets a program write down what it knows, and end. Whoever doesn't answer isn't waited for.
private func end(_ child: Child) {
    let client = Meeting.programs.first { $0.isProcess(child.id) }.flatMap { LineClient($0.path) }
    if client?.send("rest") == true { for _ in 0..<100 { if child.outcome != nil { return }; Process.sleep(0.03) } }
    child.stop()
    _ = child.waits()
}
