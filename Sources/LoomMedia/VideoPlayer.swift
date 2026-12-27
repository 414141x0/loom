// LoomMedia/VideoPlayer.swift
// A film on the screen, and what to do with it.

import FontLayout
public import Loom
import LoomFoundation
import LoomLight
import LoomSystem
public import LoomViews
import Movies
import VectorSymbols
import _Concurrency

/// Shows the film of a player, with controls that come when somebody looks for them.
///
///     @State private var player = Player(path: "/films/birds.mp4")
///     var body: some View { VideoPlayer(player, label: "Birds at the feeder") }
///
/// Space plays and pauses, arrows go ten seconds back and on, and M turns the sound off. What `overlay` makes is over the film and below the controls.
public struct VideoPlayer<Overlay: View>: View {
    private let player: Player, label: String, overlay: Overlay
    private var fit = Fit.fit, hasControls = true, hasKeys = true
    @State private var isShown = true
    /// When somebody was here last, and how often the time for that began anew.
    @State private var seen = 0.0
    @State private var visits = 0

    /// - Parameter label: What is to be seen, for those who can't.
    public init(_ player: Player, label: String = "", @ViewBuilder overlay: () -> Overlay) { self.player = player; self.label = label; self.overlay = overlay() }
    private func with(_ change: (inout VideoPlayer) -> Void) -> VideoPlayer { var v = self; change(&v); return v }
    /// Covers all the room there is. What doesn't fit is cut off.
    public func scaledToFill() -> VideoPlayer { with { $0.fit = .fill } }
    /// - Parameter isShown: Without controls, it is only a moving picture, such as one behind a title.
    public func controls(_ isShown: Bool) -> VideoPlayer { with { $0.hasControls = isShown } }
    /// Leaves keys to others, where there is more than one film.
    public func ignoresKeys(_ isDeaf: Bool = true) -> VideoPlayer { with { $0.hasKeys = !isDeaf } }

    public var body: some View {
        let isVisible = hasControls && player.status == .ready && (isShown || !player.isPlaying)
        ZStack(alignment: .bottom) {
            film
            overlay
            if player.status == .loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            if player.status == .failed { Label("This film can't be played", symbol: .warning).padding(.horizontal, 14).padding(.vertical, 9).glass(.floating, radius: 18).frame(maxWidth: .infinity, maxHeight: .infinity) }
            VStack(spacing: 10) {
                if !player.caption.isEmpty { Said(text: player.caption) }
                if isVisible { Controls(player: player, keys: hasKeys).transition(.opacity) }
            }.padding(12)
        }
        .onPointerMove { p in
            // Not with every step of the pointer, or all of this would be made again each time.
            if p == nil { seen = 0; if player.isPlaying { isShown = false } } else if !isShown || Clock.uptime - seen > 0.5 { visit() }
        }
        .after(player.isPlaying && isShown ? 2.5 : nil, id: visits) { isShown = false }
    }
    private func visit() { seen = Clock.uptime; visits += 1; isShown = true }

    @ViewBuilder private var film: some View {
        if hasControls {
            Screen(player: player, fit: fit, label: label)
                .onTapGesture { if isShown || !player.isPlaying { player.toggle() }; visit() }
                .accessibilityLabel(label.isEmpty ? "Film" : label)
                // Those who can't see that there are controls don't have to bring them back first.
                .accessibilityAction(named: "Back ten seconds") { player.skip(-10) }
                .accessibilityAction(named: "On ten seconds") { player.skip(10) }
        } else { Screen(player: player, fit: fit, label: label) }
    }
}
extension VideoPlayer where Overlay == EmptyView {
    public init(_ player: Player, label: String = "") { self.init(player, label: label) { EmptyView() } }
}

/// The pictures alone.
private struct Screen: Primitive {
    let player: Player, fit: Fit, label: String
    func _make(_ box: Box, _ ui: inout UI) {
        let (isReady, moment) = Scope.reading(&ui) { (player.status == .ready, player.moment) }
        let s = box.style.fills()
        guard isReady, player.size != .zero else { return ui.container(s) { _ in } }
        ui.film(player.reel, width: player.size.x, height: player.size.y, quarterTurns: player.turns, moment: moment, fit, label: label, s)
    }
}

/// What is said. It is dark in any light, as films are, and never wider than one reads at a glance.
private struct Said: View {
    let text: String
    var body: some View {
        Text(text).font(TextLook(18).aligned(.center)).fontWeight(560).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6).background(Color.black.opacity(0.72), radius: 9).frame(maxWidth: 640)
    }
}

/// Buttons, and the time as a line that can be pulled.
private struct Controls: View {
    let player: Player, keys: Bool
    var body: some View {
        ViewThatFits {
            HStack(spacing: 8) { buttons; time.frame(minWidth: 240); if hasSound { mute; volume }; more }
            // In a narrow film, the time has a line of its own.
            VStack(spacing: 2) { time; ZStack { HStack { if hasSound { mute }; Spacer(); more }; buttons } }.frame(maxWidth: 420)
        }
        .padding(.horizontal, 12).padding(.vertical, 6).glass(.floating, radius: 24).frame(maxWidth: 720)
    }
    private var buttons: some View {
        HStack(spacing: 8) {
            button("Back ten seconds", .skipBack, KeyChord(.left)) { player.skip(-10) }
            button(player.isPlaying ? "Pause" : "Play", player.isPlaying ? .pause : .playFilled, KeyChord(.space), size: 21) { player.toggle() }
            button("On ten seconds", .skipForward, KeyChord(.right)) { player.skip(10) }
        }
    }
    private var time: some View {
        HStack(spacing: 8) {
            Text(player.time.clock).monospacedDigit().font(.caption)
            Slider("Time", value: Binding(get: { player.time }, set: { player.scrub(to: $0) }), in: 0...max(player.duration, 0.01))
            Text("\u{2212}" + max(player.duration - player.time, 0).clock).monospacedDigit().font(.caption)
        }
    }
    private var hasSound: Bool { !player.languages.isEmpty }
    private var mute: some View {
        button(player.isMuted ? "Sound on" : "Sound off", player.isMuted ? .speakerOff : .speaker, KeyChord(.character(109))) { player.setMuted(!player.isMuted) }
    }
    private var volume: some View { Slider("Volume", value: Binding(get: { player.isMuted ? 0 : player.volume }, set: { player.setVolume($0) })).frame(width: 70) }
    private var more: some View {
        Menu("More", symbol: .more) {
            Menu("Speed") { ForEach([0.5, 1, 1.25, 1.5, 2], id: { $0 }) { v in choice(v == 1 ? "As it is" : "\(v == 0.5 ? "\u{00BD}" : v == 1.25 ? "1\u{00BC}" : v == 1.5 ? "1\u{00BD}" : "2") times", player.speed == v) { player.setSpeed(v) } } }
            if player.languages.count > 1 {
                Menu("Language") { ForEach(0..<player.languages.count) { i in choice(player.languages[i], player.language == i) { player.setLanguage(i) } } }
            }
            if !player.captionLanguages.isEmpty {
                Menu("Captions", symbol: .captions) {
                    choice("Off", player.captionLanguage == nil) { player.setCaptionLanguage(nil) }
                    ForEach(0..<player.captionLanguages.count) { i in choice(player.captionLanguages[i] == "und" ? "On" : player.captionLanguages[i], player.captionLanguage == i) { player.setCaptionLanguage(i) } }
                }
            }
        }.buttonStyle(.borderless)
    }
    @ViewBuilder private func button(_ title: String, _ symbol: Symbol, _ key: KeyChord, size: Float = 18, _ action: @escaping () -> Void) -> some View {
        let b = Button(title, symbol: symbol, action: action).titles(false).buttonStyle(.borderless).symbolStyle(.symbol(size).bold).help(title)
        if keys { b.keyboardShortcut(key) } else { b }
    }
    private func choice(_ title: String, _ isChosen: Bool, _ action: @escaping () -> Void) -> some View { Button(title, symbol: isChosen ? .check : nil, action: action) }
}

extension Double {
    /// 1:02:03
    fileprivate var clock: String {
        let s = Int(max(self, 0)), m = s / 60 % 60, h = s / 3600
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return h > 0 ? "\(h):\(two(m)):\(two(s % 60))" : "\(m):\(two(s % 60))"
    }
}
