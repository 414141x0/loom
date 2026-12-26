// Tests/Embedded/Main.swift
// A program in Embedded Swift with everything but a screen: views with state, bindings and a list, laid out, painted, and used by an agent.
// `Tools/audit.sh` builds and runs it.

import FontLayout
import Loom
import LoomAgents
import LoomFlow
import LoomFoundation
import LoomSystem
import LoomViews

struct Counter: View {
    let name: String
    @State private var count = 0
    var body: some View {
        HStack {
            Text("\(name): \(count)")
            Button("Add to \(name)") { count += 1 }
        }
        .padding(6).glass()
    }
}
struct Place { var city = "Berlin", street = "" }
struct User { var name = "Loom", home = Place() }
extension Part<User, String> {
    static var name: Self { Part { $0(&$1.name) } }
    static var city: Self { Part { $0(&$1.home.city) } }
}
struct Page: View {
    @State private var isOn = false
    @State private var user = User()
    var body: some View {
        VStack(alignment: .leading) {
            Text("Embedded").font(.title)
            ForEach(["one", "two"], id: { $0 }) { Counter(name: $0) }
            Toggle("Sound", isOn: $isOn)
            if isOn { Text("It is on") }
            TextField("Name", text: $user[.name])
            TextField("City", text: $user[.city])
            Text("\(user.name) in \(user.home.city)")
            List(0..<100_000, id: { $0 }, name: "Rows") { Text("row \($0)") }
        }
        .padding()
    }
}

@main struct Main {
    static func main() {
        guard let path = Process.arguments.last, let bytes = Files.read(path), let font = try? TextFont(data: bytes) else { Process.fail("There is no font") }
        var ui = UI(fonts: { _ in FontCascade(font) }) { $0.show { Page() } }
        func check(_ isRight: Bool, _ what: String) { if !isRight { print(Teller().tell(ui.outline(), depth: 9)); Process.fail("wrong: " + what) } }
        func frame(_ time: Double) { _ = ui.update(width: 600, height: 400, scale: 2, time: time) }
        func ask(_ line: String) -> String {
            guard let r = try? Request(line) else { return "mistake" }
            return Teller().answer(r, ui.outline()) ?? ui.answer(r, by: Author(rawValue: 7), Teller())
        }
        frame(0)
        check(ask("find one").contains(text: "one: 0"), "the first state")
        for e in ui.outline().elements where e.label == "Add to one" || e.label == "Sound" { check(ask("press \(e.id.text)").hasPrefix("done"), "press") }
        frame(1)
        check(ask("find one").contains(text: "one: 1"), "state")
        check(ask("find two").contains(text: "two: 0"), "the state of another one")
        check(ask("find is").contains(text: "It is on"), "a binding")
        for e in ui.outline().elements where e.label == "City" { check(ask("set \(e.id.text) Pune").hasPrefix("done"), "set") }
        frame(1.5)
        check(ask("find Loom").contains(text: "Loom in Pune"), "a part of a value")
        check(ui.display.instances.count > 80, "what is painted")

        let start = Clock.uptime
        for i in 0..<100 {
            if let e = ui.outline().elements.first(where: { $0.label == "Add to two" }) { _ = ask("press \(e.id.text)") }
            frame(2 + Double(i) / 60)
        }
        print("Embedded: right, \(((Clock.uptime - start) * 10_000).rounded() / 1000) ms for an outline, an action and a frame")
    }
}
