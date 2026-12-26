// LoomApple/Mac.swift
// Windows, events, input methods and accessibility on a Mac. Nothing here decides what anything looks like.

#if canImport(AppKit)
import AppKit
import Carbon.HIToolbox
import FontLayout
import Loom
import LoomFlow
import LoomLayout
import LoomLight
import QuartzCore

extension Program {
    func main() -> Never {
        let a = NSApplication.shared
        a.setActivationPolicy(.regular)
        a.delegate = AppDelegate.shared
        a.mainMenu = Menus.main(name)
        a.run()
        exit(0)
    }

    func open(_ w: Window) {
        let k = (AppDelegate.shared.windows.keys.max() ?? 0) + 1, past = Rest.previous?.windows[k], recall = past?.recall
        // The first time that everything is made, it has to be there already.
        let v = HostView { ui in ui.recall = recall; w.body(&ui) }
        let n = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: w.width, height: w.height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        n.title = w.title
        n.isReleasedWhenClosed = false
        // The interface goes up to the edge. The title and its buttons are written on it.
        n.titlebarAppearsTransparent = true
        v.surface.turned = { [weak n] in n?.appearance = $0.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) } }
        v.surface.scrolls = past?.places ?? [:]
        n.contentView = v
        if let f = past?.frame { n.setFrame(NSRectFromString(f), display: false) } else { n.center() }
        n.makeFirstResponder(v)
        n.makeKeyAndOrderFront(nil)
        AppDelegate.shared.windows[k] = n
        hub?.surfaces[k] = (w.title, v.surface)
        v.surface.changed = { [weak self, weak v] in self?.hub?.changed(k); v?.outlineChanged() }
    }
}

extension Program {
    /// Writes down what all windows know, and ends.
    func rest() {
        var r = Rest(appearance: Program.appearance)
        for (k, s) in hub?.surfaces ?? [:] { r.windows[k] = Rest.Window(s.surface.ui, frame: AppDelegate.shared.windows[k].map { NSStringFromRect($0.frame) }) }
        r.save()
        NSApplication.shared.terminate(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    var windows: [Int: NSWindow] = [:]
    func applicationDidFinishLaunching(_ n: Notification) { Program.shared?.begin(); NSApplication.shared.activate() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { Program.shared?.hub?.stop() }
}

/// The menus every program has, and one with the commands of its interface.
final class Menus: NSObject, NSMenuDelegate {
    static let shared = Menus()

    static func main(_ name: String) -> NSMenu {
        let all = NSMenu()
        func menu(_ title: String, _ items: [(String, String, String)]) -> NSMenu {
            let m = NSMenu(title: title), i = NSMenuItem()
            for (t, action, key) in items {
                m.addItem(t.isEmpty ? .separator() : NSMenuItem(title: t, action: Selector(action), keyEquivalent: key))
            }
            i.submenu = m
            all.addItem(i)
            return m
        }
        _ = menu(name, [
            ("About \(name)", "orderFrontStandardAboutPanel:", ""), ("", "", ""), ("Hide \(name)", "hide:", "h"), ("Quit \(name)", "terminate:", "q"),
        ])
        _ = menu("File", [("Close", "performClose:", "w")])
        _ = menu("Edit", [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("", "", ""),
            ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
        ])
        _ = menu("View", [("Larger", "zoomIn:", "+"), ("Smaller", "zoomOut:", "-"), ("Actual Size", "zoomReset:", "0"), ("", "", ""), ("Leave a Note…", "leaveNote:", "")])
        menu("Commands", []).delegate = shared
        NSApplication.shared.windowsMenu = menu("Window", [("Minimize", "performMiniaturize:", "m"), ("Zoom", "performZoom:", "")])
        return all
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let v = NSApplication.shared.keyWindow?.contentView as? HostView else { return }
        for e in v.surface.ui.outline().elements where e.role == .command {
            let i = NSMenuItem(title: e.label, action: #selector(run), keyEquivalent: "")
            i.target = self; i.representedObject = e.id; i.isEnabled = !e.state.contains(.disabled)
            menu.addItem(i)
        }
    }
    @objc private func run(_ i: NSMenuItem) {
        guard let id = i.representedObject as? NodeID, let v = NSApplication.shared.keyWindow?.contentView as? HostView else { return }
        _ = v.surface.with { $0.apply(Command(id, .press, by: .person)) }
    }
}

/// What is in a window.
final class HostView: NSView, @MainActor NSTextInputClient, NSTextContent {
    /// What the system may offer to fill in.
    var contentType: NSTextContentType? {
        get {
            switch surface.ui.focusedTraits?.content {
            case .username: .username
            case .password: .password
            case .newPassword: .newPassword
            case .oneTimeCode: .oneTimeCode
            case .emailAddress: .emailAddress
            case .telephoneNumber: .telephoneNumber
            case .streetAddress: .fullStreetAddress
            case .URL: .URL
            case .name: .name
            default: nil
            }
        }
        set {}
    }
    let surface: Surface
    /// What the fingers did last on the trackpad.
    private var strokes: [(time: Double, dx: Float, dy: Float)] = []
    private var zoom = 1.0 { didSet { fit() } }
    private var known: [NodeID: AccessElement] = [:], top: [AccessElement] = [], hasReader = false

    init(_ body: @escaping (inout UI) -> Void) {
        surface = Surface(Program.appearance, body)
        super.init(frame: .zero)
        wantsLayer = true
        layer = surface.stage.layer
        surface.ui.services.copy = { s in NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }
        surface.ui.services.open = { if let u = URL(string: $0) { NSWorkspace.shared.open(u) } }
        surface.ui.services.paste = { NSPasteboard.general.string(forType: .string) }
        surface.ui.services.misspelled = { s in s.misspelled { NSSpellChecker.shared.checkSpelling(of: s, startingAt: $0) } }
        surface.ui.services.guesses = { s in
            NSSpellChecker.shared.guesses(forWordRange: NSRange(location: 0, length: s.utf16.count), in: s, language: nil, inSpellDocumentWithTag: 0) ?? []
        }
        listen()
        if let l = NSLocale.preferredLanguages.first { surface.ui.setLocale(Locale(l)) }
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// AppKit keeps this link right itself: it is cleared before the window goes away.
    private var home: NSWindow? { unsafe window }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fit()
        surface.show(with: home == nil ? nil : displayLink(target: surface.stage, selector: #selector(Stage.frame)))
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.removeObserver(self, name: n, object: nil)
            if let home { NotificationCenter.default.addObserver(self, selector: #selector(keysChanged), name: n, object: home) }
        }
        keysChanged()
    }
    /// Whether the system keeps what is typed from other programs.
    private var isSecure = false
    /// Looks at who has the keys. While something secret is written, no other program may listen, and only plain keyboards are offered.
    @objc private func keysChanged() {
        let isSecret = home?.isKeyWindow == true && surface.ui.focusedTraits?.isSecret == true
        if home?.isKeyWindow == false { surface.with { _ = $0.cancelDrag() } }
        if isSecret == isSecure { return }
        isSecure = isSecret
        inputContext?.allowedInputSourceLocales = isSecret ? [NSAllRomanInputSourcesLocaleIdentifier] : nil
        if isSecret { EnableSecureEventInput() } else { DisableSecureEventInput() }
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
    private func fit() {
        surface.ui.setInsets(Edges(top: surface.inside(safeAreaInsets.top)))
        surface.resize(width: bounds.width, height: bounds.height, scale: Double(home?.backingScaleFactor ?? 2), zoom: zoom)
        if inLiveResize { surface.refreshNow() }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // What the window was told to look like is no choice of the person.
        if home?.appearance == nil { surface.isSystemDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    }
    /// Takes in what the person has told the system about motion and contrast.
    private func listen() {
        heed()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(heed), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(heedPower), name: .NSProcessInfoPowerStateDidChange, object: nil)
    }
    /// It comes from any thread.
    @objc private nonisolated func heedPower() { Task { await self.heed() } }
    @objc private func heed() {
        let w = NSWorkspace.shared
        surface.with { $0.setNeeds(lessMotion: w.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled, moreContrast: w.accessibilityDisplayShouldIncreaseContrast) }
    }

    @objc func leaveNote(_ sender: Any?) { surface.with { $0.beginNote() } }
    @objc func zoomIn(_ sender: Any?) { zoom = min(zoom * 1.1, 3) }
    @objc func zoomOut(_ sender: Any?) { zoom = max(zoom / 1.1, 0.5) }
    @objc func zoomReset(_ sender: Any?) { zoom = 1 }

    // MARK: - Pointers

    override func updateTrackingAreas() {
        for a in trackingAreas { removeTrackingArea(a) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    private func pass(_ phase: PointerPhase, _ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if phase == .down, hasMarkedText() { inputContext?.discardMarkedText(); unmarkText() }
        let x = surface.inside(p.x), y = surface.inside(p.y)
        surface.with { $0.pointer(phase, x: x, y: y, clicks: phase == .down ? e.clickCount : 1, modifiers: modifiers(e)) }
        shape.set()
    }
    private var shape: NSCursor { switch surface.ui.pointerShape { case .arrow: .arrow; case .text: .iBeam; case .link: .pointingHand } }
    override func cursorUpdate(with e: NSEvent) { shape.set() }
    override func mouseMoved(with e: NSEvent) { pass(.moved, e) }
    override func mouseDragged(with e: NSEvent) { pass(.moved, e) }
    override func mouseDown(with e: NSEvent) { pass(e.modifierFlags.contains(.control) ? .menu : .down, e) }
    override func mouseUp(with e: NSEvent) { pass(.up, e) }
    override func rightMouseDown(with e: NSEvent) { pass(.menu, e) }
    override func mouseExited(with e: NSEvent) { pass(.left, e) }
    override func scrollWheel(with e: NSEvent) {
        // It goes on by itself, on the thread that paints. The system's own events for that would stop when this thread is busy.
        if !e.momentumPhase.isEmpty { return }
        let k = e.hasPreciseScrollingDeltas ? 1.0 : 16.0, p = convert(e.locationInWindow, from: nil)
        let x = surface.inside(p.x), y = surface.inside(p.y), dx = surface.inside(e.scrollingDeltaX * k), dy = surface.inside(e.scrollingDeltaY * k)
        switch e.phase {
        case []: surface.with { $0.scroll(x: x, y: y, dx: dx, dy: dy) }
        case .began, .mayBegin:
            strokes = [(e.timestamp, dx, dy)]
            surface.with { $0.scroll(x: x, y: y, dx: 0, dy: 0, .began); $0.scroll(x: x, y: y, dx: dx, dy: dy, .moved) }
        case .ended, .cancelled:
            // How fast it was: what it has done in the last tenth of a second.
            let recent = strokes.filter { e.timestamp - $0.time < 0.1 }, t = Float(max(e.timestamp - (recent.first?.time ?? e.timestamp), 0.016))
            let v = recent.dropFirst().reduce(SIMD2<Float>.zero) { $0 + SIMD2($1.dx, $1.dy) } / t
            surface.with { $0.scroll(x: x, y: y, dx: v.x, dy: v.y, .ended) }
        default:
            strokes.append((e.timestamp, dx, dy)); if strokes.count > 32 { strokes.removeFirst(16) }
            surface.with { $0.scroll(x: x, y: y, dx: dx, dy: dy, .moved) }
        }
    }

    // MARK: - Keys

    private func modifiers(_ e: NSEvent) -> Modifiers {
        var m: Modifiers = []
        if e.modifierFlags.contains(.command) { m.insert(.command) }
        if e.modifierFlags.contains(.shift) { m.insert(.shift) }
        if e.modifierFlags.contains(.option) { m.insert(.option) }
        if e.modifierFlags.contains(.control) { m.insert(.control) }
        return m
    }
    private func chord(_ e: NSEvent) -> KeyChord? {
        let key: Key
        switch e.specialKey {
        case .some(.tab), .some(.backTab): key = .tab
        case .some(.carriageReturn), .some(.enter): key = .enter
        case .some(.upArrow): key = .up
        case .some(.downArrow): key = .down
        case .some(.leftArrow): key = .left
        case .some(.rightArrow): key = .right
        case .some(.pageUp): key = .pageUp
        case .some(.pageDown): key = .pageDown
        case .some(.home): key = .home
        case .some(.end): key = .end
        case .some(.delete): key = .delete
        default:
            guard let c = e.charactersIgnoringModifiers?.lowercased().unicodeScalars.first else { return nil }
            key = c == " " ? .space : c.value == 27 ? .escape : .character(c.value)
        }
        return KeyChord(key, modifiers(e))
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.contains(.command), let k = chord(e) else { return false }
        return surface.with { $0.key(k) }
    }
    override func keyDown(with e: NSEvent) {
        let isTyping = isEditing
        // While an input method composes, even Tab and Escape are its own.
        if !hasMarkedText(), let k = chord(e), !isTyping || [.tab, .escape, .enter, .delete].contains(k.key), surface.with({ $0.key(k) }) { return }
        if isTyping { interpretKeyEvents([e]) } else { super.keyDown(with: e) }
    }
    private var isEditing: Bool { surface.ui.withFocusedText { _ in true } ?? false }

    private func edit(_ body: (inout TextEditor) -> Void) {
        if !surface.with({ $0.editText(body) }) { NSSound.beep() }
        inputContext?.invalidateCharacterCoordinates()
    }
    override func doCommand(by s: Selector) {
        let name = NSStringFromSelector(s), extending = name.hasSuffix("AndModifySelection:")
        // `moveWordLeftAndModifySelection:` and its many relatives.
        switch extending ? String(name.dropLast("AndModifySelection:".count)) : String(name.dropLast()) {
        case "moveLeft": edit { $0.move(.left, extending: extending) }
        case "moveRight": edit { $0.move(.right, extending: extending) }
        case "moveUp": edit { $0.move(.up, extending: extending) }
        case "moveDown": edit { $0.move(.down, extending: extending) }
        case "moveForward": edit { $0.move(.character, forward: true, extending: extending) }
        case "moveBackward": edit { $0.move(.character, forward: false, extending: extending) }
        case "moveWordLeft": edit { $0.move(.left, by: .word, extending: extending) }
        case "moveWordRight": edit { $0.move(.right, by: .word, extending: extending) }
        case "moveToLeftEndOfLine": edit { $0.move(.left, by: .line, extending: extending) }
        case "moveToRightEndOfLine": edit { $0.move(.right, by: .line, extending: extending) }
        case "moveToBeginningOfLine": edit { $0.move(.line, forward: false, extending: extending) }
        case "moveToEndOfLine": edit { $0.move(.line, forward: true, extending: extending) }
        case "moveToBeginningOfParagraph", "moveParagraphBackward": edit { $0.move(.paragraph, forward: false, extending: extending) }
        case "moveToEndOfParagraph", "moveParagraphForward": edit { $0.move(.paragraph, forward: true, extending: extending) }
        case "moveToBeginningOfDocument": edit { $0.move(.document, forward: false, extending: extending) }
        case "moveToEndOfDocument": edit { $0.move(.document, forward: true, extending: extending) }
        case "deleteBackward": edit { $0.delete() }
        case "deleteForward": edit { $0.delete(forward: true) }
        case "deleteWordBackward": edit { $0.delete(.word) }
        case "deleteWordForward": edit { $0.delete(.word, forward: true) }
        case "deleteToBeginningOfLine": edit { $0.delete(.line) }
        case "deleteToEndOfLine", "deleteToEndOfParagraph": edit { $0.delete(.line, forward: true) }
        case "insertNewline", "insertLineBreak", "insertNewlineIgnoringFieldEditor": edit { $0.insert("\n") }
        default: break
        }
    }
    override func selectAll(_ sender: Any?) { if isEditing { edit { $0.selectAll() } } else if !surface.with({ $0.selectAllText() }) { NSSound.beep() } }
    @objc func undo(_ sender: Any?) { change({ $0.undo() }, { $0.undo() }) }
    @objc func redo(_ sender: Any?) { change({ $0.redo() }, { $0.redo() }) }
    /// The text that has the keys goes first, then the program.
    private func change(_ text: (inout TextEditor) -> Bool, _ all: (inout UI) -> Bool) {
        var isDone = false
        surface.with { _ = $0.editText { isDone = text(&$0) }; if !isDone { isDone = all(&$0) } }
        if !isDone { NSSound.beep() }
    }
    @objc func copy(_ sender: Any?) {
        guard let s = isEditing ? surface.ui.selectedFieldText : surface.ui.selectedText(), !s.isEmpty else { return NSSound.beep() }
        surface.ui.services.copy(s)
    }
    @objc func cut(_ sender: Any?) { copy(sender); if surface.ui.selectedFieldText != nil { edit { $0.delete() } } }
    @objc func paste(_ sender: Any?) { if let s = NSPasteboard.general.string(forType: .string) { edit { $0.insert(s) } } }

    // MARK: - Input methods

    // They count UTF-16 from the start of what they take for the text. That is the caret's paragraph here: counting from the
    // start of a long text for every letter would take longer than all the rest.
    private var context: (start: Int, text: String) {
        surface.ui.withFocusedText { e in
            let at = (e.markedRange ?? e.selection.range).lowerBound, l = e.layout, r = l.paragraphs[l.lines[l.line(at: TextPosition(at))].paragraph].range
            return (r.lowerBound, e.text.string(r))
        } ?? (0, "")
    }
    private func utf16(_ r: Range<Int>, _ c: (start: Int, text: String)) -> NSRange {
        func at(_ i: Int) -> Int {
            c.text.utf16.distance(from: c.text.startIndex, to: c.text.utf8.index(c.text.startIndex, offsetBy: min(max(0, i - c.start), c.text.utf8.count)))
        }
        let a = at(r.lowerBound)
        return NSRange(location: a, length: at(r.upperBound) - a)
    }
    private func bytes(_ r: NSRange, _ c: (start: Int, text: String)) -> Range<Int>? {
        guard r.location != NSNotFound, let s = Range(r, in: c.text) else { return nil }
        func at(_ i: String.Index) -> Int { c.start + c.text.utf8.distance(from: c.text.startIndex, to: i) }
        return at(s.lowerBound)..<at(s.upperBound)
    }
    private func plain(_ s: Any) -> String { (s as? NSAttributedString)?.string ?? s as? String ?? "" }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let range = bytes(replacementRange, context), s = plain(string)
        edit { e in
            if let range, e.markedRange == nil { e.selection = TextSelection(range) }
            e.insert(s)
        }
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let s = plain(string), range = bytes(replacementRange, context), part = bytes(selectedRange, (0, s))
        edit { e in
            if let range, e.markedRange == nil { e.selection = TextSelection(range) }
            e.mark(s, selection: part)
        }
    }
    func unmarkText() { _ = surface.with { $0.editText { $0.unmark() } } }
    private static let nowhere = NSRange(location: NSNotFound, length: 0)
    func selectedRange() -> NSRange { surface.ui.withFocusedText { $0.selection.range }.map { utf16($0, context) } ?? Self.nowhere }
    func markedRange() -> NSRange { surface.ui.withFocusedText { $0.markedRange }.flatMap { $0 }.map { utf16($0, context) } ?? Self.nowhere }
    func hasMarkedText() -> Bool { surface.ui.withFocusedText { $0.markedRange != nil } ?? false }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        let c = context, r = NSIntersectionRange(range, NSRange(location: 0, length: c.text.utf16.count))
        guard r.length > 0, let s = Range(r, in: c.text) else { return nil }
        unsafe actualRange?.pointee = r
        return NSAttributedString(string: String(c.text[s]))
    }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let c = surface.ui.caretFrame, let window = home else { return .zero }
        var r = surface.outside(c)
        r.size.width = max(r.width, 1)
        if let b = bytes(range, context), let d = surface.ui.withFocusedText({ e in let a = e.layout.caret(at: TextPosition(b.lowerBound)).frame, n = e.caret.frame; return (a.x - n.x, a.y - n.y) }) {
            r.origin.x += surface.outside(Float(d.0)); r.origin.y += surface.outside(Float(d.1))
        }
        return window.convertToScreen(convert(r, to: nil))
    }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        if !hasReader { hasReader = true; tell() }
        return top
    }

    /// Brings the elements for VoiceOver up to date. They keep their identity.
    private func tell() {
        let o = surface.ui.outline()
        known = known.filter { o[$0.key] != nil }
        for e in o.elements { if let old = known[e.id] { old.told = e } else { known[e.id] = AccessElement(e, self) } }
        for i in o.elements.indices {
            let children = o.children(of: i).filter { o.elements[$0].role != .command }.compactMap { known[o.elements[$0].id] }
            if i == 0 { top = children } else { known[o.elements[i].id]?.setAccessibilityChildren(children) }
            for c in children { c.setAccessibilityParent(i == 0 ? self : known[o.elements[i].id]) }
        }
    }
    func outlineChanged() {
        keysChanged()
        // Nobody has ever asked.
        guard hasReader else { return }
        tell()
        unsafe NSAccessibility.post(element: self, notification: .layoutChanged)
        if let f = surface.ui.focused, let e = known[f] { unsafe NSAccessibility.post(element: e, notification: .focusedUIElementChanged) }
    }
    fileprivate func onScreen(_ f: UI.Frame) -> NSRect {
        home?.convertToScreen(convert(surface.outside(f), to: nil)) ?? .zero
    }
}

/// An element as VoiceOver sees it.
nonisolated final class AccessElement: NSAccessibilityElement {
    var told: Outline.Element
    private weak let view: HostView?
    init(_ e: Outline.Element, _ view: HostView) { told = e; self.view = view; super.init() }

    private func act(_ a: Command.Action) -> Bool {
        let id = told.id, view = view
        return MainActor.assumeIsolated {
            // The person has asked for it, whatever it is.
            guard let r = view?.surface.with({ $0.apply(Command(id, a, by: .person, isConfirmed: true)) }) else { return false }
            if case .done = r { return true }
            return false
        }
    }

    override func isAccessibilityElement() -> Bool { told.role != .group && told.role != .scroll }
    override func accessibilityFrame() -> NSRect {
        let f = told.frame, view = view; return MainActor.assumeIsolated { view?.onScreen(f) ?? .zero }
    }
    override func accessibilityLabel() -> String? { told.label }
    override func accessibilityRole() -> NSAccessibility.Role? {
        switch told.role {
        case .button, .command: .button
        case .link: .link
        case .toggle: .checkBox
        case .slider: .slider
        case .field: .textField
        case .list: .table
        case .row: .row
        case .scroll: .scrollArea
        case .popover: .popover
        case .progress: .progressIndicator
        case .image: .image
        case .heading, .text: .staticText
        default: .group
        }
    }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { told.role == .toggle ? .switch : nil }
    override func accessibilityValue() -> Any? {
        switch told.role {
        case .toggle: told.state.contains(.on) ? 1 : 0
        case .text, .heading: told.label
        default: told.value
        }
    }
    override func setAccessibilityValue(_ v: Any?) { if let s = v as? String { _ = act(.set(s)) } }
    override func isAccessibilityEnabled() -> Bool { !told.state.contains(.disabled) }
    override func isAccessibilitySelected() -> Bool { told.state.contains(.selected) }
    override func isAccessibilityFocused() -> Bool { told.state.contains(.focused) }
    override func setAccessibilityFocused(_ f: Bool) { if f { _ = act(.focus) } }
    override func accessibilityPerformPress() -> Bool { act(.press) }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        told.actions.filter { !["press", "set", "show"].contains($0) }.map { name in NSAccessibilityCustomAction(name: name) { [weak self] in self?.act(.perform(name)) ?? false } }
    }
    private func step(_ up: Bool) -> Bool {
        guard told.role == .slider, let v = Float(told.value) else { return false }
        return act(.set("\(v + (up ? 0.05 : -0.05))"))
    }
    override func accessibilityPerformIncrement() -> Bool { step(true) }
    override func accessibilityPerformDecrement() -> Bool { step(false) }
}
#endif
