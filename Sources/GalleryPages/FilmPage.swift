// GalleryPages/FilmPage.swift
// Films and sound from the files of whoever looks at this.

import LoomMedia
import LoomSystem
import LoomViews

struct FilmPage: View {
    @State private var path = Process.variable("FILM") ?? ""
    @State private var player: Player? = Process.variable("FILM").map { Player(path: $0, loops: true) }
    var body: some View {
        Sheet("Film", "H.264 and H.265, decoded here on the cores of the processor. Each picture is painted when it is its turn, whatever the program does meanwhile.") {
            HStack {
                TextField("The path of a film or a sound", text: $path).onSubmit { open() }
                Button("Open", symbol: .play) { open() }
            }
            if let player { VideoPlayer(player, label: "Your film").cornerRadius(18).frame(height: 400) }
        }
    }
    private func open() { player = Player(path: path, loops: true); player?.play() }
}
