import AppKit
import Combine
import SwiftTerm
import BananaUI
import SwiftUI
import Carbon
import CoreText
import UserNotifications

// A launchd-owned instance hosts persistent terminals without creating UI.
PersistentTerminal.runServiceIfRequested()
// The `banana` command asks the running app and exits.
BananaCommand.runIfRequested()

let shellSurface = NSColor(srgbRed: 0.075, green: 0.082, blue: 0.10, alpha: 1)

private let promptFontName: String = {
    #if SWIFT_PACKAGE
    let bundle = Bundle.module
    #else
    let bundle = Bundle.main
    #endif
    if let url = bundle.url(forResource: "JetBrainsMonoNLNerdFontMono-Regular", withExtension: "ttf") {
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
    return "JetBrainsMonoNLNFM-Regular"
}()

func terminalFont(size: CGFloat) -> NSFont {
    // A theme's font applies only when it is installed.
    let themed = UserDefaults.standard.string(forKey: ThemeKey.font).flatMap { NSFont(name: $0, size: size) }
    let base = themed ?? NSFont(name: promptFontName, size: size) ?? NSFont(name: "JetBrainsMono-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    // Starship mixes Nerd Font icons with Unicode symbols and color emoji.
    let cascade = ["AppleSymbols", "AppleColorEmoji"].map { NSFontDescriptor(name: $0, size: size) }
    return NSFont(descriptor: base.fontDescriptor.addingAttributes([.cascadeList: cascade]), size: size) ?? base
}

enum ShellTabShortcuts {
    static let keys = Array("1234567890-=").map(String.init)
    // Use the physical number row so the same keys work with Korean input too.
    static let keyCodes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6,
                           kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0, kVK_ANSI_Minus, kVK_ANSI_Equal].map(UInt16.init)

    static func hint(at index: Int) -> String {
        keys.indices.contains(index) ? " (\(NavigationKeys.shared.modifier(.terminal).symbol)\(keys[index]))" : ""
    }
}

private func themedHost<Content: View>(rootView: Content) -> NSHostingView<ThemedRoot<Content>> {
    NSHostingView(rootView: ThemedRoot(content: rootView))
}

private final class ShellWindow: NSWindow, TerminalSelectionWindow {
    var peersOfTerminal: ((ComposingProcessTerminalView) -> [ComposingProcessTerminalView])?
    var clickedTerminal: ((ComposingProcessTerminalView) -> Void)?
    func selectionPeers(of terminal: ComposingProcessTerminalView) -> [ComposingProcessTerminalView] { peersOfTerminal?(terminal) ?? [] }
    func terminalClicked(_ terminal: ComposingProcessTerminalView) { clickedTerminal?(terminal) }
    var endTerminalSelection: (() -> Bool)?
    func clearTerminalSelection() { _ = endTerminalSelection?() }
    var selectTabAtIndex: ((Int) -> Void)?
    var navigateGridTabs: ((GridTabKind, GridTabTarget) -> Bool)?
    var canBrowsePages: (() -> Bool)?
    var responderChanged: ((NSResponder?) -> Void)?

    @discardableResult
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        if accepted {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.responderChanged?(self.firstResponder)
            }
        }
        return accepted
    }


    override func sendEvent(_ event: NSEvent) {
        // Option and Control key presses can go straight to the first responder
        // without AppKit looking for a menu key equivalent.
        if event.type == .keyDown, isKeyWindow, attachedSheet == nil {
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if flags == .option || flags == .control,
               let letter = event.characters(byApplyingModifiers: [])?.lowercased(),
               let action = CreationKeys.actions.first(where: {
                   CreationKeys.shared.modifier($0).flags == flags && CreationKeys.shared.key($0) == letter
               }), let item = MainMenu.creationItem(action), let menu = item.menu {
                if !event.isARepeat { menu.performActionForItem(at: menu.index(of: item)) }
                return
            }
        }
        if handleNavigationShortcut(event) { return }
        // A focused terminal handles Escape itself; this is for when nothing has the keyboard.
        if event.type == .keyDown, event.keyCode == UInt16(kVK_Escape), !event.isARepeat, isKeyWindow, attachedSheet == nil,
           event.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control]),
           firstResponder === self, endTerminalSelection?() == true { return }
        if event.type == .keyDown, attachedSheet == nil,
           event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty {
            if isKeyWindow, let step = bracketStep(event), canBrowsePages?() == true,
               navigateGridTabs?(.page, .step(step)) == true { return }
        }
        super.sendEvent(event)
    }


    private func bracketStep(_ event: NSEvent) -> Int? {
        switch event.keyCode {
        case UInt16(kVK_ANSI_LeftBracket): return -1
        case UInt16(kVK_ANSI_RightBracket): return 1
        default: return nil
        }
    }

    private func handleNavigationShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, isKeyWindow, attachedSheet == nil else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let keys = NavigationKeys.shared
        if modifiers == keys.modifier(.terminal).flags,
           let index = ShellTabShortcuts.keyCodes.firstIndex(of: event.keyCode), let selectTabAtIndex {
            selectTabAtIndex(index)
            return true
        }
        let kind: GridTabKind
        if modifiers == keys.modifier(.group).flags { kind = .group }
        else if modifiers == keys.modifier(.page).flags { kind = .page }
        else { return false }
        let target: GridTabTarget
        if let step = bracketStep(event) { target = .step(step) }
        else if let index = ShellTabShortcuts.keyCodes.prefix(10).firstIndex(of: event.keyCode) { target = .index(index) }
        else { return false }
        return navigateGridTabs?(kind, target) == true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleNavigationShortcut(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// The vertical tabs' surface, a shade off the window's own color, with a line along its edge.
private final class SidebarBackdrop: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.04).setFill()
        bounds.fill(using: .sourceOver)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill(using: .sourceOver)
    }
}

/// The line between the vertical tabs and the content, dragged to resize them.
private final class SidebarEdge: NSView {
    var dragged: ((CGFloat) -> Void)?
    var ended: (() -> Void)?
    var reset: (() -> Void)?
    /// From the line to where the drag took hold.
    private var grip: CGFloat = 0
    private var moved = false
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

    override func mouseDown(with event: NSEvent) {
        moved = false
        if event.clickCount == 2 { reset?(); return }
        grip = event.locationInWindow.x - convert(NSPoint(x: bounds.midX, y: 0), to: nil).x
    }
    override func mouseDragged(with event: NSEvent) {
        guard event.clickCount < 2 else { return }
        moved = true
        dragged?(event.locationInWindow.x - grip)
    }
    override func mouseUp(with event: NSEvent) { if moved { ended?() } }
}

private final class WorkspaceContentView: NSView {
    static let terminalInset: CGFloat = 10
    static let terminalTopInset: CGFloat = 12
    private var contentInset: CGFloat = 0
    /// How far the content reaches up into the empty space below the group bar.
    private var contentRise: CGFloat = 0

    // Ignore transient empty bounds until the window has a real layout.
    func contentFrame(inset: CGFloat) -> CGRect? {
        // AppKit coordinates grow upward, so subtract the top margin from
        // the height while keeping utility panels flush with their container.
        let topInset = inset > 0 ? Self.terminalTopInset : 0
        let rect = CGRect(x: bounds.minX + inset, y: bounds.minY + inset,
                          width: bounds.size.width - 2 * inset, height: bounds.size.height - inset - topInset)
        guard rect.size.width > 0, rect.size.height > 0, !rect.isInfinite, rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite else { return nil }
        return rect
    }

    func show(_ view: NSView, inset: CGFloat, rise: CGFloat = 0) {
        contentInset = inset
        contentRise = rise
        if subviews.first !== view {
            subviews.first?.removeFromSuperview()
            view.removeFromSuperview()
            view.autoresizingMask = []
            addSubview(view)
        }
        fitContent()
    }

    override func layout() {
        super.layout()
        fitContent()
    }

    private func fitContent() {
        guard let view = subviews.first, var rect = contentFrame(inset: contentInset) else { return }
        rect.size.height += contentRise
        guard view.frame != rect else { return }
        view.frame = rect
    }
}

/// A maximized terminal under its title bar. The terminal view is borrowed
/// from its session, like a grid card borrows it.
private final class MaximizedTerminalView: NSView {
    private let header: NSView
    private weak var terminal: NSView?

    init(header: NSView) {
        self.header = header
        super.init(frame: .zero)
        addSubview(header)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func attach(_ view: NSView) {
        if view.superview !== self {
            if let terminal, terminal.superview === self { terminal.removeFromSuperview() }
            view.removeFromSuperview()
            view.autoresizingMask = []
            addSubview(view)
        }
        terminal = view
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = ActivityTileLayout.header
        header.frame = CGRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height)
        // The terminal fills everything below the bar, edge to edge.
        let frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - height)
        guard let terminal, terminal.superview === self, frame.width > 0, frame.height > 0,
              terminal.frame != frame else { return }
        terminal.frame = frame
    }
}

private final class Session {
    let id: Int
    let view: LocalProcessTerminalView
    let shortcutSlot: Int
    let persistentID: UUID
    var pane: PersistentTerminal.Pane?
    var title: String
    var directory = FileManager.default.currentDirectoryPath
    var branch: String?
    var hasReportedDirectory = false
    var lastReconnect: TimeInterval?
    init(_ id: Int, _ view: LocalProcessTerminalView, _ title: String, shortcutSlot: Int, persistentID: UUID) {
        self.persistentID = persistentID
        self.id = id; self.view = view; self.title = title; self.shortcutSlot = shortcutSlot
    }
}

private struct TerminalStatus: Sendable {
    let pane: PersistentTerminal.Pane
    let busy: Bool
    /// Its Claude is working on a reply.
    let working: Bool
    let status: String
    let icon: String?
    var limits: [String]
    let resources: ProcessResources?
    /// Read each time: a switch in the terminal does not change its folder.
    let branch: String?

    static func capture(_ panes: [PersistentTerminal.Pane], directory: URL, server: PersistentTerminal? = nil) -> [UUID: TerminalStatus] {
        let showsUsage = TerminalReadouts.showsUsage
        let measures = TerminalReadouts.showsResources || TerminalReadouts.showsGroupResources
        let resources = measures ? ProcessResourceSampler.shared.sample(panes.map { ($0.id, $0.pid) }) : [:]
        let working = ClaudeActivity.working()
        var claudeUsage: [UUID: ClaudeLimits.Snapshot] = [:]
        var captured = Dictionary(panes.map { pane in
            let group = pane.foregroundProcessGroup
            let busy = group > 0 && group != pane.pid
            var buffer = [CChar](repeating: 0, count: 1024)
            let name = busy && proc_name(group, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
            let status = busy ? (name ?? "Foreground task") + " running" : (group > 0 ? "" : "Checking status")
            let icon = busy ? ForegroundProgram.icon(pid: group, name: name, title: pane.title) : nil
            let holdsScroll = ["claude", "openai", "gemini", "githubcopilot", "qwen", "amp", "opencode", "openclaw", "cursor", "grok"].contains(icon ?? "")
            if pane.holdsScroll != holdsScroll {
                try? server?.setScrollHold(holdsScroll, for: pane.id)
            }
            let usage = showsUsage && ["claude", "cursor", "grok"].contains(icon ?? "")
                ? ClaudeLimits.snapshot(at: directory.appendingPathComponent("limits-\(pane.id.uuidString)-\(group)")) : nil
            if icon == "claude" { claudeUsage[pane.id] = usage }
            let limits = usage.map { ClaudeLimits.rows($0) } ?? []
            return (pane.id, TerminalStatus(pane: pane, busy: busy, working: icon == "claude" && working.contains(pane.id), status: status, icon: icon, limits: limits,
                                             resources: resources[pane.id], branch: CompletionOrigin.branch(in: pane.directory)))
        }, uniquingKeysWith: { first, _ in first })
        let all = Array(claudeUsage.values)
        for (id, usage) in claudeUsage { captured[id]?.limits = ClaudeLimits.rows(ClaudeLimits.latest(usage, among: all)) }
        return captured
    }
}

private struct WindowSnapshot: Codable, Equatable {
    let frame: String
    let directories: [String]
    let persistentIDs: [UUID]?
    let shortcutSlots: [Int]?
    let activityBoards: ActivityBoards?
    let activityFocusedSlot: Int?
    let lastShellIndex: Int
    let panel: String?
}

private final class WorkspaceWindowController: NSObject, NSWindowDelegate, NSMenuItemValidation, NSToolbarDelegate, LocalProcessTerminalViewDelegate {
    weak var owner: AppDelegate?
    private(set) var savedSnapshot: WindowSnapshot?
    var isOpen: Bool { openedWorkspace }
    var nsWindow: NSWindow { window }
    var workspaceID: UUID { workspace.id }

    init(owner: AppDelegate) {
        self.owner = owner
        super.init()
        buildWindow()
        // Terminals take their group's colors when groups change or terminals move.
        schemeWatch = workspace.$activityBoards
            .map { $0.boards.map { [String($0.id), $0.colorScheme ?? ""] + $0.slots.map(String.init) } }
            .removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applySchemes() } }
    }
    private var schemeWatch: AnyCancellable?
    private var sessions: [Session] = []
    private let workspace = WorkspaceState()
    private let body = WorkspaceContentView()
    private weak var terminalBar: NSView?
    private var terminalBarWatch: AnyCancellable?
    private var terminalBarHide: DispatchWorkItem?
    /// Slide the content below the terminal bar while it shows.
    private var bodyTop: NSLayoutConstraint?
    private var bodyBottom: NSLayoutConstraint?
    /// Starts the content beside the vertical tabs while they show.
    private var bodyLeading: NSLayoutConstraint?
    private var verticalTabViews: [NSView] = []
    private var verticalTabsWatch: AnyCancellable?
    private var tabsWidthWatch: AnyCancellable?
    private var flyoutWatch: AnyCancellable?
    private let navigationItem = NSToolbarItem.Identifier("bananaShell.navigation")
    private var window: ShellWindow!
    private lazy var keys = themedHost(rootView: PublicKeyPanel())
    private lazy var activity: NSHostingView<ThemedRoot<ActivityPanel>> = themedHost(rootView: ActivityPanel(state: workspace, terminalView: { [weak self] id in
        self?.sessions.first(where: { $0.id == id })?.view
    }, close: { [weak self] in self?.removeShell($0) }, create: { [weak self] in self?.fillGroup(with: $0) },
       showPage: { [weak self] in
           self?.workspace.activityBoards.setAppPage($0)
           self?.select(.activity)
       },
       releaseFocus: { [weak self] in self?.releaseActivityFocus() },
       expand: { [weak self] id in self?.select(.shell(id)) },
       receiveCard: { [weak self] payload, group, terminal, zone in
           guard let self else { return false }
           return self.owner?.moveItems(payload, to: self, group: group, relativeTo: terminal, zone: zone) ?? false
       }))
    private func releaseActivityFocus() {
        if let responder = window.firstResponder as? NSView,
           let session = sessions.first(where: { responder === $0.view || responder.isDescendant(of: $0.view) }) {
            GazeFocus.shared.yield(window: workspace.id, session: session.id)
        }
        window.makeFirstResponder(activity)
    }
    private lazy var maximized: MaximizedTerminalView = {
        let header = themedHost(rootView: MaximizedTerminalHeader(state: workspace,
            focus: { [weak self] id in
                // The first click of a double-click may arrive after the terminal went back to its grid.
                guard let self, self.workspace.selected == .shell(id),
                      let session = self.sessions.first(where: { $0.id == id }) else { return }
                self.window.makeFirstResponder(session.view)
            },
            restore: { [weak self] in self?.restoreToGrid($0) }, close: { [weak self] in self?.removeShell($0) }))
        // AppKit owns the frame; SwiftUI must not size the bar.
        header.sizingOptions = []
        return MaximizedTerminalView(header: header)
    }()

    /// Return a maximized terminal to its grid, focused.
    private func restoreToGrid(_ id: Int) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        select(.activity)
        workspace.activityBoards.reveal(session.shortcutSlot)
        workspace.activityTerminal = id
    }

    private let themeDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/bananaShell/TerminalSessions" + PersistentTerminal.profileSuffix)
    private var terminalServer: PersistentTerminal?
    private var restoringWorkspace = false
    private var serial = 0
    private var lastShell: Int?
    private var openedWorkspace = false

    fileprivate func saveWindow() {
        guard openedWorkspace, !restoringWorkspace else { return }
        let panel: String?
        switch workspace.selected {
        case .dashboard: panel = "dashboard"
        case .keys: panel = "keys"
        case .settings: panel = "settings"
        case .activity: panel = "activity"
        case .themes: panel = "themes"
        case .extensions: panel = "extensions"
        case .shell: panel = nil
        }
        let directories = sessions.map(\.directory)
        let state = WindowSnapshot(frame: NSStringFromRect(window.frame), directories: directories, persistentIDs: sessions.map(\.persistentID),
                                   shortcutSlots: sessions.map(\.shortcutSlot), activityBoards: workspace.activityBoards,
                                   activityFocusedSlot: sessions.first { $0.id == workspace.activityTerminal }?.shortcutSlot, lastShellIndex: sessions.firstIndex { $0.id == lastShell } ?? 0, panel: panel)
        guard savedSnapshot != state else { return }
        savedSnapshot = state
        owner?.saveWindows()
    }

    func openWorkspace(snapshot: WindowSnapshot?, live: [PersistentTerminal.Pane], serverLost: Bool = false) {
        guard !openedWorkspace else { return }
        do { terminalServer = try owner?.terminalServer ?? PersistentTerminal() }
        catch { showTerminalError(error); return }
        openedWorkspace = true
        let prefs = UserDefaults.standard
        restoringWorkspace = true
        defer { restoringWorkspace = false; saveWindow() }
        if let state = snapshot, prefs.object(forKey: "restoreLastWindow") as? Bool ?? true {
            let frame = NSRectFromString(state.frame)
            if let screen = NSScreen.screens.max(by: {
                let a = $0.visibleFrame.intersection(frame), b = $1.visibleFrame.intersection(frame)
                return a.width * a.height < b.width * b.height
            }), screen.visibleFrame.intersects(frame) {
                var rect = frame
                let bounds = screen.visibleFrame
                rect.size.width = min(max(rect.width, window.minSize.width), bounds.width)
                rect.size.height = min(max(rect.height, window.minSize.height), bounds.height)
                rect.origin.x = min(max(rect.minX, bounds.minX), bounds.maxX - rect.width)
                rect.origin.y = min(max(rect.minY, bounds.minY), bounds.maxY - rect.height)
                window.setFrame(rect, display: false)
            }
        }
        var remaining = live
        if let snapshot {
            for (index, path) in snapshot.directories.enumerated() {
                let id = snapshot.persistentIDs.flatMap { $0.indices.contains(index) ? $0[index] : nil }
                let pane = id.flatMap { id in remaining.first { $0.id == id } }
                // With the server still running, a missing session exited or was closed.
                // When the whole server is gone (reboot, logout, crash), start fresh
                // shells in the saved folders under the same IDs and shortcut slots.
                // Legacy snapshots always recreate fresh shells from folders.
                guard pane != nil || snapshot.persistentIDs == nil || serverLost else { continue }
                createTerminalTab(selecting: false, directory: pane?.directory ?? path,
                                  restoredSlot: snapshot.shortcutSlots.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                                  persistentID: pane?.id ?? id, recreating: pane == nil && id != nil)
                if let pane { remaining.removeAll { $0.id == pane.id } }
            }
        } else {
            // Lay out the group before starting its first PTY at the tile's size.
            select(.activity)
        }
        for pane in remaining {
            createTerminalTab(selecting: false, directory: pane.directory, restoredSlot: pane.slot, persistentID: pane.id)
        }
        if sessions.isEmpty && snapshot?.directories.isEmpty != true { createTerminalTab(selecting: false) }
        guard let snapshot else {
            if let first = sessions.first { focusTerminalInGrid(first.id) }
            return
        }
        var boards = snapshot.activityBoards ?? ActivityBoards()
        boards.reconcile(with: sessions.map(\.shortcutSlot))
        workspace.activityBoards = boards
        guard !sessions.isEmpty else { select(.activity); return }
        if let slot = snapshot.activityFocusedSlot, boards.current.visibleSlots.contains(slot) {
            workspace.activityTerminal = sessions.first { $0.shortcutSlot == slot }?.id
        }
        let lastIndex = snapshot.lastShellIndex
        let lastPersistentID = snapshot.persistentIDs.flatMap { $0.indices.contains(lastIndex) ? $0[lastIndex] : nil }
        lastShell = sessions.first { $0.persistentID == lastPersistentID }?.id ??
            sessions[sessions.indices.contains(lastIndex) ? lastIndex : 0].id
        if let panel = snapshot.panel, let tab = ["dashboard": WorkspaceTab.dashboard, "keys": .keys, "activity": .activity, "settings": .settings, "themes": .themes, "extensions": .extensions][panel] {
            select(tab)
        } else if let lastShell { select(.shell(lastShell)) }
    }

    private func buildWindow() {
        // Leave desktop space around a new window; restored windows keep their saved frame.
        let visibleWidth = NSScreen.main?.visibleFrame.width ?? 0
        let width: CGFloat = visibleWidth > 0 ? min(1600, floor(visibleWidth * 0.90)) : 1140
        let initialRect = NSRect(x: 0, y: 0, width: width, height: 560)
        window = ShellWindow(contentRect: initialRect,
                          styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.selectTabAtIndex = { [weak self] in self?.selectShellTab(at: $0) }
        window.navigateGridTabs = { [weak self] kind, target in
            guard let self, self.workspace.navigate(kind, to: target) else { return false }
            self.select(.activity)
            return true
        }
        window.canBrowsePages = { [weak self] in
            guard let self, self.workspace.selected == .activity, self.workspace.activityTerminal == nil,
                  !(self.window.firstResponder is NSText) else { return false }
            // A mouse click can focus a terminal before its published selection updates.
            guard let responder = self.window.firstResponder as? NSView else { return true }
            return !self.sessions.contains { responder === $0.view || responder.isDescendant(of: $0.view) }
        }
        window.peersOfTerminal = { [weak self] terminal in
            guard let self, let source = self.sessions.first(where: { $0.view === terminal }),
                  self.workspace.selectedTerminals.contains(source.id) else { return [] }
            return self.sessions.filter { $0 !== source && self.workspace.selectedTerminals.contains($0.id) }
                .compactMap { $0.view as? ComposingProcessTerminalView }
        }
        window.clickedTerminal = { [weak self] terminal in
            guard let self, let id = self.sessions.first(where: { $0.view === terminal })?.id else { return }
            self.workspace.clickOutsideSelection(id)
        }
        window.endTerminalSelection = { [weak self] in
            guard let self, !self.workspace.selectedTerminals.isEmpty else { return false }
            self.workspace.clearSelection()
            return true
        }
        window.responderChanged = { [weak self] responder in
            if let self {
                let view = self.workspace.selected == .dashboard ? responder as? NSView : nil
                let id = view.flatMap { view in self.sessions.first { view === $0.view || view.isDescendant(of: $0.view) }?.persistentID }
                if self.workspace.dashboardTerminal != id { self.workspace.dashboardTerminal = id }
            }
            guard let self, self.workspace.selected == .activity, let view = responder as? NSView,
                  let session = self.sessions.first(where: { view === $0.view || view.isDescendant(of: $0.view) }),
                  self.workspace.activityBoards.current.visibleSlots.contains(session.shortcutSlot) else { return }
            if self.workspace.activityTerminal != session.id { self.workspace.activityTerminal = session.id }
        }
        window.tabbingMode = .disallowed
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = shellSurface
        window.title = "bananaShell"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // The title bar leaves the same space above the group bar as below it.
        window.toolbarStyle = .unified
        let toolbar = NSToolbar(identifier: "bananaShell.titlebar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        if #available(macOS 15, *) { toolbar.allowsDisplayModeCustomization = false }
        window.toolbar = toolbar
        window.contentMinSize = Self.minimumContentSize
        let bar = themedHost(rootView: TerminalToolbar(state: workspace, select: { [weak self] in self?.select($0) },
            focusTerminal: { [weak self] in self?.focusTerminalInGrid($0) },
            close: { [weak self] in self?.removeShell($0) },
            move: { [weak self] in self?.moveShell($0, to: $1) },
            receivePage: { [weak self] payload, group, page in
                guard let self else { return false }
                return self.owner?.moveItems(payload, to: self, group: group, page: page) ?? false
            }, receiveTerminal: { [weak self] payload, group, terminal in
                guard let self else { return false }
                return self.owner?.moveItems(payload, to: self, group: group, relativeTo: terminal) ?? false
            }))
        let root = NSView(frame: window.contentView?.bounds ?? initialRect)
        // AppKit owns this frame. An empty bar otherwise publishes a maximum
        // width of zero and collapses the window when a utility tab hides it.
        bar.sizingOptions = []
        window.contentView = root
        let contentGuide = window.contentLayoutGuide as! NSLayoutGuide
        // The bar sits over the top of the content. Showing it slides the content
        // down by its height without resizing it, so terminals never reflow and
        // the cards' name bars stay in view.
        for view in [body, bar as NSView] {
            root.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.trailingAnchor.constraint(equalTo: root.trailingAnchor).isActive = true
        }
        let bodyLeading = body.leadingAnchor.constraint(equalTo: root.leadingAnchor)
        NSLayoutConstraint.activate([bodyLeading, bar.leadingAnchor.constraint(equalTo: root.leadingAnchor)])
        self.bodyLeading = bodyLeading
        addVerticalTabs(to: root, below: contentGuide)
        let bodyTop = body.topAnchor.constraint(equalTo: contentGuide.topAnchor)
        let bodyBottom = body.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: contentGuide.topAnchor, constant: -Self.terminalBarRise),
                                     bar.heightAnchor.constraint(equalToConstant: Self.terminalBarHeight),
                                     bodyTop, bodyBottom])
        self.bodyTop = bodyTop
        self.bodyBottom = bodyBottom
        terminalBar = bar
        bar.isHidden = true
        // A group with a single page has nothing to switch between: its grid shows every terminal.
        // Vertical tabs list the pages already.
        let hasPages = workspace.$selected.combineLatest(workspace.$activityBoards, UserDefaults.standard.publisher(for: \.verticalTabs))
            .map { selected, boards, vertical in !vertical && selected.showsTerminals && boards.current.pageCount > 1 }
            .removeDuplicates()
        terminalBarWatch = workspace.$hoveredGroupTab.map { $0 != nil }
            .combineLatest(workspace.$hoveringTerminalBar, workspace.$draggingWorkspaceItem, hasPages)
            .map { group, bar, dragging, hasPages in hasPages && (group || bar || dragging) }
            .removeDuplicates()
            .sink { [weak self] reveal in self?.revealTerminalBar(reveal) }
        window.center()
    }

    private static let minimumContentSize = NSSize(width: 440, height: 200)

    /// The sidebar runs the window's full height; its list starts below the title bar.
    private func addVerticalTabs(to root: NSView, below contentGuide: NSLayoutGuide) {
        let backdrop = SidebarBackdrop()
        let tabs = themedHost(rootView: groupTabs(.sidebar))
        tabs.sizingOptions = []
        let edge = SidebarEdge()
        edge.toolTip = "Drag to resize the tabs; double-click for their usual width"
        edge.dragged = { [weak self] in self?.dragTabsEdge(to: $0) }
        edge.ended = { [weak self] in
            guard let self else { return }
            UserDefaults.standard.verticalTabsWidth = self.workspace.tabsWidth
        }
        edge.reset = { UserDefaults.standard.verticalTabsWidth = VerticalTabs.width }
        for view in [backdrop, tabs as NSView, edge] {
            root.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.bottomAnchor.constraint(equalTo: root.bottomAnchor).isActive = true
        }
        let width = backdrop.widthAnchor.constraint(equalToConstant: VerticalTabs.width)
        let listWidth = tabs.widthAnchor.constraint(equalToConstant: VerticalTabs.width)
        let fullHeight = backdrop.topAnchor.constraint(equalTo: root.topAnchor)
        // The window buttons are wider than the slim tabs, which start below them.
        let belowTitleBar = backdrop.topAnchor.constraint(equalTo: contentGuide.topAnchor)
        NSLayoutConstraint.activate([width, listWidth, fullHeight,
                                     backdrop.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                                     tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                                     tabs.topAnchor.constraint(equalTo: contentGuide.topAnchor),
                                     edge.topAnchor.constraint(equalTo: contentGuide.topAnchor),
                                     edge.widthAnchor.constraint(equalToConstant: 7),
                                     edge.centerXAnchor.constraint(equalTo: backdrop.trailingAnchor)])
        verticalTabViews = [backdrop, tabs, edge]
        tabsWidthWatch = UserDefaults.standard.publisher(for: \.verticalTabsWidth).removeDuplicates()
            .sink { [weak self] saved in
                guard let self else { return }
                let fitted = VerticalTabs.fitted(saved)
                if self.workspace.tabsWidth != fitted { self.workspace.tabsWidth = fitted }
            }
        verticalTabsWatch = UserDefaults.standard.publisher(for: \.verticalTabs).removeDuplicates()
            .combineLatest(workspace.$tabsWidth.removeDuplicates())
            .sink { [weak self] shown, tabsWidth in
                let slim = tabsWidth < VerticalTabs.narrowest
                width.constant = tabsWidth
                if !slim { listWidth.constant = tabsWidth }
                (slim ? fullHeight : belowTitleBar).isActive = false
                (slim ? belowTitleBar : fullHeight).isActive = true
                self?.showVerticalTabs(shown, width: tabsWidth)
            }
        // The slim tabs' list floats over the content, in the same view.
        flyoutWatch = workspace.$flyoutGroup.map { $0 != nil }.combineLatest(workspace.$tabsWidth)
            .filter { $1 < VerticalTabs.narrowest }
            .map { open, slim in open ? slim + VerticalTabs.flyoutGap + VerticalTabs.flyoutWidth + 24 : slim }
            .removeDuplicates()
            .sink { listWidth.constant = $0 }
    }

    /// Follows the pointer, leaving the terminals their least width.
    private func dragTabsEdge(to x: CGFloat) {
        workspace.closeFlyout()
        let room = window.frame.width - Self.minimumContentSize.width
        let width = VerticalTabs.fitted(min(x, max(room, VerticalTabs.narrowest)))
        if workspace.tabsWidth != width { workspace.tabsWidth = width }
    }

    private func showVerticalTabs(_ shown: Bool, width tabsWidth: CGFloat) {
        verticalTabViews.forEach { $0.isHidden = !shown }
        let width = shown ? tabsWidth : 0
        bodyLeading?.constant = width
        // The terminals keep their own least width beside the sidebar.
        let least = Self.minimumContentSize.width + width
        window.contentMinSize = NSSize(width: least, height: Self.minimumContentSize.height)
        if window.frame.width < least, !window.styleMask.contains(.fullScreen) {
            var frame = window.frame
            frame.size.width = least
            if let visible = window.screen?.visibleFrame { frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - least)) }
            window.setFrame(frame, display: true)
        }
    }

    private static let terminalBarHeight: CGFloat = 34
    /// Centers the bar's tabs between the group bar and the cards.
    private static let terminalBarRise: CGFloat = 4

    /// Moves the content below the bar, or back up, keeping its size.
    private func slideBody(down: Bool, duration: TimeInterval) {
        let offset = down ? Self.terminalBarHeight : 0
        guard let bodyTop, let bodyBottom, bodyTop.constant != offset else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            bodyTop.animator().constant = offset
            bodyBottom.animator().constant = offset
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    /// Shows the terminal bar at once; hides it after a brief pause. The group
    /// tab's own hover grace already lets the pointer travel down onto the bar.
    private func revealTerminalBar(_ reveal: Bool) {
        terminalBarHide?.cancel()
        terminalBarHide = nil
        guard let bar = terminalBar else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reveal {
            guard bar.isHidden || bar.alphaValue < 1 else { return }
            if bar.isHidden { bar.alphaValue = 0; bar.isHidden = false }
            slideBody(down: true, duration: reduceMotion ? 0 : 0.16)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = reduceMotion ? 0 : 0.12
                bar.animator().alphaValue = 1
            }
            return
        }
        let hide = DispatchWorkItem { [weak self, weak bar] in
            guard let bar else { return }
            self?.slideBody(down: false, duration: reduceMotion ? 0 : 0.18)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = reduceMotion ? 0 : 0.15
                bar.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    // Hidden, the bar neither catches clicks nor hovers over the terminal.
                    guard self?.terminalBarHide == nil, bar.alphaValue == 0 else { return }
                    bar.isHidden = true
                    // Closing the second-to-last page hides the bar under the pointer.
                    self?.workspace.hoveringTerminalBar = false
                }
            })
            self?.terminalBarHide = nil
        }
        terminalBarHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: hide)
    }

    func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    var terminalIDs: [UUID] { sessions.map(\.persistentID) }

    /// The terminal the user is looking at in this window, if it is the key window.
    /// The terminal with the keyboard on this window's Dashboard.
    var dashboardTerminal: UUID? { workspace.selected == .dashboard ? workspace.dashboardTerminal : nil }

    var visibleTerminal: UUID? {
        guard window.isKeyWindow, window.isVisible, !window.isMiniaturized else { return nil }
        let id: Int?
        switch workspace.selected {
        case .shell(let shell): id = shell
        case .activity: id = workspace.activityTerminal
        case .dashboard: return workspace.dashboardTerminal
        default: id = nil
        }
        return id.flatMap { id in sessions.first { $0.id == id }?.persistentID }
    }

    func notifyClaudeCompletion(_ event: ClaudeCompletion, using notch: ClaudeCompletionNotch,
                                notifications: AlertNotifications) -> Bool {
        let id = event.pane
        guard let session = sessions.first(where: { $0.persistentID == id }) else { return false }
        guard !event.quiet else { return true }
        // The name on the terminal's tab, so the alert and the tab match.
        let tab = workspace.tab(id: session.id)
        let title = tab?.label ?? session.title
        let folder = URL(fileURLWithPath: session.directory).lastPathComponent
        switch AlertDestination.current {
        case .notch:
            let boards = workspace.activityBoards.boards
            let group = boards.firstIndex { $0.slots.contains(session.shortcutSlot) }
            let origin = CompletionOrigin(logo: event.sender.logo.flatMap(ProgramLogos.image(named:)),
                                          logoTint: event.sender == .claude ? CompletionOrigin.claudeTint
                                            : event.sender.logo == nil ? nil : .white,
                                          project: folder == title ? nil : folder,
                                          group: group.map { boards[$0].title },
                                          branch: CompletionOrigin.branch(in: session.directory),
                                          accent: group.map { CompletionOrigin.groupAccents[$0 % CompletionOrigin.groupAccents.count] })
            notch.show(title: title, summary: event.summary, source: event.sender, terminal: event.pane, origin: origin) { [weak owner] in
                // It may have moved to another window since.
                owner?.openTerminal(id)
            }
        case .notificationCenter:
            notifications.postCompletion(title: title, summary: event.summary, source: event.sender, pane: id)
        }
        return true
    }

    /// Takes the unseen alerts of this window's terminals, for the counts on its group tabs.
    func showUnseenAlerts(_ counts: [UUID: Int]) {
        let own = Dictionary(uniqueKeysWithValues: sessions.compactMap { session in counts[session.persistentID].map { (session.id, $0) } })
        if workspace.unseenAlerts != own { workspace.unseenAlerts = own }
    }

    /// A finished terminal of this window, as its tab and group name it now.
    func dashboardCard(_ finished: FinishedTerminal) -> DashboardCard? {
        guard let session = sessions.first(where: { $0.persistentID == finished.id }) else { return nil }
        return DashboardCard(terminal: finished, title: workspace.tab(id: session.id)?.label ?? session.title,
                             group: workspace.activityBoards.boards.first { $0.slots.contains(session.shortcutSlot) }?.title,
                             branch: session.branch, path: (session.directory as NSString).abbreviatingWithTildeInPath,
                             window: workspace.id)
    }

    func owns(_ id: UUID) -> Bool { sessions.contains { $0.persistentID == id } }

    /// Reveals the terminal with this persistent ID, if this window owns it.
    func openTerminal(_ id: UUID) -> Bool {
        guard let session = sessions.first(where: { $0.persistentID == id }) else { return false }
        focusTerminalInGrid(session.id)
        show()
        return true
    }

    /// Groups and their terminals in shortcut order, for the notch terminal.
    var notchGroups: [NotchTerminalGroup] {
        // Numbered as in the window; app pages only stand in when nothing else can hold a terminal.
        let numbered = workspace.activityBoards.numbered
        return (numbered.isEmpty ? workspace.activityBoards.boards : numbered).map { board in
            NotchTerminalGroup(id: board.id, title: board.title, icon: board.icon, terminals: board.slots.compactMap { slot in
                sessions.first { $0.shortcutSlot == slot }.map { session in
                    let name = URL(fileURLWithPath: session.directory).lastPathComponent
                    return NotchTerminalTarget(id: session.persistentID, title: name.isEmpty ? session.title : name,
                                               background: session.view.nativeBackgroundColor, scheme: scheme(of: session))
                }
            })
        }
    }

    /// A terminal created from the notch: in that group, in the folder of the one beside it.
    func createNotchTerminal(inGroup group: Int, near: UUID?) -> UUID? {
        guard workspace.activityBoards.boards.contains(where: { $0.id == group }) else { return nil }
        let showedPage = workspace.showsGroupPage
        if workspace.activityBoards.selected != group { workspace.activityBoards.select(group) }
        if showedPage { workspace.activityBoards.setAppPage(nil); select(.activity) }
        let before = Set(sessions.map(\.persistentID))
        let directory = near.flatMap { id in sessions.first { $0.persistentID == id }?.directory }
        createTerminalTab(selecting: false, directory: directory)
        return sessions.first { !before.contains($0.persistentID) }?.persistentID
    }

    /// The terminal the user last looked at in this window.
    /// Prefers the terminal with keyboard focus, then the shown tab, the focused grid
    /// tile, the first terminal on the visible page, and finally the last shell.
    var lastTerminal: UUID? {
        if let responder = window.firstResponder as? NSView,
           let session = sessions.first(where: { responder === $0.view || responder.isDescendant(of: $0.view) }) {
            return session.persistentID
        }
        let board = workspace.activityBoards.current
        let visible = board.visibleSlots.first.flatMap { slot in sessions.first { $0.shortcutSlot == slot }?.id }
        let id: Int?
        switch workspace.selected {
        case .shell(let shell): id = shell
        case .activity: id = workspace.activityTerminal ?? visible
        default: id = lastShell ?? visible
        }
        return (id.flatMap { id in sessions.first { $0.id == id } }
            ?? board.slots.lazy.compactMap { slot in self.sessions.first { $0.shortcutSlot == slot } }.first
            ?? sessions.first)?.persistentID
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [navigationItem] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [navigationItem] }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier == navigationItem else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = "Workspace tabs"
        let host = themedHost(rootView: groupTabs(.titleBar))
        host.sizingOptions = []
        host.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        host.heightAnchor.constraint(equalToConstant: WorkspaceTabMetrics.trayHeight).isActive = true
        item.view = host
        item.autovalidates = false
        if #available(macOS 26, *) { item.isBordered = false; item.isNavigational = true }
        return item
    }

    private func groupTabs(_ placement: FavoriteTabs.Placement) -> FavoriteTabs {
        FavoriteTabs(placement: placement, state: workspace, select: { [weak self] in self?.select($0) },
            detach: { [weak self] id, point in self?.detachGroup(id, at: point) },
            receiveDrop: { [weak self] payload, group in
                guard let self else { return false }
                return self.owner?.moveItems(payload, to: self, group: group) ?? false
            }, receiveGroup: { [weak self] payload in
                guard let self else { return false }
                return self.owner?.moveGroup(payload, to: self) ?? false
            }, closeGroup: { [weak self] id in self?.closeGroup(id) },
            createTerminal: { [weak self] in self?.newTab(nil) },
            openDashboard: { [weak self] in self?.openPage(.dashboard) }, dashboard: owner?.dashboard,
            focusTerminal: { [weak self] in self?.focusTerminalInGrid($0) },
            closeTerminal: { [weak self] in self?.removeShell($0) },
            receivePage: { [weak self] payload, group, page in
                guard let self else { return false }
                return self.owner?.moveItems(payload, to: self, group: group, page: page) ?? false
            }, receiveTerminal: { [weak self] payload, group, terminal in
                guard let self else { return false }
                return self.owner?.moveItems(payload, to: self, group: group, relativeTo: terminal) ?? false
            })
    }

    private lazy var settings = themedHost(rootView: PromptSettings { [weak self] in self?.owner?.applyTheme() })
    private lazy var dashboard = themedHost(rootView: DashboardView(model: owner?.dashboard ?? DashboardModel(), state: workspace, terminal: { [weak self] id in
        self?.sessions.first { $0.persistentID == id }.map { ($0.view, $0.view.nativeBackgroundColor) }
    }))
    private lazy var themes = themedHost(rootView: ThemeMarketplaceView())
    private lazy var extensions = themedHost(rootView: ExtensionMarketplaceView())
    @objc func showPromptSettings(_ sender: Any?) { openPage(.settings) }
    func showPage(_ page: AppPage) { openPage(page); show() }

    /// Goes to the group that is `page`, or shows the page over the current group.
    private func openPage(_ page: AppPage) {
        if let board = workspace.activityBoards.boards.first(where: { $0.appPage == page }) {
            workspace.activityTerminal = nil
            workspace.activityBoards.select(board.id)
        }
        select(page.tab)
    }

    private func writeTheme() throws {
        try FileManager.default.createDirectory(at: themeDirectory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try PromptSetup.liveConfiguration().write(to: themeDirectory.appendingPathComponent("state"), atomically: true, encoding: .utf8)
    }
    private func refreshPrompt(_ sessionID: Int) {
        guard let session = sessions.first(where: { $0.id == sessionID }) else { return }
        let fd = open(themeDirectory.appendingPathComponent(session.persistentID.uuidString).path, O_RDWR | O_NONBLOCK)
        if fd >= 0 { var byte: UInt8 = 10; _ = write(fd, &byte, 1); Darwin.close(fd) }
    }
    func applyTheme() {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let color = PromptSetup.background(forShell: shell)
        do { try writeTheme() } catch { NSLog("Could not update prompt: %@", error.localizedDescription); return }
        let font = terminalFont(size: 14)
        for session in sessions {
            if session.view.font.fontName != font.fontName { session.view.font = font }
            refreshPrompt(session.id)
        }
        applySchemes()
        let surface = ThemeStore.shared.scheme(for: nil)?.backgroundColor ?? color
        workspace.tabColor = surface
        window.backgroundColor = surface
    }

    /// Terminal colors only: each group's own scheme, else the theme's.
    func applySchemes() {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let fallback = PromptSetup.background(forShell: shell)
        let boards = workspace.activityBoards.boards
        for session in sessions {
            let choice = boards.first { $0.slots.contains(session.shortcutSlot) }?.colorScheme
            TerminalTheme.apply(ThemeStore.shared.scheme(for: choice), to: session.view, defaultBackground: fallback)
        }
    }

    private func scheme(of session: Session) -> ThemeScheme? {
        ThemeStore.shared.scheme(for: workspace.activityBoards.boards.first { $0.slots.contains(session.shortcutSlot) }?.colorScheme)
    }

    func detachTerminals() {
        guard openedWorkspace else { return }
        openedWorkspace = false
        // These are tmux clients, not the shells owned by the server.
        window.makeFirstResponder(nil)
        for session in sessions {
            session.view.processDelegate = nil
            session.view.removeFromSuperview()
            session.view.terminate()
        }
        sessions.removeAll()
        // A closed window retains only its saved layout, not a terminal view's
        // potentially large screen/scrollback buffer through its content host.
        body.show(NSView(), inset: 0)
        if !workspace.tabs.isEmpty { workspace.tabs = [] }
    }

    private func showTerminalError(_ error: Error) {
        NSLog("Persistent terminal error: %@", error.localizedDescription)
        let alert = NSAlert()
        alert.messageText = "Could not connect to persistent terminals"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc func newGroup(_ sender: Any?) {
        workspace.activityBoards.add()
        workspace.activityTerminal = nil
        select(.activity)
    }

    /// Opens an empty group in `grid`, with a terminal in each of its places.
    private func fillGroup(with grid: ActivityGrid) {
        guard openedWorkspace, workspace.selected == .activity, workspace.activityBoards.current.slots.isEmpty else { return }
        workspace.activityBoards.setGrid(grid, keeping: nil)
        for _ in 0..<grid.capacity {
            let count = sessions.count
            createTerminalTab(selecting: false)
            // It failed and said so; don't repeat the alert for every place.
            if sessions.count == count { break }
        }
        if let slot = workspace.activityBoards.current.slots.first,
           let first = sessions.first(where: { $0.shortcutSlot == slot }) { focusTerminalInGrid(first.id) }
    }

    private func closeGroup(_ id: Int) {
        guard openedWorkspace, let board = workspace.activityBoards.boards.first(where: { $0.id == id }) else { return }
        let wasActive = workspace.activityBoards.selected == id
        let showedPage = workspace.showsGroupPage
        let closing = sessions.filter { board.slots.contains($0.shortcutSlot) }
        do { try terminalServer?.kill(closing.map(\.persistentID)) }
        catch { showTerminalError(error); return }
        for session in closing {
            removeClosedShell(session.id, closingWindowWhenEmpty: false, refreshing: false)
        }
        if workspace.activityBoards.boards.count == 1 {
            window.close()
            return
        }
        workspace.activityBoards.close(id)
        if wasActive && (workspace.selected.showsTerminals || showedPage) { select(.activity) }
        else { refresh() }
    }

    private func detachGroup(_ id: Int, at point: NSPoint) {
        guard let owner, window.attachedSheet == nil,
              let board = workspace.activityBoards.boards.first(where: { $0.id == id }) else { return }
        owner.moveGroup { destination in
            let closesSource = workspace.activityBoards.boards.count == 1
            let showedPage = workspace.activityBoards.selected == id && workspace.showsGroupPage
            let moved = sessions.filter { board.slots.contains($0.shortcutSlot) }
            let movedIDs = Set(moved.map(\.id))
            let focused = workspace.activityTerminal.flatMap { movedIDs.contains($0) ? $0 : nil }
            window.makeFirstResponder(nil)
            sessions.removeAll { movedIDs.contains($0.id) }
            _ = workspace.activityBoards.detach(id)
            if focused != nil { workspace.activityTerminal = nil }
            if let lastShell, movedIDs.contains(lastShell) { self.lastShell = sessions.first?.id }
            for session in moved { session.view.removeFromSuperview() }
            if case let .shell(selected) = workspace.selected, movedIDs.contains(selected) { select(.activity) }
            if showedPage { select(.activity) }
            refresh()

            // Move the existing SwiftTerm views and clients. No shell is restarted or reattached.
            destination.sessions = moved
            destination.serial = moved.map(\.id).max() ?? 0
            destination.terminalServer = terminalServer
            destination.workspace.tabColor = workspace.tabColor
            destination.workspace.activityBoards = ActivityBoards(board: board)
            destination.workspace.activityTerminal = focused
            destination.lastShell = focused ?? moved.first?.id
            destination.openedWorkspace = true
            for session in moved { session.view.processDelegate = destination }
            destination.position(at: point, size: window.frame.size)
            destination.select(.activity)
            destination.refresh()
            destination.show()
            if closesSource { window.close() }
        }
    }

    private func position(at point: NSPoint, size: NSSize) {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? window.screen ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? NSRect(origin: .zero, size: size)
        let width = min(size.width, bounds.width), height = min(size.height, bounds.height)
        let origin = NSPoint(x: min(max(point.x - 100, bounds.minX), bounds.maxX - width),
                             y: min(max(point.y - height + 20, bounds.minY), bounds.maxY - height))
        window.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: false)
    }

    func moveGroup(_ payload: WorkspaceGroupDragPayload, to destination: WorkspaceWindowController) -> Bool {
        guard self !== destination, payload.sourceWindow == workspace.id,
              window.attachedSheet == nil, destination.window.attachedSheet == nil,
              let board = workspace.activityBoards.boards.first(where: { $0.id == payload.sourceGroup }) else { return false }
        let moved = board.slots.compactMap { slot in sessions.first { $0.shortcutSlot == slot } }
        guard moved.count == board.slots.count else { return false }
        let closesSource = workspace.activityBoards.boards.count == 1
        let showedPage = workspace.activityBoards.selected == board.id && workspace.showsGroupPage
        let movedIDs = Set(moved.map(\.id))
        let focusedIndex = moved.firstIndex { $0.id == workspace.activityTerminal }
        window.makeFirstResponder(nil)
        sessions.removeAll { movedIDs.contains($0.id) }
        _ = workspace.activityBoards.detach(board.id)
        if focusedIndex != nil { workspace.activityTerminal = nil }
        if let lastShell, movedIDs.contains(lastShell) { self.lastShell = sessions.first?.id }
        for session in moved { session.view.removeFromSuperview() }
        if case let .shell(id) = workspace.selected, movedIDs.contains(id) { select(.activity) }
        if showedPage { select(.activity) }
        refresh()

        let received = destination.adopt(moved, server: terminalServer)
        destination.workspace.activityBoards.receiveGroup(board, slots: received.map(\.shortcutSlot))
        destination.workspace.activityTerminal = focusedIndex.map { received[$0].id }
        destination.lastShell = destination.workspace.activityTerminal ?? received.first?.id
        destination.select(.activity)
        destination.saveWindow()
        destination.show()
        if closesSource { window.close() }
        return true
    }

    // Transfer ownership of live views, preserving their clients and persistent IDs.
    // The returned sessions stay in the caller's page order, not shortcut order.
    private func adopt(_ moved: [Session], server: PersistentTerminal?) -> [Session] {
        if terminalServer == nil { terminalServer = server }
        var received: [Session] = []
        for session in moved {
            let slot = TerminalSlots.assign(occupied: (sessions + received).map(\.shortcutSlot), preferred: session.shortcutSlot)
            serial += 1
            let replacement = Session(serial, session.view, session.title, shortcutSlot: slot, persistentID: session.persistentID)
            replacement.directory = session.directory
            replacement.hasReportedDirectory = session.hasReportedDirectory
            replacement.pane = session.pane
            replacement.lastReconnect = session.lastReconnect
            replacement.view.processDelegate = self
            received.append(replacement)
            if slot != session.shortcutSlot {
                do { try terminalServer?.setShortcutSlot(slot, for: session.persistentID) }
                catch { NSLog("Could not update terminal shortcut metadata: %@", error.localizedDescription) }
            }
        }
        sessions += received
        sessions.sort { $0.shortcutSlot < $1.shortcutSlot }
        return received
    }

    /// A page or terminal dropped outside every window opens in a new window, as
    /// that window's only group. A page keeps its layout; a terminal shows alone.
    /// The live views and clients move; no shell restarts.
    func detachItems(_ payload: WorkspaceDragPayload, at point: NSPoint) {
        guard let owner, payload.sourceWindow == workspace.id, !payload.slots.isEmpty,
              Set(payload.slots).count == payload.slots.count, window.attachedSheet == nil,
              let sourceBoard = workspace.activityBoards.boards.first(where: { $0.id == payload.sourceGroup }),
              payload.slots.allSatisfy(sourceBoard.slots.contains) else { return }
        let moved = payload.slots.compactMap { slot in sessions.first { $0.shortcutSlot == slot } }
        guard moved.count == payload.slots.count else { return }
        let layout: ActivityGrid = payload.isPage
            ? sourceBoard.page(containing: payload.slots[0]).map { sourceBoard.grid(on: $0) } ?? sourceBoard.grid
            : .single
        // Taking every terminal leaves nothing behind: the window moves instead.
        let closesSource = moved.count == sessions.count
        owner.moveGroup { destination in
            let movedIDs = Set(moved.map(\.id))
            window.makeFirstResponder(nil)
            sessions.removeAll { movedIDs.contains($0.id) }
            for slot in payload.slots { workspace.activityBoards.remove(slot) }
            if let focused = workspace.activityTerminal, movedIDs.contains(focused) { workspace.activityTerminal = nil }
            if let lastShell, movedIDs.contains(lastShell) { self.lastShell = sessions.first?.id }
            for session in moved { session.view.removeFromSuperview() }
            if case let .shell(id) = workspace.selected, movedIDs.contains(id) { select(.activity) }
            refresh()

            let received = destination.adopt(moved, server: terminalServer)
            destination.workspace.tabColor = workspace.tabColor
            destination.workspace.activityBoards = ActivityBoards(board: ActivityBoard(
                id: 1, grid: sourceBoard.grid, slots: received.map(\.shortcutSlot), pageGrids: [layout],
                colorScheme: sourceBoard.colorScheme))
            destination.workspace.activityTerminal = payload.isPage ? nil : received.first?.id
            destination.lastShell = received.first?.id
            destination.openedWorkspace = true
            destination.position(at: point, size: window.frame.size)
            destination.select(.activity)
            destination.refresh()
            destination.show()
            if closesSource { window.close() }
        }
    }

    /// With a zone, the terminal lands on the `terminal` card as a drop there
    /// would: swapping in, or splitting the card at that edge.
    func moveItems(_ payload: WorkspaceDragPayload, to destination: WorkspaceWindowController, group: Int, page: Int? = nil, relativeTo terminal: Int? = nil, zone: ActivityDropZone? = nil) -> Bool {
        guard payload.sourceWindow == workspace.id, !payload.slots.isEmpty,
              Set(payload.slots).count == payload.slots.count,
              window.attachedSheet == nil, destination.window.attachedSheet == nil,
              let sourceBoard = workspace.activityBoards.boards.first(where: { $0.id == payload.sourceGroup }),
              payload.slots.allSatisfy(sourceBoard.slots.contains),
              let target = destination.workspace.activityBoards.boards.first(where: { $0.id == group }) else { return false }
        if let page {
            guard !payload.isPage, payload.slots.count == 1, (0..<target.pageCount).contains(page) else { return false }
        }
        if let terminal {
            guard !payload.isPage, payload.slots.count == 1, target.slots.contains(terminal) else { return false }
            if let zone, !destination.workspace.activityBoards.accepts(onto: terminal, zone: zone) { return false }
        }
        let moved = payload.slots.compactMap { slot in sessions.first { $0.shortcutSlot == slot } }
        guard moved.count == payload.slots.count else { return false }
        if self === destination {
            guard workspace.activityBoards.transfer(payload.slots, from: payload.sourceGroup, to: group, asPage: payload.isPage, on: page, relativeTo: terminal) else { return false }
            workspace.activityTerminal = payload.isPage ? nil : moved.first?.id
            lastShell = moved.first?.id
            select(.activity)
            saveWindow()
            return true
        }

        // Keep the live terminal view/client, assigning only window-local IDs and
        // available storage slots. Persistent session IDs and processes do not change.
        let movedIDs = Set(moved.map(\.id))
        window.makeFirstResponder(nil)
        sessions.removeAll { movedIDs.contains($0.id) }
        for slot in payload.slots { workspace.activityBoards.remove(slot) }
        if let focused = workspace.activityTerminal, movedIDs.contains(focused) { workspace.activityTerminal = nil }
        if let lastShell, movedIDs.contains(lastShell) { self.lastShell = sessions.first?.id }
        for session in moved { session.view.removeFromSuperview() }
        if case let .shell(id) = workspace.selected, movedIDs.contains(id) { select(.activity) }
        refresh()

        let received = destination.adopt(moved, server: terminalServer)
        if let zone, let terminal, let slot = received.first?.shortcutSlot {
            destination.workspace.activityBoards.drop(slot, onto: terminal, zone: zone)
        } else {
            destination.workspace.activityBoards.receive(received.map(\.shortcutSlot), in: group, asPage: payload.isPage, on: page, relativeTo: terminal)
        }
        destination.workspace.activityTerminal = payload.isPage ? nil : received.first?.id
        destination.lastShell = received.first?.id
        destination.select(.activity)
        destination.saveWindow()
        destination.show()
        return true
    }

    @objc func newPage(_ sender: Any?) {
        workspace.activityBoards.setAppPage(nil)
        select(.activity)
        createTerminalTab(selecting: false, startingPage: true)
    }

    @objc func newTab(_ sender: Any?) {
        // A terminal turns a group that shows a page into a terminal group.
        if workspace.showsGroupPage { workspace.activityBoards.setAppPage(nil); select(.activity) }
        createTerminalTab(selecting: workspace.selected != .activity)
    }

    private func createTerminalTab(selecting: Bool, directory: String? = nil, restoredSlot: Int? = nil, startingPage: Bool = false, persistentID: UUID? = nil, recreating: Bool = false) {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        window.contentView?.layoutSubtreeIfNeeded()
        let initialDirectory = directory ?? FileManager.default.homeDirectoryForCurrentUser.path
        let slot = TerminalSlots.assign(occupied: sessions.map(\.shortcutSlot), preferred: restoredSlot)
        let initialFrame: CGRect
        if workspace.selected == .activity, body.bounds.width > 0, body.bounds.height > 0 {
            // The size of its card once the page has made room for it.
            var board = workspace.activityBoards.current
            board.insert(slot, startingPage: startingPage)
            let shown = Array(board.visibleSlots)
            let index = shown.firstIndex(of: slot) ?? 0
            let viewport = CGSize(width: body.bounds.width, height: body.bounds.height + ActivityTileLayout.outerInset)
            let layout = ActivityTileLayout(viewport: viewport, grid: board.visibleGrid, count: shown.count)
            initialFrame = CGRect(origin: .zero, size: layout.terminalSize(at: index))
        } else {
            initialFrame = body.contentFrame(inset: WorkspaceContentView.terminalInset) ?? .zero
        }
        let terminal = ComposingProcessTerminalView(frame: initialFrame)
        terminal.font = terminalFont(size: 14)
        terminal.lineSpacing = 1.15
        terminal.nativeBackgroundColor = PromptSetup.background(forShell: shell)
        terminal.nativeForegroundColor = NSColor(white: 0.93, alpha: 1)
        serial += 1
        let session = Session(serial, terminal, "\(URL(fileURLWithPath: shell).lastPathComponent) · \(serial)", shortcutSlot: slot, persistentID: persistentID ?? UUID())
        session.directory = initialDirectory
        do {
            if terminalServer == nil { terminalServer = try PersistentTerminal() }
            let server = terminalServer!
            var environment = Terminal.getEnvironmentVariables() + ShellPluginStartup.environment
            if persistentID == nil || recreating {
                if URL(fileURLWithPath: shell).lastPathComponent == "zsh", let folder = PromptSetup.shellFolder {
                    try writeTheme()
                    let token = session.persistentID.uuidString
                    let fifo = themeDirectory.appendingPathComponent(token).path
                    guard mkfifo(fifo, 0o600) == 0 || errno == EEXIST else {
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                    }
                    environment += ["ZDOTDIR=" + folder.path, "BANANA_STARTUP_DIR=" + folder.path,
                        "BANANA_LIMITS_BASE=" + themeDirectory.appendingPathComponent("limits-" + token).path,
                        "BANANA_THEME_STATE=" + themeDirectory.appendingPathComponent("state").path, "BANANA_THEME_FIFO=" + fifo]
                }
                let env = Dictionary(environment.compactMap { entry -> (String, String)? in
                    guard let i = entry.firstIndex(of: "=") else { return nil }
                    return (String(entry[..<i]), String(entry[entry.index(after: i)...]))
                }, uniquingKeysWith: { _, new in new })
                var isDirectory: ObjCBool = false
                let valid = FileManager.default.fileExists(atPath: initialDirectory, isDirectory: &isDirectory) && isDirectory.boolValue
                let dimensions = terminal.terminalDimensions
                try server.create(id: session.persistentID, slot: slot, shell: shell,
                                  workingDirectory: valid ? initialDirectory : FileManager.default.homeDirectoryForCurrentUser.path,
                                  columns: dimensions.cols, rows: dimensions.rows, environment: env)
            }
            let insertion = restoredSlot == nil ? sessions.firstIndex(where: { $0.shortcutSlot > slot }) ?? sessions.count : sessions.count
            sessions.insert(session, at: insertion)
            workspace.activityBoards.insert(slot, startingPage: startingPage)
            if workspace.selected == .activity { workspace.activityTerminal = serial }
            terminal.processDelegate = self
            let persistentID = session.persistentID
            terminal.leaveScrollback = { server.leaveCopyMode(persistentID) }
            terminal.sentMessage = { [weak self] in self?.owner?.messageSent(to: persistentID) }
            terminal.contextActions = TerminalContextActions(
                showMenu: { ContextMenuPanel.open($0, for: $1, in: $2) },
                wantsMouse: { server.wantsMouse(persistentID) },
                directory: { [weak session] in session?.directory },
                clearScrollback: { server.clearScrollback(persistentID) },
                inCopyMode: { server.inCopyMode(persistentID) },
                diagnostics: { server.diagnostics(persistentID) })
            if selecting { select(.shell(serial)) }
            attach(session, to: server)
        } catch { showTerminalError(error); return }
        refresh()
        if !restoringWorkspace { owner?.requestTerminalStatus() }
    }

    private func attach(_ session: Session, to server: PersistentTerminal) {
        session.view.startProcess(executable: server.executable.path, args: server.attachment(session.persistentID),
                                  environment: Terminal.getEnvironmentVariables(), currentDirectory: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    func focusFromGaze(_ id: Int) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
        // A maximized terminal stays maximized. Looking at it only makes sure it has the keyboard.
        if case .shell(let current) = workspace.selected, current == id {
            window.makeFirstResponder(session.view)
            return
        }
        if workspace.selected == .activity, workspace.activityTerminal == id, window.firstResponder === session.view { return }
        focusTerminalInGrid(id)
    }

    func gazeTerminals() -> [GazeTerminal] {
        guard openedWorkspace, window.isVisible, !window.isMiniaturized, window.attachedSheet == nil,
              workspace.selected == .activity,
              workspace.activityBoards.current.followsGaze else { return [] }
        return sessions.compactMap { session in
            guard let rect = GazeViews.visibleScreenRect(of: session.view) else { return nil }
            return GazeTerminal(window: workspace.id, session: session.id, rect: rect)
        }
    }

    private func focusTerminalInGrid(_ id: Int) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        workspace.activityBoards.reveal(session.shortcutSlot)
        workspace.activityTerminal = id
        lastShell = id
        if workspace.selected != .activity { select(.activity) }
        // Existing tiles can focus immediately, including a repeated tab click.
        // A tile on another page takes focus when ActivityTerminal mounts it.
        if session.view.window === window { window.makeFirstResponder(session.view) }
        saveWindow()
    }

    /// `.activity` shows the current group: its terminals, or the page it was made for.
    private func select(_ requested: WorkspaceTab) {
        let tab = requested == .activity ? workspace.activityBoards.current.appPage?.tab ?? .activity : requested
        let view: NSView
        var terminal: LocalProcessTerminalView?
        workspace.titleDirectory = ""
        switch tab {
        case .settings: view = settings
        case .dashboard: view = dashboard
        case .keys: view = keys
        case .activity: view = activity
        case .themes: view = themes
        case .extensions: view = extensions
        case .shell(let id):
            guard let session = sessions.first(where: { $0.id == id }) else { return }
            workspace.activityBoards.reveal(session.shortcutSlot)
            lastShell = id
            maximized.attach(session.view)
            view = maximized
            terminal = session.view
            if session.hasReportedDirectory { workspace.titleDirectory = session.directory }
        }
        workspace.tabColor = terminal?.nativeBackgroundColor ?? workspace.tabColor
        window.backgroundColor = workspace.tabColor
        workspace.selected = tab
        if requested == .activity { refresh() }
        window.contentView?.layoutSubtreeIfNeeded()
        // The grid has a margin of its own; without the rise it would add to the title bar's.
        body.show(view, inset: 0, rise: tab == .activity || tab == .dashboard ? ActivityTileLayout.outerInset : 0)
        window.makeFirstResponder(terminal ?? view)
    }

    private func removeShell(_ id: Int, closingWindowWhenEmpty: Bool = true) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        do { try terminalServer?.kill(sessions[index].persistentID) }
        catch { showTerminalError(error); return }
        removeClosedShell(id, closingWindowWhenEmpty: closingWindowWhenEmpty)
    }

    private func removeClosedShell(_ id: Int, closingWindowWhenEmpty: Bool, refreshing: Bool = true) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let session = sessions.remove(at: index)
        workspace.activityBoards.remove(session.shortcutSlot)
        let wasActive = workspace.activityTerminal == id
        if wasActive { workspace.activityTerminal = nil }
        if wasActive && workspace.selected == .activity { window.makeFirstResponder(activity) }
        try? FileManager.default.removeItem(at: themeDirectory.appendingPathComponent(session.persistentID.uuidString))
        session.view.processDelegate = nil
        session.view.removeFromSuperview()
        session.view.terminate()
        if sessions.isEmpty {
            lastShell = nil
            if closingWindowWhenEmpty {
                window.close()
            } else if refreshing {
                if case .shell = workspace.selected { select(.activity) }
                refresh()
            }
            return
        }
        let neighbor = sessions[min(index, sessions.count - 1)].id
        if lastShell == id { lastShell = neighbor }
        guard refreshing else { return }
        if workspace.selected == .shell(id) {
            if let slot = workspace.activityBoards.current.visibleSlots.first,
               let next = sessions.first(where: { $0.shortcutSlot == slot }) { select(.shell(next.id)) }
            else { select(.activity) }
        }
        refresh()
    }

    @objc func closeTab(_ sender: Any?) {
        switch workspace.selected {
        case .shell(let id):
            removeShell(id)
        case .activity:
            let slots = workspace.activityBoards.current.visibleSlots
            if let id = workspace.activityTerminal,
               sessions.contains(where: { $0.id == id && slots.contains($0.shortcutSlot) }) {
                removeShell(id)
            } else if slots.count == 1, let slot = slots.first,
                      let session = sessions.first(where: { $0.shortcutSlot == slot }) {
                removeShell(session.id)
            }
        default:
            if workspace.showsGroupPage { closeGroup(workspace.activityBoards.selected) }
            // A page opened from the menu closes back to the group under it.
            else { select(.activity) }
        }
    }

    private func moveShell(_ sourceID: Int, to targetID: Int) {
        guard let source = sessions.first(where: { $0.id == sourceID }), let target = sessions.first(where: { $0.id == targetID }) else { return }
        workspace.activityBoards.reorder(source.shortcutSlot, to: target.shortcutSlot)
        if let focused = workspace.tabs.first(where: { $0.id == workspace.activityTerminal }), workspace.selected == .activity {
            workspace.activityBoards.reveal(focused.shortcutSlot)
        }
        saveWindow()
    }

    @objc func selectTab(_ sender: NSMenuItem) {
        selectShellTab(at: sender.tag)
    }

    private func selectShellTab(at index: Int) {
        guard window?.isKeyWindow == true, window.attachedSheet == nil,
              let id = workspace.terminal(at: index)?.id else { return }
        if workspace.selected == .activity { workspace.focusActivityTerminal.send(id) }
        else { select(.shell(id)) }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(selectTab(_:)) {
            return window?.isKeyWindow == true && workspace.terminal(at: menuItem.tag) != nil
        }
        return true
    }

    private func cycle(_ step: Int) {
        if case .shell = workspace.selected {
            let tabs: [WorkspaceTab] = workspace.activityBoards.current.slots.compactMap { slot in
                sessions.first { $0.shortcutSlot == slot }.map { .shell($0.id) }
            }
            if let i = tabs.firstIndex(of: workspace.selected) { select(tabs[(i + step + tabs.count) % tabs.count]) }
            return
        }
        if workspace.navigate(.group, to: .step(step)) { select(.activity) }
    }
    @objc func nextTab(_ sender: Any?) { cycle(1) }
    @objc func previousTab(_ sender: Any?) { cycle(-1) }
    // Closing a window by hand ends its terminals, so it is not restored on the
    // next launch. Quitting the app keeps every window and terminal for later.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window else { return false }
        guard openedWorkspace, !sessions.isEmpty else { return true }
        guard window.attachedSheet == nil else { return false }
        let alert = NSAlert()
        alert.messageText = "Close this window?"
        let count = sessions.count
        alert.informativeText = "\(count) terminal\(count == 1 ? "" : "s") in this window will be terminated, and the window won't reopen next time."
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.closeWindowAndTerminals()
        }
        return false
    }

    private func closeWindowAndTerminals() {
        guard openedWorkspace else { return }
        let closing = sessions
        do { try terminalServer?.kill(closing.map(\.persistentID)) }
        catch { showTerminalError(error); return }
        for session in closing {
            removeClosedShell(session.id, closingWindowWhenEmpty: false, refreshing: false)
        }
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        detachTerminals()
        owner?.workspaceDidClose(self)
    }
    fileprivate func refresh() {
        guard openedWorkspace else { return }
        let statuses = owner?.terminalStatuses ?? [:]
        let hostName = ProcessInfo.processInfo.hostName
        for session in sessions {
            if let pane = statuses[session.persistentID]?.pane, session.pane != pane {
                session.pane = pane
                session.directory = pane.directory
                session.hasReportedDirectory = true
                session.title = pane.title.isEmpty || pane.title == hostName ? pane.directory : pane.title
            }
            if let status = statuses[session.persistentID] { session.branch = status.branch }
        }
        let showsResources = TerminalReadouts.showsResources, showsGroupResources = TerminalReadouts.showsGroupResources
        let rows = sessions.map { session in
            let status = statuses[session.persistentID]
            return TabActivity(id: session.id, shortcutSlot: session.shortcutSlot, programIcon: status?.icon, name: session.title, status: status?.status ?? "Checking status",
                               directory: (session.hasReportedDirectory ? "" : "Started in: ") + (session.directory as NSString).abbreviatingWithTildeInPath,
                               busy: status?.busy ?? false, working: status?.working ?? false, limits: status?.limits ?? [],
                               resources: showsResources ? status?.resources : nil,
                               groupResources: showsGroupResources ? status?.resources : nil, branch: session.branch,
                               pid: session.pane?.pid)
        }
        if workspace.tabs != rows { workspace.tabs = rows }
        if case .shell(let id) = workspace.selected, let session = sessions.first(where: { $0.id == id }) {
            if workspace.titleDirectory != session.directory { workspace.titleDirectory = session.directory }
        }
        saveWindow()
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        guard let session = sessions.first(where: { $0.view === source }), let server = terminalServer else { return }
        do {
            guard try server.panes().contains(where: { $0.id == session.persistentID }) else {
                removeClosedShell(session.id, closingWindowWhenEmpty: true)
                return
            }
            // A detach only ends the display client. Reconnect the same shell,
            // with a cooldown so a client that immediately fails cannot loop.
            let now = ProcessInfo.processInfo.systemUptime
            if let lastReconnect = session.lastReconnect, now - lastReconnect < 3 {
                session.view.feed(text: "\r\n[Session is still running. Reopen bananaShell to reconnect.]\r\n")
                return
            }
            session.lastReconnect = now
            attach(session, to: server)
        } catch { showTerminalError(error) }
    }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard let directory, !directory.isEmpty, let session = sessions.first(where: { $0.view === source }) else { return }
        session.directory = URL(string: directory)?.path ?? directory
        session.hasReportedDirectory = true
        if workspace.selected == .shell(session.id) { workspace.titleDirectory = session.directory }
    }
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {
        // SwiftTerm already updated the PTY. Only theme changes should trigger a prompt refresh.
    }
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        if !title.isEmpty { sessions.first(where: { $0.view === source })?.title = title }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var windows: [WorkspaceWindowController] = []
    private var updatingWindows = false
    private var restored = false
    private var isTerminating = false
    private let completions = ClaudeCompletionNotch()
    private let notifications = AlertNotifications()
    private let notchTerminal = NotchTerminal()
    private var notchWindow: WorkspaceWindowController? {
        windows.first { $0.isOpen && $0.nsWindow === NSApp.mainWindow } ?? windows.last { $0.isOpen }
    }
    private var notificationTimer: Timer?
    private let commandRequests = CommandRequests()
    fileprivate private(set) var terminalServer: PersistentTerminal?
    fileprivate private(set) var terminalStatuses: [UUID: TerminalStatus] = [:]
    private var terminalPoller: TerminalStatusPoller<[UUID: TerminalStatus]>?
    private var lastSavedSnapshots: [WindowSnapshot]?
    private struct UnseenCount: Equatable {
        /// Every reply, for the group tabs.
        var replies = 0
        /// Replies that also showed an alert, for the Dock badge.
        var alerts = 0
    }
    /// Completed Claude responses per terminal that the user has not looked at yet.
    private var unseenCompletions: [UUID: UnseenCount] = [:] {
        didSet {
            guard unseenCompletions != oldValue else { return }
            let total = unseenCompletions.values.reduce(0) { $0 + $1.alerts }
            NSApp.dockTile.badgeLabel = total > 0 ? String(total) : nil
            // Recent macOS hides dock badges unless notification badges are allowed.
            UNUserNotificationCenter.current().setBadgeCount(total) { _ in }
            showUnseenAlerts()
        }
    }
    fileprivate let dashboard = DashboardModel()
    private var finished = FinishedTerminals()
    private var finishedFile: URL? { terminalServer?.directory.appendingPathComponent("finished.json") }

    private func changeFinished(_ change: (inout FinishedTerminals) -> Void) {
        let old = finished
        change(&finished)
        if finished != old, let finishedFile { finished.save(to: finishedFile) }
    }

    /// A terminal with a new message is at work again, so it leaves the Dashboard at once.
    fileprivate func messageSent(to terminal: UUID) {
        guard finished.all.contains(where: { $0.id == terminal }) else { return }
        dashboard.remove([terminal])
    }

    private func refreshDashboard() {
        guard restored, !updatingWindows else { return }
        let open = windows.filter(\.isOpen)
        let working = Set(terminalStatuses.filter(\.value.working).keys)
        // A terminal the user is typing in on the Dashboard stays until they leave it.
        let typing = Set(open.compactMap(\.dashboardTerminal))
        changeFinished { finished in
            finished.update(open: Set(terminalStatuses.keys).union(open.flatMap(\.terminalIDs)), working: working.subtracting(typing))
            if NSApp.isActive { for id in open.compactMap(\.visibleTerminal) { finished.see(id) } }
        }
        // A terminal without a window cannot be shown, so it waits until one holds it again.
        dashboard.show(finished.all.compactMap { terminal in open.lazy.compactMap { $0.dashboardCard(terminal) }.first },
                       working: working.count)
    }

    private func showUnseenAlerts() {
        let counts = unseenCompletions.mapValues(\.replies)
        for controller in windows { controller.showUnseenAlerts(counts) }
    }

    // Viewing a terminal reads its completions; closed terminals drop theirs.
    private func clearSeenCompletions() {
        guard !unseenCompletions.isEmpty, !updatingWindows else { return }
        let open = windows.filter(\.isOpen)
        let live = Set(open.flatMap(\.terminalIDs))
        var unseen = unseenCompletions.filter { live.contains($0.key) }
        if NSApp.isActive {
            for controller in open { if let id = controller.visibleTerminal { unseen[id] = nil } }
        }
        unseenCompletions = unseen
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        clearSeenCompletions()
        wireGaze()
        GazeFocus.shared.appBecameActive()
    }

    func applicationDidResignActive(_ notification: Notification) {
        GazeFocus.shared.appResignedActive()
    }

    private var activeWindow: WorkspaceWindowController? {
        windows.first { $0.isOpen && $0.nsWindow === NSApp.keyWindow } ??
        windows.first { $0.isOpen && $0.nsWindow === NSApp.mainWindow } ?? windows.last { $0.isOpen }
    }

    /// Reveals a terminal in whichever window holds it now.
    fileprivate func openTerminal(_ id: UUID) {
        for controller in windows where controller.isOpen {
            if controller.openTerminal(id) { break }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        wireGaze()
        ThemeStore.shared.changed = { [weak self] in self?.applyTheme() }
        WorkspaceItemDetach.open = { [weak self] payload, point in
            self?.windows.first { $0.isOpen && $0.workspaceID == payload.sourceWindow }?.detachItems(payload, at: point)
        }
        ThemeStore.shared.followAppearance()
        notifications.openTerminal = { [weak self] id in
            self?.openTerminal(id)
        }
        // A separate profile must not take over the real app's notifications.
        if PersistentTerminal.profile == nil {
            notifications.start()
            DispatchQueue.global(qos: .utility).async { RetiredAutomations().remove() }
        }
        notchTerminal.groups = { [weak self] in self?.notchWindow?.notchGroups ?? [] }
        notchTerminal.preferredTerminal = { [weak self] in self?.notchWindow?.lastTerminal }
        notchTerminal.server = { [weak self] in self?.terminalServer }
        notchTerminal.createTerminal = { [weak self] group, near in
            self?.notchWindow?.createNotchTerminal(inGroup: group, near: near)
        }
        notchTerminal.registerHotKey()
        notificationTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // Save layout changes even if a slow metadata read is still in flight.
                if let self, !self.updatingWindows {
                    for controller in self.windows where controller.isOpen { controller.saveWindow() }
                }
                self?.requestTerminalStatus()
                if let self, let directory = self.terminalServer?.directory {
                    let panes = self.terminalStatuses.mapValues(\.pane.pid)
                    for event in ClaudeCompletion.drain(directory.appendingPathComponent("completions"), resolve: { source, session in
                        source == .grok ? GrokCompletions.pane(session: session, panes: panes) : nil
                    }) {
                        for controller in self.windows where controller.isOpen {
                            guard controller.notifyClaudeCompletion(event, using: self.completions, notifications: self.notifications) else { continue }
                            let watched = NSApp.isActive && controller.visibleTerminal == event.pane
                            self.changeFinished { $0.finish(event, seen: watched) }
                            // A response finished in the terminal being watched needs no badge.
                            if !watched {
                                var count = self.unseenCompletions[event.pane] ?? UnseenCount()
                                count.replies += 1
                                if !event.quiet { count.alerts += 1 }
                                self.unseenCompletions[event.pane] = count
                            }
                            break
                        }
                    }
                }
                self?.clearSeenCompletions()
                // Terminals may have moved to another window since the counts changed.
                self?.showUnseenAlerts()
                self?.refreshDashboard()
            }
        }
        notificationTimer?.tolerance = 0.2
        restoreWindows()
        if let finishedFile { finished = .load(from: finishedFile) }
        dashboard.open = { [weak self] in self?.openTerminal($0) }
        dashboard.remove = { [weak self] ids in
            self?.changeFinished { $0.remove(ids) }
            self?.refreshDashboard()
        }
        refreshDashboard()
        commandRequests.window = { [weak self] terminal in
            guard let self else { return nil }
            let owner = terminal.flatMap { id in self.windows.first { $0.isOpen && $0.owns(id) } }
            return (owner ?? self.ensureWorkspace()).nsWindow
        }
        commandRequests.start()
        AppUpdates.shared.start()
        #if DEBUG
        if CommandLine.arguments.contains("--show-notch-terminal") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.notchTerminal.toggle() }
        }
        #endif
    }

    private func makeWindow() -> WorkspaceWindowController {
        let controller = WorkspaceWindowController(owner: self)
        windows.append(controller)
        return controller
    }

    private func restoreWindows() {
        guard !restored else { return }
        let live: [PersistentTerminal.Pane]
        let serverLost: Bool
        do {
            let server = try PersistentTerminal()
            serverLost = try !server.isRunning()
            live = try server.panes()
            terminalServer = server
            let directory = server.directory
            if let scripts = PromptSetup.shellFolder {
                GrokCompletions.install(scripts: scripts, completions: directory.appendingPathComponent("completions"),
                                        profile: PersistentTerminal.profileSuffix)
            }
            terminalStatuses = TerminalStatus.capture(live, directory: directory, server: server)
            terminalPoller = TerminalStatusPoller(read: {
                TerminalStatus.capture(try server.panes(), directory: directory, server: server)
            }, completion: { [weak self] result in
                guard let self else { return }
                if case .success(let statuses) = result { self.terminalStatuses = statuses }
                guard !self.updatingWindows else { return }
                for controller in self.windows where controller.isOpen { controller.refresh() }
            })
        }
        catch {
            let alert = NSAlert()
            alert.messageText = "Could not connect to persistent terminals"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return
        }
        restored = true
        updatingWindows = true
        defer { updatingWindows = false; saveWindows(); requestTerminalStatus() }
        let prefs = UserDefaults.standard
        let decoder = JSONDecoder()
        let snapshots: [WindowSnapshot]
        if let data = prefs.data(forKey: "persistentWindowSnapshots"),
           let saved = try? decoder.decode([WindowSnapshot].self, from: data) {
            snapshots = saved
        } else if let data = prefs.data(forKey: "persistentWindowSnapshot") ??
            (prefs.bool(forKey: "restoreLastWindow") ? prefs.data(forKey: "lastWindowSnapshot") : nil),
                  let saved = try? decoder.decode(WindowSnapshot.self, from: data) {
            snapshots = [saved]
        } else { snapshots = [] }
        if snapshots.isEmpty {
            let controller = makeWindow()
            controller.openWorkspace(snapshot: nil, live: live)
            controller.show()
            return
        }
        let knownIDs = Set(snapshots.flatMap { $0.persistentIDs ?? [] })
        var remaining = live
        for (index, snapshot) in snapshots.enumerated() {
            let ids = Set(snapshot.persistentIDs ?? [])
            // Recover unassigned sessions once, without stealing another window's terminals.
            let panes = remaining.filter { ids.contains($0.id) || (index == 0 && !knownIDs.contains($0.id)) }
            let assigned = Set(panes.map(\.id))
            remaining.removeAll { assigned.contains($0.id) }
            let controller = makeWindow()
            controller.openWorkspace(snapshot: snapshot, live: panes, serverLost: serverLost)
            controller.show()
        }
    }

    fileprivate func saveWindows() {
        guard restored, !updatingWindows else { return }
        let snapshots = windows.compactMap(\.savedSnapshot)
        guard lastSavedSnapshots != snapshots else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        if let data = try? encoder.encode(snapshots) {
            if data != UserDefaults.standard.data(forKey: "persistentWindowSnapshots") {
                UserDefaults.standard.set(data, forKey: "persistentWindowSnapshots")
            }
            lastSavedSnapshots = snapshots
        }
    }

    fileprivate func requestTerminalStatus() {
        guard restored, !updatingWindows, windows.contains(where: \.isOpen) else { return }
        terminalPoller?.request()
    }

    private func wireGaze() {
        GazeFocus.shared.terminals = { [weak self] point in self?.gazeTerminals(at: point) ?? [] }
        GazeFocus.shared.focus = { [weak self] target in
            self?.windows.first { $0.isOpen && $0.workspaceID == target.window }?.focusFromGaze(target.session)
        }
    }

    /// Terminals in the frontmost bananaShell window under the estimated look.
    /// A window behind another one is not a target, and neither is the notch.
    private func gazeTerminals(at point: CGPoint) -> [GazeTerminal] {
        var number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        let marker = GazeFocus.shared.markerWindowNumber
        if number != 0, number == marker {
            number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: marker)
        }
        if number != 0, let controller = windows.first(where: { $0.isOpen && $0.nsWindow.windowNumber == number }) {
            return controller.gazeTerminals()
        }
        // Just outside the key window, such as over the Dock beside it, the look still means that window.
        guard let controller = windows.first(where: { $0.isOpen && $0.nsWindow.isKeyWindow }),
              controller.nsWindow.frame.insetBy(dx: -GazePicker.reach, dy: -GazePicker.reach).contains(point) else { return [] }
        return controller.gazeTerminals()
    }

    private func ensureWorkspace() -> WorkspaceWindowController {
        if !restored { restoreWindows() }
        if let activeWindow { return activeWindow }
        let controller = makeWindow()
        controller.openWorkspace(snapshot: nil, live: [])
        controller.show()
        return controller
    }

    @objc func newWindow(_ sender: Any?) {
        if !restored { restoreWindows(); return }
        let source = activeWindow?.nsWindow
        let controller = makeWindow()
        controller.openWorkspace(snapshot: nil, live: [])
        if let source {
            let origin = NSPoint(x: source.frame.minX + 24, y: source.frame.maxY - 24)
            controller.nsWindow.cascadeTopLeft(from: origin)
        }
        controller.show()
    }

    fileprivate func moveGroup(_ transfer: (WorkspaceWindowController) -> Void) {
        updatingWindows = true
        let destination = makeWindow()
        transfer(destination)
        updatingWindows = false
        saveWindows()
    }

    fileprivate func moveGroup(_ payload: WorkspaceGroupDragPayload, to destination: WorkspaceWindowController) -> Bool {
        guard let source = windows.first(where: { $0.isOpen && $0.workspaceID == payload.sourceWindow }) else { return false }
        updatingWindows = true
        defer { updatingWindows = false; saveWindows() }
        return source.moveGroup(payload, to: destination)
    }

    fileprivate func moveItems(_ payload: WorkspaceDragPayload, to destination: WorkspaceWindowController, group: Int, page: Int? = nil, relativeTo terminal: Int? = nil, zone: ActivityDropZone? = nil) -> Bool {
        guard let source = windows.first(where: { $0.isOpen && $0.workspaceID == payload.sourceWindow }) else { return false }
        updatingWindows = true
        defer { updatingWindows = false; saveWindows() }
        return source.moveItems(payload, to: destination, group: group, page: page, relativeTo: terminal, zone: zone)
    }

    fileprivate func workspaceDidClose(_ controller: WorkspaceWindowController) {
        guard !isTerminating else { return }
        windows.removeAll { $0 === controller }
        saveWindows()
    }

    fileprivate func applyTheme() {
        for controller in windows where controller.isOpen { controller.applyTheme() }
    }

    @objc func showPromptSettings(_ sender: Any?) { ensureWorkspace().showPromptSettings(sender) }

    @objc func showThemeMarketplace(_ sender: Any?) { openPage(.themes) }
    @objc func showExtensionMarketplace(_ sender: Any?) { openPage(.extensions) }
    @objc func showKeys(_ sender: Any?) { openPage(.keys) }
    @objc func showDashboard(_ sender: Any?) { openPage(.dashboard) }

    /// The Dashboard, Keys and the marketplaces are pages of the active window.
    private func openPage(_ page: AppPage) {
        (activeWindow ?? ensureWorkspace()).showPage(page)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// `.bananatheme` files and `bananashell://theme?id=…` or `?url=https://…` links.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL {
                do { ThemeStore.shared.pending = try ThemeStore.importTheme(from: url); openPage(.themes) }
                catch { presentThemeError(error) }
            } else if url.scheme?.lowercased() == "bananashell", url.host?.lowercased() == "theme" {
                Task { @MainActor in
                    do { ThemeStore.shared.pending = try await ThemeStore.shared.resolve(link: url); openPage(.themes) }
                    catch { presentThemeError(error) }
                }
            }
        }
    }

    private func presentThemeError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "The theme could not be opened."
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    @objc func toggleNotchTerminal(_ sender: Any?) { notchTerminal.toggle() }
    @objc func toggleVerticalTabs(_ sender: Any?) { VerticalTabs.toggle() }
    @objc func newGroup(_ sender: Any?) { ensureWorkspace().newGroup(sender) }
    @objc func newPage(_ sender: Any?) { ensureWorkspace().newPage(sender) }
    @objc func newTab(_ sender: Any?) { ensureWorkspace().newTab(sender) }
    @objc func closeTab(_ sender: Any?) { activeWindow?.closeTab(sender) }
    @objc func nextTab(_ sender: Any?) { activeWindow?.nextTab(sender) }
    @objc func previousTab(_ sender: Any?) { activeWindow?.previousTab(sender) }
    @objc func selectTab(_ sender: NSMenuItem) { activeWindow?.selectTab(sender) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(newWindow(_:)) || menuItem.action == #selector(showPromptSettings(_:))
            || menuItem.action == #selector(showKeys(_:)) || menuItem.action == #selector(showThemeMarketplace(_:))
            || menuItem.action == #selector(showExtensionMarketplace(_:)) || menuItem.action == #selector(showDashboard(_:)) { return true }
        if menuItem.action == #selector(toggleVerticalTabs(_:)) {
            menuItem.state = UserDefaults.standard.verticalTabs ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleNotchTerminal(_:)) { return terminalServer != nil }
        return activeWindow?.validateMenuItem(menuItem) ?? false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows && sender.isActive { ensureWorkspace().show() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        isTerminating = true
        GazeFocus.shared.stop()
        terminalPoller?.invalidate()
        completions.stop()
        commandRequests.stop()
        for controller in windows {
            controller.saveWindow()
            controller.detachTerminals()
        }
        notificationTimer?.invalidate()
        saveWindows()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !windows.contains(where: \.isOpen)
    }
}

// After every top-level global above is initialized (fonts, colors).
BananaMenuTheme.useBananaShell()
#if DEBUG
MainActor.assumeIsolated { DebugSnapshots.renderIfRequested() }
#endif

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    MainMenu.install(in: app, target: delegate)
    ContextMenuClicks.install()
    app.run()
}
