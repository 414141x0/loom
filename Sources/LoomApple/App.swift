// LoomApple/App.swift
// Where a program begins.

public import Loom
public import LoomFlow
public import LoomLight
import LoomMedia
public import LoomViews
#if canImport(AppKit)
import AppKit
#else
import AVFAudio
import UIKit
#endif

/// A program with windows.
///
///     Program.run("Notes", agents: .allowed) { app in
///         app.window("Notes", width: 900, height: 600) { ui in ui.text("Hello") }
///     }
@MainActor public final class Program {
    public enum Agents: Sendable {
        case none
        /// Other programs of the same user can see the windows and use them, through a socket that only this user can open.
        case allowed
    }
    struct Window { var title: String, width: Double, height: Double, body: (inout UI) -> Void }

    let name: String
    /// The light in which all windows are seen: what the person has chosen for the system, unless the program changes it.
    ///
    ///     Picker("Light", selection: Binding(Program.appearance), options: Appearance.allCases) { "\($0)" }
    public static let appearance = Cell(Appearance.system)
    var windows: [Window] = []
    var hub: Hub?
    static var shared: Program?

    private init(_ name: String, _ agents: Agents) {
        self.name = name
        if agents == .allowed || Rest.path != nil { hub = Hub(name) }
    }

    /// Adds a window. Several can show the same cells. Where there is only one window, it is the first.
    public func window(_ title: String, width: Double = 900, height: Double = 640, _ body: @escaping (inout UI) -> Void) {
        let w = Window(title: title, width: width, height: height, body: body)
        windows.append(w)
        if isRunning { open(w) }
    }
    private(set) var isRunning = false
    func begin() { isRunning = true; for w in windows { open(w) } }

    /// Runs the program. It doesn't return.
    public static func run(_ name: String, agents: Agents = .none, _ body: (Program) -> Void) -> Never {
        let app = Program(name, agents)
        shared = app
        Storage.shared.read = { UserDefaults.standard.string(forKey: $0) }
        Storage.shared.write = { UserDefaults.standard.set($1, forKey: $0) }
        #if !canImport(AppKit)
        // A film is heard even if the phone is to be silent, as with every other player.
        Player.willBeHeard = { let s = AVAudioSession.sharedInstance(); if s.category != .playback { try? s.setCategory(.playback, mode: .moviePlayback) }; try? s.setActive(true) }
        #endif
        Rest.begin()
        Rest.previous?.appearance?.restore(appearance)
        body(app)
        app.main()
    }
}

// MARK: - The same with views

extension Program {
    public func window(_ title: String, width: Double = 900, height: Double = 640, @ViewBuilder _ view: @escaping () -> some View) {
        window(title, width: width, height: height) { ui in ui.show(view) }
    }
}

/// A program made of views.
///
///     @main struct Notes: App {
///         var body: some Scene { WindowGroup("Notes") { ContentView() } }
///     }
@MainActor public protocol App {
    associatedtype Body: Scene
    init()
    @SceneBuilder var body: Body { get }
    /// Whether agents may see it and use it. Nobody may, unless it says so.
    static var agents: Program.Agents { get }
}
extension App {
    public static var agents: Program.Agents { .none }
    public static func main() { Program.run("\(Self.self)", agents: agents) { p in Self().body.open(in: p) } }
}

@MainActor public protocol Scene { func open(in program: Program) }
/// A window with views in it.
public struct WindowGroup<Content: View>: Scene {
    let title: String, width: Double, height: Double, content: () -> Content
    public init(_ title: String = "", width: Double = 900, height: Double = 640, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.width = width; self.height = height; self.content = content
    }
    public func open(in program: Program) { program.window(title.isEmpty ? program.name : title, width: width, height: height, content) }
}
public struct Scenes: Scene {
    let all: [any Scene]
    public func open(in program: Program) { for s in all { s.open(in: program) } }
}
@resultBuilder public enum SceneBuilder {
    public static func buildBlock<S: Scene>(_ s: S) -> S { s }
    public static func buildBlock(_ s: any Scene...) -> Scenes { Scenes(all: s) }
}
