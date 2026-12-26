// LoomApple/App.swift
// Where a program begins.

public import Loom
public import LoomFlow
public import LoomViews
#if canImport(AppKit)
import AppKit
#else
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
    struct Window { var title: String, width: Double, height: Double, shift: Cell<Float>?, body: (inout UI) -> Void }

    let name: String
    var windows: [Window] = []
    var hub: Hub?
    static var shared: Program?

    private init(_ name: String, _ agents: Agents) {
        self.name = name
        if agents == .allowed { hub = Hub(name) }
    }

    /// Adds a window. Several can show the same cells. Where there is only one window, it is the first.
    /// - Parameter shift: Hours to add to the time that the sky shows. Without it, it is now.
    public func window(_ title: String, width: Double = 900, height: Double = 640, shift: Cell<Float>? = nil, _ body: @escaping (inout UI) -> Void) {
        let w = Window(title: title, width: width, height: height, shift: shift, body: body)
        windows.append(w)
        if isRunning { open(w) }
    }
    private(set) var isRunning = false
    func begin() { isRunning = true; for w in windows { open(w) }; hub?.start() }

    /// Runs the program. It doesn't return.
    public static func run(_ name: String, agents: Agents = .none, _ body: (Program) -> Void) -> Never {
        let app = Program(name, agents)
        shared = app
        body(app)
        app.main()
    }
}

// MARK: - The same with views

extension Program {
    public func window(_ title: String, width: Double = 900, height: Double = 640, shift: Cell<Float>? = nil, @ViewBuilder _ view: @escaping () -> some View) {
        window(title, width: width, height: height, shift: shift) { ui in ui.show(view) }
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
    public init(_ title: String = "", width: Double = 900, height: Double = 640, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.width = width; self.height = height; self.content = content }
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
