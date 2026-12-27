// LoomApple/Surface.swift
// An interface in a window: what all of Apple's platforms have in common.

import FontLayout
public import Loom
import LoomFlow
import LoomFoundation
import LoomLight
import LoomSystem
import QuartzCore

/// An interface, and the stage on which it is seen.
///
/// The main actor only makes what is new, and hands it over. ``Stage`` paints it.
@MainActor public final class Surface {
    public var ui: UI
    let stage = Stage(.shared)
    /// Called after what can be told about has changed.
    var changed: () -> Void = {}
    /// Called when another light needs another look of what the system adds, such as the clock. `nil` is what the person has chosen.
    var turned: (_ isDark: Bool?) -> Void = { _ in }
    private var told: UInt32 = 0, isShown = false, isAsked = false, isNew = false
    private(set) var width: Float = 0, height: Float = 0, scale: Float = 1
    /// Points of the platform in a point of the interface. Everything grows with it, and stays sharp.
    private(set) var zoom: Float = 1
    /// Which light it is seen in, and whether the person has chosen dark for the whole system.
    private let appearance: Cell<Appearance>
    var isSystemDark = false { didSet { if isSystemDark != oldValue { seen = nil; wake() } } }
    private var seen: Appearance?, tasks: [Task<Void, Never>] = []

    /// How long the last update took this thread, in seconds.
    public private(set) var updateTime = 0.0
    /// How many frames were painted. It goes on when this thread doesn't.
    public var frames: Int { stage.frames }

    init(_ appearance: Cell<Appearance>, _ body: @escaping (inout UI) -> Void) {
        self.appearance = appearance
        ui = UI(fonts: systemFonts) { ui in _ = ui[appearance]; body(&ui) }
        ui.flow.wake = { [weak self] in MainActor.assumeIsolated { self?.wake() } }
        ui.advance(to: Clock.uptime)
    }

    // MARK: - The window

    /// Starts when it is in a window, and ends with `nil`.
    func show(with link: CADisplayLink?) {
        for t in tasks { t.cancel() }
        tasks = []; isShown = link != nil
        guard let link else { return stage.stop() }
        stage.start(link)
        lookUp()
        tasks = [
            Task.immediate { [weak self, ticks = stage.ticks] in for await _ in ticks { self?.refresh() } },
            // The sun moves a quarter of a degree in a minute, which is as fine as anybody sees.
            Task.immediate { [weak self] in while (try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))) != nil { self?.lookUp() } },
        ]
        wake()
    }
    func resize(width: Double, height: Double, scale: Double, zoom: Double = 1) {
        self.width = Float(width / zoom); self.height = Float(height / zoom); self.scale = Float(scale * zoom); self.zoom = Float(zoom)
        stage.layer.contentsScale = scale
        stage.layer.drawableSize = CGSize(width: max(1, width * scale), height: max(1, height * scale))
        wake()
    }

    /// About where this is, without asking anybody: the city that the time zone is named after.
    /// Without one, noon is when the sun is over the middle of the zone.
    private static let place = Zone.place.flatMap { Place(iso6709: $0) } ?? Place(latitude: 40, longitude: Zone.offset * 15)
    /// Looks at the sky.
    private func lookUp() { ui.setToday(Zone.current.moment(at: Clock.now).day); ui.setDaylight(Daylight(at: Clock.now, from: Self.place)); if appearance.value == .adaptive { seen = nil }; wake() }
    /// Takes the light that was chosen.
    private func light() {
        let a = appearance.value, wipes = stage.frames > 0
        if a == seen { return }
        seen = a
        switch a {
        case .system: ui.setLighting(isSystemDark ? .dark : .light, wipes: wipes); turned(nil)
        case .light: ui.setLighting(.light, wipes: wipes); turned(false)
        case .dark: ui.setLighting(.dark, wipes: wipes); turned(true)
        case .adaptive: ui.setLighting(Lighting(Daylight(at: Clock.now, from: Self.place)), wipes: wipes); turned(ui.lighting.isDark)
        }
    }

    /// A length or place of the platform in the interface, and back.
    func inside(_ v: Double) -> Float { Float(v) / zoom }
    func outside(_ v: Float) -> Double { Double(v * zoom) }
    func outside(_ f: UI.Frame) -> CGRect { CGRect(x: outside(f.x), y: outside(f.y), width: outside(f.width), height: outside(f.height)) }

    // MARK: - Updating

    /// Changes something, and shows it with the next frame.
    @discardableResult func with<R>(_ body: (inout UI) -> R) -> R {
        ui.advance(to: Clock.uptime)
        defer { wake() }
        return body(&ui)
    }

    /// Asks for an update. All that happens until this thread has a moment is in one.
    func wake() {
        if isAsked { return }
        isAsked = true
        Task.immediate { [weak self] in await Task.yield(); self?.refresh() }
    }

    /// Brings the interface up to date and hands it over.
    func refresh() {
        isAsked = false
        guard isShown, width > 0, height > 0 else { return }
        light()
        let start = Clock.uptime
        update(at: start)
        stage.take(&ui.display, isFollowed: ui.needsTicks, isNew: isNew)
        isNew = false
        updateTime = Clock.uptime - start
        if ui.nextMoment != alarm.time { setAlarm(ui.nextMoment) }
    }
    private var alarm: (time: Double?, task: Task<Void, Never>?) = (nil, nil)
    /// Sleeps until something is to be done that nobody else will ask for.
    private func setAlarm(_ time: Double?) {
        alarm.task?.cancel()
        alarm = (time, time.map { t in
            Task.immediate { [weak self] in
                guard (try? await Task.sleep(for: .seconds(max(t - Clock.uptime, 0)))) != nil else { return }
                self?.alarm.time = nil
                self?.wake()
            }
        })
    }
    /// Does so at once, and paints it on this thread. The new picture and the new size of the window are seen together.
    func refreshNow() {
        refresh()
        stage.paintNow()
    }
    /// How far things were scrolled when the program ran before.
    var scrolls: [Identity: SIMD2<Double>] = [:]
    func update(at time: Double) {
        if !scrolls.isEmpty {
            // Rows are measured when they are first seen, and only then it is known how far one can go.
            for _ in 0..<2 { _ = ui.update(width: width, height: height, scale: scale, time: time); ui.scroll(to: scrolls) }
            scrolls = [:]
        }
        if ui.update(width: width, height: height, scale: scale, time: time) { isNew = true }
        if ui.epoch != told { told = ui.epoch; changed() }
    }
}

extension String {
    /// Words that are spelled wrong, by asking for the next one after a place until there is none.
    func misspelled(_ next: (_ after: Int) -> NSRange) -> [Range<Int>] {
        var all: [Range<Int>] = [], at = 0
        while at < utf16.count {
            let r = next(at)
            guard r.length > 0, r.location >= at, let u = utf8Range(r) else { break }
            all.append(u); at = r.location + r.length
        }
        return all
    }
    /// A range that is counted in UTF-16, as the system does, in UTF-8, as texts here do.
    func utf8Range(_ r: NSRange) -> Range<Int>? {
        guard r.location != NSNotFound, let s = Range(r, in: self) else { return nil }
        return utf8.distance(from: startIndex, to: s.lowerBound)..<utf8.distance(from: startIndex, to: s.upperBound)
    }
}
