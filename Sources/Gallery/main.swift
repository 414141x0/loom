// Gallery: shows what there is. Two windows show the same values.

import GalleryPages
import Loom
import LoomApple
import LoomLight
import LoomViews

Program.run("Gallery", agents: .allowed) { app in
    app.window("Gallery", width: 1000, height: 740) { Everything() }
    if CommandLine.arguments.contains("two") { app.window("Second", width: 700, height: 500) { Everything() } }
}

struct Everything: View {
    var body: some View {
        ZStack(alignment: .topTrailing) {
            GalleryView()
            Menu("Light", symbol: .sun) {
                ForEach(Appearance.allCases, id: { "\($0)" }) { a in Button("\(a)".prefix(1).uppercased() + "\(a)".dropFirst()) { Binding(Program.appearance).wrappedValue = a } }
            }.padding(12)
        }
    }
}
