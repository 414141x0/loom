// Backyard Birds, a sample app of Apple's, made with Loom. Its pictures and its words are theirs; see Art/LICENSE.txt.

import Loom
import LoomApple
import LoomViews

Program.run("Backyard Birds", agents: .allowed) { app in
    app.window("Backyard Birds", width: 1000, height: 720) { ui in
        ui.setAccent(Color(0x5E5CE6))
        ui.show { ContentView() }
    }
}
