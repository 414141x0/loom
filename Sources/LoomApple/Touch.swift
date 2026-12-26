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
final class HostView: UIView, UITextInput, UIGestureRecognizerDelegate {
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
        surface.ui.services.paste = { UIPasteboard.general.string }
        let checker = UITextChecker(), language = UITextChecker.availableLanguages.first { l in NSLocale.preferredLanguages.contains { $0.hasPrefix(l.prefix(2)) } } ?? "en"
        surface.ui.services.misspelled = { s in
            s.misspelled { checker.rangeOfMisspelledWord(in: s, range: NSRange(location: 0, length: s.utf16.count), startingAt: $0, wrap: false, language: language) }
        }
        surface.ui.services.guesses = { checker.guesses(forWordRange: NSRange(location: 0, length: $0.utf16.count), in: $0, language: language) ?? [] }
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
        NotificationCenter.default.addObserver(self, selector: #selector(makeRoom), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }

    /// The keyboard comes, goes or gets another size. One that floats covers nothing that must be seen.
    @objc private func makeRoom(for n: Notification) {
        guard let end = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let window else { return }
        let f = convert(window.convert(end, from: window.screen.coordinateSpace), from: window), isAtEdge = f.maxY >= bounds.maxY - 1 && f.width >= bounds.width - 1
        surface.with { [height = isAtEdge ? max(surface.inside(bounds.maxY - f.minY), 0) : 0] in $0.setKeyboard(height: height) }
    }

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
        inputDelegate?.selectionWillChange(self)
        surface.with { $0.pointer(phase, x: p.x, y: p.y, clicks: clicks, isFinger: isFinger) }
        inputDelegate?.selectionDidChange(self)
        updateKeyboard()
    }
    /// The keyboard is there while something is written, and it is the one for that.
    private func updateKeyboard() {
        let traits = surface.ui.focusedTraits
        defer { typed = traits }
        if traits == nil { if isFirstResponder { resignFirstResponder() }; return }
        if !isFirstResponder { becomeFirstResponder() } else if traits != typed { reloadInputViews() }
    }
    private var typed: FieldTraits?

    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) {
        guard finger == nil, let f = t.first else { return }
        finger = f
        pass(.down, f.location(in: self), clicks: f.tapCount)
    }
    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let f = finger, t.contains(f) else { return }
        // A finger is felt more often than there are frames. All of it counts for how fast it is.
        for q in e?.coalescedTouches(for: f) ?? [f] { pass(.moved, q.location(in: self)) }
    }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let f = finger, t.contains(f) else { return }
        finger = nil
        pass(.up, f.location(in: self)); pass(.left, .zero)
    }
    /// It turned out to be a scroll: nothing is pressed, and what was dragged goes back.
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let f = finger, t.contains(f) else { return }
        finger = nil
        pass(.cancelled, .zero); pass(.left, .zero)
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
        if s == "\n", surface.with({ $0.key(KeyChord(.enter)) }) { return updateKeyboard() }
        edit { $0.insert(s) }
    }
    func deleteBackward() { if surface.with({ $0.key(KeyChord(.delete)) }) { return updateKeyboard() }; edit { $0.delete() } }
    private func edit(_ body: (inout TextEditor) -> Void) { surface.with { _ = $0.editText(body) } }

    // What the keyboard is for.
    private var traits: FieldTraits { surface.ui.focusedTraits ?? FieldTraits() }
    var isSecureTextEntry: Bool { get { traits.isSecret } set {} }
    var textContentType: UITextContentType! {
        get {
            switch traits.content {
            case .name: .name
            case .username: .username
            case .password: .password
            case .newPassword: .newPassword
            case .oneTimeCode: .oneTimeCode
            case .emailAddress: .emailAddress
            case .telephoneNumber: .telephoneNumber
            case .streetAddress: .fullStreetAddress
            case .URL: .URL
            case .text, .number: nil
            }
        }
        set {}
    }
    var keyboardType: UIKeyboardType {
        get { switch traits.content { case .emailAddress: .emailAddress; case .telephoneNumber: .phonePad; case .URL: .URL; case .oneTimeCode, .number: .numberPad; default: .default } }
        set {}
    }
    var autocapitalizationType: UITextAutocapitalizationType {
        get {
            if [.text, .name, .streetAddress].contains(traits.content) == false { return .none }
            return switch traits.capitals { case .never: .none; case .words: .words; case .sentences: traits.content == .text ? .sentences : .words; case .characters: .allCharacters }
        }
        set {}
    }
    private var isChecked: Bool { !traits.isSecret && traits.checksSpelling ?? (traits.content == .text) }
    var autocorrectionType: UITextAutocorrectionType { get { isChecked ? .default : .no } set {} }
    // Underlining is done here, as on the Mac.
    var spellCheckingType: UITextSpellCheckingType { get { .no } set {} }

    // MARK: - Input methods, dictation, and what is filled in

    weak var inputDelegate: UITextInputDelegate?
    private(set) lazy var tokenizer: UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)
    var markedTextStyle: [NSAttributedString.Key: Any]?

    /// A place in the text, in bytes of UTF-8.
    private final class Spot: UITextPosition { let at: Int; init(_ at: Int) { self.at = at } }
    private final class Stretch: UITextRange {
        let range: Range<Int>
        init(_ r: Range<Int>) { range = r }
        override var start: UITextPosition { Spot(range.lowerBound) }
        override var end: UITextPosition { Spot(range.upperBound) }
        override var isEmpty: Bool { range.isEmpty }
    }
    private func look<R>(_ body: (borrowing TextEditor) -> R) -> R? { surface.ui.withFocusedText(body) }
    private func at(_ p: UITextPosition) -> Int { (p as? Spot)?.at ?? 0 }
    private func range(_ r: UITextRange) -> Range<Int> { (r as? Stretch)?.range ?? 0..<0 }
    private var string: String { look { $0.text.string } ?? "" }

    func text(in r: UITextRange) -> String? { let r = range(r); return look { e in e.text.string(r.clamped(to: 0..<e.text.count)) } }
    func replace(_ r: UITextRange, withText s: String) {
        let r = range(r)
        edit { e in e.selection = TextSelection(r.clamped(to: 0..<e.text.count)); e.insert(s) }
    }
    var selectedTextRange: UITextRange? {
        get { look { Stretch($0.selection.range) } }
        set { if let r = newValue.map(range) { edit { e in e.selection = TextSelection(r.clamped(to: 0..<e.text.count)) } } }
    }
    var markedTextRange: UITextRange? { look { $0.markedRange }.flatMap { $0 }.map { Stretch($0) } }
    func setMarkedText(_ s: String?, selectedRange: NSRange) { let s = s ?? "", part = s.utf8Range(selectedRange); edit { $0.mark(s, selection: part) } }
    func unmarkText() { edit { $0.unmark() } }
    var beginningOfDocument: UITextPosition { Spot(0) }
    var endOfDocument: UITextPosition { Spot(look { $0.text.count } ?? 0) }
    func textRange(from a: UITextPosition, to b: UITextPosition) -> UITextRange? { Stretch(min(at(a), at(b))..<max(at(a), at(b))) }
    /// The system counts UTF-16.
    func position(from p: UITextPosition, offset: Int) -> UITextPosition? {
        let s = string
        guard at(p) <= s.utf8.count else { return nil }
        let from = s.utf8.index(s.startIndex, offsetBy: at(p)), limit = offset < 0 ? s.startIndex : s.endIndex
        guard let i = s.utf16.index(from, offsetBy: offset, limitedBy: limit) else { return nil }
        return Spot(s.utf8.distance(from: s.startIndex, to: i))
    }
    func position(from p: UITextPosition, in d: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        let from = at(p), way: VisualDirection = switch d { case .left: .left; case .up: .up; case .down: .down; default: .right }
        // The editor knows how to go there. It goes on a copy of what it has.
        return look { e in
            var e = TextEditor(e.text, layout: e.layout)
            e.selection = TextSelection(TextPosition(from))
            for _ in 0..<max(offset, 0) { e.move(way) }
            return Spot(e.selection.head.offset)
        }
    }
    func compare(_ a: UITextPosition, to b: UITextPosition) -> ComparisonResult { at(a) < at(b) ? .orderedAscending : at(a) > at(b) ? .orderedDescending : .orderedSame }
    func offset(from a: UITextPosition, to b: UITextPosition) -> Int {
        let s = string, n = s.utf8.count
        func index(_ p: UITextPosition) -> String.Index { s.utf8.index(s.startIndex, offsetBy: min(at(p), n)) }
        return s.utf16.distance(from: index(a), to: index(b))
    }
    func position(within r: UITextRange, farthestIn d: UITextLayoutDirection) -> UITextPosition? { d == .left || d == .up ? r.start : r.end }
    func characterRange(byExtending p: UITextPosition, in d: UITextLayoutDirection) -> UITextRange? { position(from: p, in: d, offset: 1).flatMap { textRange(from: p, to: $0) } }
    func baseWritingDirection(for p: UITextPosition, in d: UITextStorageDirection) -> NSWritingDirection { .natural }
    func setBaseWritingDirection(_ d: NSWritingDirection, for r: UITextRange) {}

    /// Where something in the text is in this view, seen from where the caret is.
    private func outside(_ r: LayoutRect) -> CGRect {
        guard let c = surface.ui.caretFrame, let n = look({ $0.caret.frame }) else { return .zero }
        return surface.outside(UI.Frame(x: c.x + Float(r.x - n.x), y: c.y + Float(r.y - n.y), width: Float(max(r.width, 1)), height: Float(r.height)))
    }
    func caretRect(for p: UITextPosition) -> CGRect { let i = at(p); return look { $0.layout.caret(at: TextPosition(i)).frame }.map(outside) ?? .zero }
    func firstRect(for r: UITextRange) -> CGRect { let q = range(r); return look { $0.layout.selection(q).first }.flatMap { $0 }.map(outside) ?? caretRect(for: r.start) }
    func selectionRects(for r: UITextRange) -> [UITextSelectionRect] { [] }
    func closestPosition(to p: CGPoint) -> UITextPosition? {
        guard let c = surface.ui.caretFrame else { return nil }
        let q = inside(p)
        return look { e in let n = e.caret.frame; return Spot(e.layout.position(atX: Double(q.x - c.x) + n.x, y: Double(q.y - c.y) + n.y).offset) }
    }
    func closestPosition(to p: CGPoint, within r: UITextRange) -> UITextPosition? {
        closestPosition(to: p).map { let q = range(r); return Spot(min(max(at($0), q.lowerBound), q.upperBound)) }
    }
    func characterRange(at p: CGPoint) -> UITextRange? { closestPosition(to: p).flatMap { characterRange(byExtending: $0, in: .right) } }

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

    /// Because it takes text, the system would tell it as one large field, and nothing of what is in it.
    override var isAccessibilityElement: Bool { get { false } set {} }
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
