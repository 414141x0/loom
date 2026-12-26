// Gallery: shows what there is. Both windows show the same values.

import Loom
import LoomApple
import LoomFlow

let model = Gallery()

Program.run("Gallery", agents: .allowed) { app in
    app.window("Gallery", width: 980, height: 720, shift: model.shift) { ui in model.body(&ui) }
    if CommandLine.arguments.contains("two") { app.window("Second", width: 700, height: 500) { ui in model.body(&ui) } }
}
