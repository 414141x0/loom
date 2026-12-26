// Tests/Embedded/Birds.swift
// Backyard Birds in Embedded Swift, without a screen: all of its pages are laid out with their pictures, and somebody looks around in them.
// `Tools/audit.sh` builds it together with the files of the example, and runs it.

import FontLayout
import Loom
import LoomAgents
import LoomFlow
import LoomFoundation
import LoomSystem
import LoomViews

@main struct Birds {
    static func main() {
        guard let path = Process.arguments.last, let bytes = Files.read(path), let font = try? TextFont(data: bytes) else { Process.fail("There is no font") }
        var ui = UI(fonts: { _ in FontCascade(font) }) { $0.show { ContentView() } }, time = 0.0
        func frame() { time += 1; _ = ui.update(width: 1000, height: 720, scale: 2, time: time) }
        func press(_ label: String) {
            guard let e = ui.outline().elements.last(where: { $0.label == label && !$0.actions.isEmpty }) else { print(Teller().tell(ui.outline(), depth: 30)); Process.fail("There is no \(label)") }
            guard let r = try? Request("press \(e.id.text)"), ui.answer(r, by: Author(rawValue: 7), Teller()).hasPrefix("done") else { Process.fail("\(label) can't be pressed") }
        }
        frame()
        for (page, what) in [("Birds", "Hummingbird"), ("Plants", "Foxglove"), ("Account", "Ravi Patel"), ("Backyards", "Bird Springs")] {
            press(page); frame(); frame()
            if !ui.outline().elements.contains(where: { $0.label.contains(text: what) || $0.value.contains(text: what) }) { print(Teller().tell(ui.outline(), depth: 30)); Process.fail("There is no \(what) in \(page)") }
        }
        print("Backyard Birds in Embedded Swift: right")
    }
}
