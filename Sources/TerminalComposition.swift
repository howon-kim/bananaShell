import AppKit
import SwiftTerm

@MainActor
private final class TerminalComposition {
    private var timer: Timer?
    private weak var terminal: TerminalView?
    private var caretFrame = CGRect.zero
    private var selectedRange = NSRange(location: 0, length: 0)

    func refresh(in terminal: TerminalView, selectedRange: NSRange) {
        self.terminal = terminal
        self.selectedRange = selectedRange
        caretFrame = terminal.caretFrame
        guard terminal.hasMarkedText() else { stop(); return }
        if timer == nil {
            // PTY echo moves the cursor after insertText returns. SwiftTerm
            // positions its marked-text overlay only during setMarkedText,
            // otherwise the next syllable can cover the just-committed one.
            // Watch only during composition; redraw only if the caret moved.
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard let terminal = self.terminal, terminal.hasMarkedText() else { self.stop(); return }
                    guard self.caretFrame != terminal.caretFrame else { return }
                    let range = terminal.markedRange()
                    guard let text = terminal.attributedSubstring(forProposedRange: range, actualRange: nil) else { return }
                    terminal.setMarkedText(text, selectedRange: self.selectedRange,
                                           replacementRange: NSRange(location: NSNotFound, length: 0))
                }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        Self.draw(in: terminal)
    }

    func stop() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }

    private static func draw(in terminal: TerminalView) {
        guard terminal.hasMarkedText() else { return }
        // SwiftTerm's marked text is an NSTextView above the terminal surface.
        // Give it an independent backing layer and invalidate it on every IME
        // update, including same-sized replacements (e.g. ㅎ -> 하 -> 한).
        // Composition must not wait for the next PTY output/frame to appear.
        for overlay in terminal.subviews.compactMap({ $0 as? NSTextView }) {
            overlay.wantsLayer = true
            terminal.addSubview(overlay, positioned: .above, relativeTo: nil)
            if let container = overlay.textContainer { overlay.layoutManager?.ensureLayout(for: container) }
            overlay.needsDisplay = true
            overlay.layer?.setNeedsDisplay()
            overlay.displayIfNeeded()
        }
    }
}

/// Passes everything on to the terminal except a copy of nothing. tmux sends one when a click
/// moves the mouse by a cell over blank space, and it would erase an image waiting to be pasted.
/// SwiftTerm's `clipboardCopy` is not open, so the view itself can't override it.
@MainActor
private final class TerminalClipboardGuard: TerminalViewDelegate {
    private weak var view: LocalProcessTerminalView?
    init(_ view: LocalProcessTerminalView) { self.view = view }

    func clipboardCopy(source: TerminalView, content: Data) {
        guard !content.isEmpty else { return }
        view?.clipboardCopy(source: source, content: content)
    }

    func clipboardRead(source: TerminalView) -> Data? { view?.clipboardRead(source: source) }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        view?.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }
    func setTerminalTitle(source: TerminalView, title: String) { view?.setTerminalTitle(source: source, title: title) }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        view?.hostCurrentDirectoryUpdate(source: source, directory: directory)
    }
    func send(source: TerminalView, data: ArraySlice<UInt8>) { view?.send(source: source, data: data) }
    func scrolled(source: TerminalView, position: Double) { view?.scrolled(source: source, position: position) }
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        view?.requestOpenLink(source: source, link: link, params: params)
    }
    func bell(source: TerminalView) { view?.bell(source: source) }
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) { view?.iTermContent(source: source, content: content) }
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) { view?.rangeChanged(source: source, startY: startY, endY: endY) }
    func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {
        view?.programStatusChanged(source: source, records: records)
    }
    func kittyClipboardCapabilities(source: TerminalView) -> KittyClipboardCapabilities {
        view?.kittyClipboardCapabilities(source: source) ?? []
    }
    func kittyClipboardAvailableMimeTypes(source: TerminalView, location: KittyClipboardLocation) -> [String]? {
        view?.kittyClipboardAvailableMimeTypes(source: source, location: location)
    }
    func kittyClipboardRead(source: TerminalView, location: KittyClipboardLocation, mimeType: String) -> KittyClipboardReadResult? {
        view?.kittyClipboardRead(source: source, location: location, mimeType: mimeType)
    }
    func kittyClipboardWrite(source: TerminalView, location: KittyClipboardLocation,
                             content: KittyClipboardWriteContent) -> KittyClipboardWriteResult {
        view?.kittyClipboardWrite(source: source, location: location, content: content) ?? .unsupported
    }
    func kittyClipboardRequestPermission(source: TerminalView, request: KittyClipboardPermissionRequest) -> KittyClipboardPermissionResult {
        view?.kittyClipboardRequestPermission(source: source, request: request) ?? .deny
    }
}

/// A window whose selected terminals all receive what is typed in one of them.
@MainActor protocol TerminalSelectionWindow: NSWindow {
    /// The other selected terminals, when `terminal` is selected too.
    func selectionPeers(of terminal: ComposingProcessTerminalView) -> [ComposingProcessTerminalView]
    func terminalClicked(_ terminal: ComposingProcessTerminalView)
    func clearTerminalSelection()
}

final class ComposingProcessTerminalView: LocalProcessTerminalView {
    private let composition = TerminalComposition()
    private lazy var clipboardGuard = TerminalClipboardGuard(self)

    override init(frame: CGRect) {
        _ = Self.installKeyHooks
        super.init(frame: frame)
        disableWheelArrowKeys()
        terminalDelegate = clipboardGuard
    }

    required init?(coder: NSCoder) {
        _ = Self.installKeyHooks
        super.init(coder: coder)
        disableWheelArrowKeys()
        terminalDelegate = clipboardGuard
    }

    // MARK: Typing in several selected terminals
    //
    // SwiftTerm writes typed bytes straight to the process, so they can't be copied
    // on the way out. What the user does is repeated in the other terminals instead:
    // committed text, editing commands, control and function keys, and pastes.
    // Replies to a program's queries never pass here, so they stay in their terminal.

    /// Set while input is repeated in other terminals, so they don't repeat it again.
    private static var repeating = false
    /// Whether AppKit turned the key being handled into text or a command.
    private var interpretedKey = false
    /// Whether the Escape key being held ended the selection.
    private var escapeEndedSelection = false

    /// Called when the user sends typed or pasted text with Return.
    var sentMessage: (() -> Void)?
    /// What was typed last since the last message, if anything.
    private var draftEnd: Character?
    /// Whether the key being handled became a Return, also one that first ended a composition.
    private var returned = false

    /// Return with a modifier, or after a backslash, adds a line in coding agents.
    private func sends(_ event: NSEvent, composing: Bool) -> Bool {
        [36, 76].contains(event.keyCode) && event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
            && (!composing || returned)
    }

    private func sendDraft() {
        guard let end = draftEnd, end != "\\" else { return }
        draftEnd = nil
        sentMessage?()
    }

    /// Escape ends the selection instead of reaching the programs. Its key repeats
    /// are dropped too, so holding it doesn't interrupt the terminal left focused.
    private func endsSelection(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53,
              event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else {
            escapeEndedSelection = false
            return false
        }
        if event.isARepeat { return escapeEndedSelection }
        escapeEndedSelection = false
        // While composing, Escape belongs to the input method.
        guard !hasMarkedText(), let window = window as? TerminalSelectionWindow,
              !window.selectionPeers(of: self).isEmpty else { return false }
        window.clearTerminalSelection()
        escapeEndedSelection = true
        return true
    }

    private func repeatInSelection(_ action: (ComposingProcessTerminalView) -> Void) {
        guard !Self.repeating, let window = window as? TerminalSelectionWindow else { return }
        Self.repeating = true
        defer { Self.repeating = false }
        window.selectionPeers(of: self).forEach(action)
    }

    /// SwiftTerm's `keyDown` and `doCommand` are public but not open, so Swift can't
    /// override them. AppKit calls both through Objective-C, where a subclass can.
    private static let installKeyHooks: Void = {
        typealias KeyDown = @convention(c) (AnyObject, Selector, NSEvent) -> Void
        typealias Command = @convention(c) (AnyObject, Selector, Selector) -> Void
        let view = ComposingProcessTerminalView.self, base = LocalProcessTerminalView.self
        let keyDown = #selector(NSResponder.keyDown(with:)), command = #selector(NSResponder.doCommand(by:))
        guard let keyMethod = class_getInstanceMethod(base, keyDown),
              let commandMethod = class_getInstanceMethod(base, command) else { return }
        let baseKeyDown = unsafeBitCast(method_getImplementation(keyMethod), to: KeyDown.self)
        let baseCommand = unsafeBitCast(method_getImplementation(commandMethod), to: Command.self)

        let onKeyDown: @convention(block) (ComposingProcessTerminalView, NSEvent) -> Void = { terminal, event in
            if !ComposingProcessTerminalView.repeating, terminal.endsSelection(event) { return }
            let composing = terminal.hasMarkedText()
            terminal.interpretedKey = false
            terminal.returned = false
            terminal.returnToLiveScreen(for: event)
            baseKeyDown(terminal, keyDown, event)
            if terminal.sends(event, composing: composing) {
                terminal.sendDraft()
                terminal.repeatInSelection { $0.sendDraft() }
            } else if event.keyCode == 8, event.modifierFlags.contains(.control) {
                // Control-C drops what was typed.
                terminal.draftEnd = nil
            }
            guard !terminal.interpretedKey, sendsWithoutInterpreting(event, composing: composing) else { return }
            terminal.repeatInSelection {
                $0.returnToLiveScreen(for: event)
                baseKeyDown($0, keyDown, event)
            }
        }
        let onCommand: @convention(block) (ComposingProcessTerminalView, Selector) -> Void = { terminal, selector in
            terminal.interpretedKey = true
            if selector == #selector(NSResponder.insertNewline(_:)) { terminal.returned = true }
            baseCommand(terminal, command, selector)
            terminal.repeatInSelection {
                if selector == #selector(NSResponder.cancelOperation(_:)) { $0.scheduleScrollbackCheck() }
                else { $0.returnToLiveScreen() }
                baseCommand($0, command, selector)
            }
        }
        class_addMethod(view, keyDown, imp_implementationWithBlock(onKeyDown), method_getTypeEncoding(keyMethod))
        class_addMethod(view, command, imp_implementationWithBlock(onCommand), method_getTypeEncoding(commandMethod))
    }()

    /// Keys SwiftTerm encodes itself. Any other key that produced nothing was taken
    /// by the input method, and must not reach another terminal.
    private static func sendsWithoutInterpreting(_ event: NSEvent, composing: Bool) -> Bool {
        let flags = event.modifierFlags
        if flags.contains(.command) { return false }
        if flags.contains(.control) { return true }
        if composing { return false }
        // Return, Tab, Delete, Escape (one that did not end the selection) and keypad Enter.
        return !flags.isDisjoint(with: [.option, .function, .numericPad]) || [36, 48, 51, 53, 76].contains(event.keyCode)
    }

    override func paste(_ sender: Any) {
        returnToLiveScreen()
        super.paste(sender)
        draftEnd = " "
        repeatInSelection { $0.paste(sender) }
    }

    /// The emulator always talks to a tmux client. If that client is left on the
    /// alternate screen with mouse tracking off (for example after the tmux mode
    /// changes), SwiftTerm's alternate scroll mode turns the wheel into Up/Down
    /// keys, which step through shell and prompt history. Turn that mode off.
    private func disableWheelArrowKeys() {
        feed(text: "\u{1b}[?1007l")
    }
    /// Called before typed input that follows mouse activity (scrolling or
    /// selecting), so the session can leave tmux copy mode and take the input.
    var leaveScrollback: (() -> Void)?
    private var mouseActive = false

    private func returnToLiveScreen() {
        guard mouseActive else { return }
        mouseActive = false
        leaveScrollback?()
        inScrollback = false
    }

    private func returnToLiveScreen(for event: NSEvent) {
        // Command keys, such as ⌘C on a selection, send nothing.
        if event.modifierFlags.contains(.command) { return }
        // tmux takes Escape to leave copy mode itself, so the program never sees it.
        if event.keyCode == 53 { scheduleScrollbackCheck() } else { returnToLiveScreen() }
    }

    /// Session actions for the context menu. tmux's own menus are
    /// disabled; programs that track the mouse still receive right-clicks.
    var contextActions: TerminalContextActions?
    private var showingMenu = false

    override func rightMouseDown(with event: NSEvent) {
        guard showContextMenu(for: event) else { return super.rightMouseDown(with: event) }
    }
    override func rightMouseUp(with event: NSEvent) {
        if showingMenu { showingMenu = false } else { super.rightMouseUp(with: event) }
    }
    // Control-click is the macOS secondary click.
    override func mouseDown(with event: NSEvent) {
        let control = event.modifierFlags.intersection([.control, .command, .option, .shift]) == .control
        guard control, showContextMenu(for: event) else {
            (window as? TerminalSelectionWindow)?.terminalClicked(self)
            return super.mouseDown(with: event)
        }
        showingMenu = false
    }

    /// An image has no text to send, but an empty paste tells programs such as Claude Code to read it themselves.
    static func canPaste(from board: NSPasteboard) -> Bool {
        board.string(forType: .string)?.isEmpty == false || NSImage.canInit(with: board)
    }

    private func showContextMenu(for event: NSEvent) -> Bool {
        guard let actions = contextActions, !actions.wantsMouse() else { return false }
        window?.makeFirstResponder(self)
        let directory = actions.directory()
        let groups: [[TerminalMenuItem]] = [
            [
                .init(title: "Copy", symbol: "doc.on.doc", enabled: selectionActive) { [weak self] in self?.copy(self as Any) },
                .init(title: "Paste", symbol: "doc.on.clipboard", enabled: Self.canPaste(from: .general)) { [weak self] in
                    guard let self else { return }
                    self.paste(self)
                }
            ],
            [
                .init(title: "Copy Folder Path", symbol: "link", enabled: directory != nil) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(directory ?? "", forType: .string)
                },
                .init(title: "Show Folder in Finder", symbol: "folder", enabled: directory != nil) {
                    if let directory { NSWorkspace.shared.open(URL(fileURLWithPath: directory, isDirectory: true)) }
                }
            ],
            [
                .init(title: "Clear Scrollback", symbol: "eraser") { [weak self] in
                    actions.clearScrollback()
                    self?.clearScrollback()
                },
                .init(title: "Save Diagnostics", symbol: "stethoscope") { [weak self] in
                    // Let the menu fade out first so the screen image shows only the terminal.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        guard let self else { return }
                        TerminalDiagnostics.save(view: self, tmux: actions.diagnostics)
                    }
                }
            ]
        ]
        showingMenu = true
        actions.showMenu(groups, event, self)
        return true
    }

    /// Mouse reports and replies to a program's queries. Typed input doesn't come
    /// through here; SwiftTerm hands it straight to the process.
    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        // SGR (ESC [ <) and X10 (ESC [ M) mouse reports go to tmux for scrolling.
        if data.starts(with: [0x1b, 0x5b, 0x3c]) || data.starts(with: [0x1b, 0x5b, 0x4d]) {
            mouseActive = true
            scheduleScrollbackCheck()
        }
        super.send(source: source, data: data)
    }

    // MARK: Caret visibility
    //
    // SwiftTerm draws an unfocused caret as a hollow box, and in tmux copy mode
    // (scrollback, mouse selection) the caret follows tmux's copy cursor into
    // the middle of the text. Show the caret only on the live, focused screen.

    private weak var caretView: NSView?
    private var inScrollback = false { didSet { if inScrollback != oldValue { updateCaretVisibility() } } }
    private var scrollbackCheckPending = false
    private var keyObservers: [NSObjectProtocol] = []

    override var hasFocus: Bool {
        get { super.hasFocus }
        set { super.hasFocus = newValue; updateCaretVisibility() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = []
        if let window {
            keyObservers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.updateCaretVisibility() }
                }
            }
        }
        updateCaretVisibility()
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        // SwiftTerm re-adds its caret whenever the cursor becomes visible again.
        if String(describing: type(of: subview)) == "CaretView" {
            caretView = subview
            updateCaretVisibility()
        }
    }

    private func updateCaretVisibility() {
        guard let caretView else { return }
        let hidden = !hasFocus || inScrollback
        if caretView.isHidden != hidden { caretView.isHidden = hidden }
    }

    /// Mouse reports arrive continuously while dragging or scrolling; ask tmux
    /// about copy mode at most every 80 ms, and once more after the last report.
    private func scheduleScrollbackCheck() {
        guard !scrollbackCheckPending, contextActions?.inCopyMode != nil else { return }
        scrollbackCheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.scrollbackCheckPending = false
            self.inScrollback = self.contextActions?.inCopyMode() ?? false
        }
    }
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        interpretedKey = true
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        composition.refresh(in: self, selectedRange: selectedRange)
    }

    override func unmarkText() {
        composition.stop()
        super.unmarkText()
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        composition.stop()
        interpretedKey = true
        // An input method can commit text, and a selection repeat it, without a key press.
        returnToLiveScreen()
        super.insertText(string, replacementRange: replacementRange)
        if let end = ((string as? NSAttributedString)?.string ?? string as? String)?.last, !end.isNewline { draftEnd = end }
        repeatInSelection { $0.insertText(string, replacementRange: replacementRange) }
    }
}

struct TerminalMenuItem {
    let title: String
    let symbol: String
    var enabled = true
    let action: () -> Void
}

struct TerminalContextActions {
    /// Shows the menu, in groups, where the event happened in the view.
    var showMenu: ([[TerminalMenuItem]], NSEvent, NSView) -> Void = { _, _, _ in }
    /// True while the program in the session tracks the mouse (it gets the click).
    var wantsMouse: () -> Bool
    var directory: () -> String?
    var clearScrollback: () -> Void
    /// True while tmux shows scrollback or a mouse selection (copy mode).
    var inCopyMode: () -> Bool
    /// tmux's side of a diagnostics report: file name → contents.
    var diagnostics: () -> [(String, String)] = { [] }
}

/// Saves what the terminal shows, what SwiftTerm holds and what tmux holds, so a
/// display problem can be traced to the renderer, the terminal model or tmux.
@MainActor enum TerminalDiagnostics {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("bananaShell/Diagnostics", isDirectory: true)
    }

    static func save(view: ComposingProcessTerminalView, tmux: () -> [(String, String)]) {
        // Capture the pixels and SwiftTerm's model first, back to back, before anything redraws.
        let image = screenImage(of: view)
        let viewport = view.terminalContentSnapshot(region: .viewport)
        let history = view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 200))
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current,
                                                formatOptions: [.withFullDate, .withTime, .withColonSeparatorInTime])
            .replacingOccurrences(of: ":", with: "-")
        let directory = folder.appendingPathComponent(stamp, isDirectory: true)
        var files: [(String, String)] = []
        if let viewport {
            files.append(("swiftterm-viewport.txt", viewport.rows.map { $0.text }.joined(separator: "\n") + "\n"))
        }
        if let history { files.append(("swiftterm.ansi", history.ansiRepresentation())) }
        let dimensions = view.terminalDimensions
        var info = [
            "date \(Date())",
            "app \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "?") (\(Bundle.main.bundlePath))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "view frame \(view.frame) in window \(view.window?.frame ?? .zero) scale \(view.window?.backingScaleFactor ?? 0)",
            "view hidden \(view.isHiddenOrHasHiddenAncestor) window visible \(view.window?.occlusionState.contains(.visible) ?? false) key \(view.window?.isKeyWindow ?? false)",
            "terminal \(dimensions.cols)x\(dimensions.rows) font \(view.font.fontName) \(view.font.pointSize)pt metal \(view.isUsingMetalRenderer)",
        ]
        if let viewport {
            info.append("viewport rows \(viewport.capturedRange) liveTop \(viewport.liveTopRow) scrolled \(viewport.capturedRange.lowerBound != viewport.liveTopRow) alternate \(viewport.inputState.isAlternateBuffer) cursor \(viewport.cursorColumn),\(viewport.cursorRow - viewport.liveTopRow)")
        }
        files.append(("info.txt", info.joined(separator: "\n") + "\n"))
        files += tmux()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for (name, text) in files {
                try Data(text.utf8).write(to: directory.appendingPathComponent(name))
            }
            if let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                try png.write(to: directory.appendingPathComponent("screen.png"))
            }
            NSWorkspace.shared.activateFileViewerSelecting([directory])
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn’t save diagnostics"
            alert.runModal()
        }
    }

    /// The terminal's pixels as the window server composited them (not a fresh redraw).
    private static func screenImage(of view: NSView) -> CGImage? {
        guard let window = view.window, window.windowNumber > 0 else { return nil }
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let symbol = dlsym(handle, "CGWindowListCreateImage") else { return nil }
        // kCGWindowListOptionIncludingWindow, kCGWindowImageBoundsIgnoreFraming.
        guard let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?
            .takeRetainedValue() else { return nil }
        let scale = CGFloat(image.width) / max(1, window.frame.width)
        let inWindow = view.convert(view.bounds, to: nil)
        let crop = CGRect(x: inWindow.minX * scale, y: (window.frame.height - inWindow.maxY) * scale,
                          width: inWindow.width * scale, height: inWindow.height * scale).integral
        return image.cropping(to: crop) ?? image
    }
}
