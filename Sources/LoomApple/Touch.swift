// LoomApple/Touch.swift
// The same for iPhone, iPad and Vision Pro. Nothing here decides what anything looks like.

#if !canImport(AppKit)
import FontLayout
import Loom
import LoomFlow
import LoomLayout
import QuartzCore
import UIKit

extension Program {
    func main() -> Never {
        _ = unsafe UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
        exit(0)
    }
    /// Scenes open the windows here.
    func open(_ w: Window) {}
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Program.shared?.begin(); return true
    }
    func application(_ a: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: s.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let s = scene as? UIWindowScene, let app = Program.shared, let w = app.windows.first else { return }
        let v = HostView(w.body), n = UIWindow(windowScene: s), c = UIViewController(), k = (app.hub?.surfaces.keys.max() ?? 0) + 1
        c.view = v
        n.rootViewController = c
        n.makeKeyAndVisible()
        window = n
        app.hub?.surfaces[k] = (w.title, v.surface)
        v.surface.changed = { [weak app, weak v] in app?.hub?.changed(k); v?.outlineChanged() }
    }
}

/// What is in a window.
final class HostView: UIView, UIKeyInput, UIGestureRecognizerDelegate {
    let surface: Surface
    private var known: [NodeID: AccessElement] = [:]
    /// The finger that uses the interface, and whether it scrolls by now.
    private var finger: UITouch?, last = CGPoint.zero, isScrolling = false

    init(_ body: @escaping (inout UI) -> Void) {
        surface = Surface(Program.appearance, body)
        super.init(frame: .zero)
        layer.addSublayer(surface.stage.layer)
        surface.ui.services.copy = { UIPasteboard.general.string = $0 }
        surface.ui.services.open = { if let u = URL(string: $0) { UIApplication.shared.open(u) } }
        if let l = NSLocale.preferredLanguages.first { surface.ui.setLocale(Locale(l)) }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(scroll))
        pan.allowedScrollTypesMask = .all
        pan.cancelsTouchesInView = true
        pan.delegate = self
        addGestureRecognizer(pan)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold))
        hold.cancelsTouchesInView = false
        addGestureRecognizer(hold)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover)))
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (v: HostView, _) in v.setNeedsLayout() }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (v: HostView, _) in v.heed() }
        NotificationCenter.default.addObserver(self, selector: #selector(heed), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(heedPower), name: .NSProcessInfoPowerStateDidChange, object: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else { return surface.show(with: nil) }
        // The clock above is written in the ink of the interface.
        surface.turned = { [weak window] in window?.overrideUserInterfaceStyle = $0.map { $0 ? .dark : .light } ?? .unspecified }
        surface.show(with: CADisplayLink(target: surface.stage, selector: #selector(Stage.frame)))
        heed()
    }
    /// It comes from any thread. Who saves power wants less to move.
    @objc private nonisolated func heedPower() { Task { await self.heed() } }
    /// Takes in what the person has told the system about colours, motion and contrast.
    @objc private func heed() {
        if window?.overrideUserInterfaceStyle == .unspecified { surface.isSystemDark = traitCollection.userInterfaceStyle == .dark }
        let isStrong = traitCollection.accessibilityContrast == .high
        surface.with { $0.setNeeds(lessMotion: UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled, moreContrast: isStrong) }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let r = bounds
        CATransaction.begin(); CATransaction.setDisableActions(true)
        surface.stage.layer.frame = r
        // Everything is as large as the user wants texts to be.
        let zoom = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traitCollection).pointSize / 13
        surface.resize(width: r.width, height: r.height, scale: traitCollection.displayScale, zoom: zoom)
        CATransaction.commit()
        let i = safeAreaInsets
        surface.ui.setInsets(Edges(start: surface.inside(i.left), top: surface.inside(i.top), end: surface.inside(i.right), bottom: surface.inside(i.bottom)))
        surface.wake()
    }
    private func inside(_ p: CGPoint) -> (x: Float, y: Float) {
        (surface.inside(p.x), surface.inside(p.y))
    }

    // MARK: - Fingers and pointers

    private func pass(_ phase: PointerPhase, _ p: CGPoint, clicks: Int = 1, isFinger: Bool = true) {
        let p = inside(p)
        surface.with { $0.pointer(phase, x: p.x, y: p.y, clicks: clicks, isFinger: isFinger) }
        // The keyboard is there while something is written.
        let wantsKeys = surface.ui.withFocusedText { _ in true } == true
        if wantsKeys, !isFirstResponder { becomeFirstResponder() }
        if !wantsKeys, isFirstResponder { resignFirstResponder() }
    }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) {
        guard finger == nil, let f = t.first else { return }
        finger = f
        pass(.down, f.location(in: self), clicks: f.tapCount)
    }
    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) { if let f = finger, t.contains(f) { pass(.moved, f.location(in: self)) } }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let f = finger, t.contains(f) else { return }
        finger = nil
        pass(.up, f.location(in: self)); pass(.left, .zero)
    }
    /// It turned out to be a scroll: nothing is pressed.
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let f = finger, t.contains(f) else { return }
        finger = nil
        pass(.up, CGPoint(x: -1e4, y: -1e4)); pass(.left, .zero)
    }
    /// What is dragged, such as a slider, doesn't scroll, nor does a finger that chooses a text.
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { !(g is UIPanGestureRecognizer) || !(surface.ui.isDragging || surface.ui.isChoosing) }
    @objc private func scroll(_ g: UIPanGestureRecognizer) {
        let p = inside(g.location(in: self)), d = g.translation(in: self), dx = surface.inside(d.x), dy = surface.inside(d.y)
        g.setTranslation(.zero, in: self)
        let v = g.velocity(in: self), isDone = [.ended, .cancelled, .failed].contains(g.state), fast = SIMD2(surface.inside(v.x), surface.inside(v.y))
        surface.with { ui in
            if g.state == .began { ui.scroll(x: p.x, y: p.y, dx: 0, dy: 0, .began) }
            ui.scroll(x: p.x, y: p.y, dx: dx, dy: dy, .moved)
            if isDone { ui.scroll(x: p.x, y: p.y, dx: fast.x, dy: fast.y, .ended) }
        }
    }
    @objc private func hold(_ g: UILongPressGestureRecognizer) {
        if g.state == .began, !surface.ui.isDragging { pass(.menu, g.location(in: self)) }
    }
    @objc private func hover(_ g: UIHoverGestureRecognizer) { pass(g.state == .ended ? .left : .moved, g.location(in: self), isFinger: false) }

    // MARK: - Keys

    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { surface.ui.withFocusedText { $0.text.count > 0 } ?? false }
    func insertText(_ s: String) {
        if s == "\n", surface.with({ $0.key(KeyChord(.enter)) }) { return }
        surface.with { _ = $0.editText { $0.insert(s) } }
    }
    func deleteBackward() { if surface.with({ $0.key(KeyChord(.delete)) }) { return }; surface.with { _ = $0.editText { $0.delete() } } }

    override func pressesBegan(_ presses: Set<UIPress>, with e: UIPressesEvent?) {
        let isTyping = surface.ui.withFocusedText { _ in true } ?? false
        for p in presses {
            guard let k = p.key.flatMap(chord), !isTyping || k.key == .tab || k.key == .escape || k.modifiers.contains(.command) else { continue }
            if surface.with({ $0.key(k) }) { return }
        }
        super.pressesBegan(presses, with: e)
    }
    private func chord(_ k: UIKey) -> KeyChord? {
        var m: Modifiers = []
        if k.modifierFlags.contains(.command) { m.insert(.command) }
        if k.modifierFlags.contains(.shift) { m.insert(.shift) }
        if k.modifierFlags.contains(.alternate) { m.insert(.option) }
        if k.modifierFlags.contains(.control) { m.insert(.control) }
        let key: Key
        switch k.keyCode {
        case .keyboardTab: key = .tab
        case .keyboardReturnOrEnter: key = .enter
        case .keyboardEscape: key = .escape
        case .keyboardSpacebar: key = .space
        case .keyboardUpArrow: key = .up
        case .keyboardDownArrow: key = .down
        case .keyboardLeftArrow: key = .left
        case .keyboardRightArrow: key = .right
        case .keyboardPageUp: key = .pageUp
        case .keyboardPageDown: key = .pageDown
        case .keyboardHome: key = .home
        case .keyboardEnd: key = .end
        default:
            guard let c = k.charactersIgnoringModifiers.lowercased().unicodeScalars.first else { return nil }
            key = .character(c.value)
        }
        return KeyChord(key, m)
    }

    // MARK: - Accessibility

    override var accessibilityElements: [Any]? {
        get {
            // In the order in which they are read, without those that only hold others.
            let o = surface.ui.outline()
            return o.elements.filter { ![.none, .window, .group, .scroll, .list, .row, .command, .popover].contains($0.role) }.map { e in
                let a = known[e.id] ?? AccessElement(accessibilityContainer: self)
                known[e.id] = a
                a.told = e; a.view = self
                return a
            }
        }
        set {}
    }
    func outlineChanged() {
        if !UIAccessibility.isVoiceOverRunning { known = [:]; return }
        known = known.filter { surface.ui.isAlive($0.key) }
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }
    fileprivate func onScreen(_ f: UI.Frame) -> CGRect {
        UIAccessibility.convertToScreenCoordinates(surface.outside(f).offsetBy(dx: surface.stage.layer.frame.minX, dy: surface.stage.layer.frame.minY), in: self)
    }
}

/// An element as VoiceOver sees it.
final class AccessElement: UIAccessibilityElement {
    var told: Outline.Element?
    weak var view: HostView?

    @discardableResult private func act(_ a: Command.Action) -> Bool {
        guard let told, let r = view?.surface.with({ $0.apply(Command(told.id, a, by: .person, isConfirmed: true)) }) else { return false }
        if case .done = r { return true }
        return false
    }
    override var accessibilityLabel: String? { get { told?.label } set {} }
    override var accessibilityValue: String? { get { told?.value } set {} }
    override var accessibilityFrame: CGRect { get { told.flatMap { view?.onScreen($0.frame) } ?? .zero } set {} }
    override var accessibilityTraits: UIAccessibilityTraits {
        get {
            guard let told else { return .none }
            var t: UIAccessibilityTraits = switch told.role {
            case .button: .button
            case .link: .link
            case .toggle: [.button, .toggleButton]
            case .slider: .adjustable
            case .image: .image
            case .heading: .header
            case .text: .staticText
            default: .none
            }
            if told.state.contains(.disabled) { t.insert(.notEnabled) }
            if told.state.contains(.selected) { t.insert(.selected) }
            return t
        }
        set {}
    }
    override func accessibilityActivate() -> Bool { act(told?.role == .field ? .focus : .press) }
    private func step(_ d: Float) { if let v = told.flatMap({ Float($0.value) }) { act(.set("\(v + d)")) } }
    override func accessibilityIncrement() { step(0.05) }
    override func accessibilityDecrement() { step(-0.05) }
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { told?.actions.filter { !["press", "set", "show"].contains($0) }.map { name in UIAccessibilityCustomAction(name: name) { [weak self] _ in self?.act(.perform(name)) ?? false } } }
        set {}
    }
}
#endif
