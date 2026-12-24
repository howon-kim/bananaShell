import AppKit
import BananaUI
import Carbon.HIToolbox
import SwiftUI

extension BananaMenuTheme {
    /// Call before the first window: the shared menus take this app's type and surface.
    static func useBananaShell() {
        current = BananaMenuTheme(
            font: { size, weight in .bananaRole(weight == .semibold ? .badge : weight == .medium ? .caption : .secondary, size: size) },
            card: { $0 == .dark ? Color(nsColor: shellSurface) : defaultLightCard }
        )
    }
}

extension View {
    /// The Banana apps' right-click menu. The sections are built when it opens.
    func shellContextMenu(_ sections: @escaping () -> [BananaMenuSection]) -> some View {
        overlay { ContextMenuArea(sections: sections).accessibilityHidden(true) }
            .accessibilityAction(named: Text(BananaMenuTheme.current.moreLabel)) {
                guard let window = NSApp.keyWindow else { return }
                ContextMenuPanel.open(sections(), at: NSPoint(x: window.frame.midX, y: window.frame.midY), over: window)
            }
    }
}

extension BananaMenuPage {
    struct Line {
        let title: String
        var symbol: String? = nil
        var dot: Color? = nil
        var isSelected = false
        let action: () -> Void
    }

    /// A list that scrolls when it is long, with an optional line kept below it.
    static func lines(title: String, _ lines: [Line], footer: Line? = nil) -> BananaMenuPage {
        let row = BananaMenuMetrics.rowHeight
        let list = min(CGFloat(lines.count) * row, row * 9)
        let extra = footer == nil ? 0 : BananaMenuMetrics.dividerHeight + row
        // 36: the title line and the gap under it.
        return BananaMenuPage(title: title, height: list + extra + 36) { accent, close in
            func button(_ line: Line) -> some View {
                BananaMenuRowButton(title: line.title, symbol: line.symbol, dot: line.dot,
                                    isSelected: line.isSelected, accent: accent) { close(); line.action() }
            }
            return AnyView(VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) { ForEach(lines.indices, id: \.self) { button(lines[$0]) } }
                }.frame(height: list)
                if let footer { BananaMenuDivider(); button(footer) }
            })
        }
    }
}

/// Takes only right-clicks and Control-clicks; everything else reaches the view below.
private struct ContextMenuArea: NSViewRepresentable {
    let sections: () -> [BananaMenuSection]

    final class Area: NSView {
        var sections: () -> [BananaMenuSection] = { [] }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, Self.opensMenu(event) else { return nil }
            return super.hitTest(point)
        }
        private static func opensMenu(_ event: NSEvent) -> Bool {
            event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func rightMouseDown(with event: NSEvent) { open(event) }
        override func mouseDown(with event: NSEvent) { open(event) }

        private func open(_ event: NSEvent) {
            guard let window else { return }
            ContextMenuPanel.open(sections(), at: window.convertPoint(toScreen: event.locationInWindow), over: window)
        }
    }

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.sections = sections }
}

/// Shows a menu in a panel of its own. The app's windows are made of several hosting
/// views, and the package's in-window menu would be cut off by the short tab rows.
/// Like a system menu, nothing behind it scrolls, highlights or takes the closing click.
@MainActor final class ContextMenuPanel: NSPanel {
    private(set) static var current: ContextMenuPanel?
    /// Room around the menu for its shadow.
    private static let margin: CGFloat = 24
    private weak var previousKey: NSWindow?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    static func open(_ sections: [BananaMenuSection], at point: NSPoint, over parent: NSWindow) {
        current?.dismiss()
        guard sections.contains(where: { !$0.isEmpty }),
              let area = (NSScreen.screens.first { $0.frame.contains(point) } ?? parent.screen ?? NSScreen.main)?.visibleFrame
        else { return }
        let size = CGSize(width: BananaMenuMetrics.width, height: BananaMenuSection.maximumHeight(for: sections))
        let placement = BananaMenuPlacement.resolve(clickPoint: CGPoint(x: point.x - area.minX, y: area.maxY - point.y),
                                                    menuSize: size, containerSize: area.size)
        let x = area.minX + placement.leadingPadding
        let y = placement.opensUp ? area.minY + placement.verticalPadding : area.maxY - placement.verticalPadding - size.height
        let panel = ContextMenuPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height).insetBy(dx: -margin, dy: -margin),
                                     styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The menu draws its own shadow or glass edge.
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.appearance = parent.effectiveAppearance
        panel.animationBehavior = .none
        panel.contentView = MenuHost(rootView: ThemedRoot(content: ContextMenuContent(
            sections: sections, placement: placement, close: { [weak panel] in panel?.dismiss() })
            .padding(margin)))
        panel.previousKey = NSApp.keyWindow
        parent.addChildWindow(panel, ordered: .above)
        panel.level = max(parent.level, .popUpMenu)
        current = panel
        panel.makeKeyAndOrderFront(nil)
        panel.watch()
    }

    private func watch() {
        // The release of the Control-click that opened the menu belongs to the menu.
        if NSEvent.pressedMouseButtons & 1 != 0 { Self.swallowMouseUp() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved, .mouseEntered, .keyDown
        ]) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.filter(event) } ? nil : event
        }
        observers = [NSWindow.didResignKeyNotification, NSApplication.didResignActiveNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: name == NSWindow.didResignKeyNotification ? self : nil,
                                                   queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            }
        }
    }

    /// True for events the menu takes for itself.
    private func filter(_ event: NSEvent) -> Bool {
        switch event.type {
        case .keyDown:
            // Tab, Space and Return work the menu's buttons; typing never reaches a terminal behind it.
            if event.keyCode == UInt16(kVK_Escape) { dismiss(); return true }
            return ![kVK_Tab, kVK_Space, kVK_Return].map(UInt16.init).contains(event.keyCode)
        case .leftMouseDown, .otherMouseDown, .rightMouseDown:
            guard event.window !== self else { return false }
            dismiss()
            // A right-click may open the menu of what it lands on.
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control) { return false }
            if event.type == .leftMouseDown { Self.swallowMouseUp() }
            return true
        default:
            return event.window !== self
        }
    }

    private static func swallowMouseUp() {
        var monitor: Any?
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .leftMouseDragged, .leftMouseDown]) { event in
            if event.type == .leftMouseDragged { return nil }
            if let monitor { NSEvent.removeMonitor(monitor) }
            return event.type == .leftMouseUp ? nil : event
        }
    }

    func dismiss() {
        guard Self.current === self else { return }
        Self.current = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        ignoresMouseEvents = true
        // Before the chosen action runs, so what it opens attaches to the right window.
        if isKeyWindow { (previousKey ?? parent)?.makeKey() }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
            animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                self.parent?.removeChildWindow(self)
                self.orderOut(nil)
            }
        })
    }

    private final class MenuHost<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

private struct ContextMenuContent: View {
    let sections: [BananaMenuSection]
    let placement: BananaMenuPlacement
    let close: () -> Void
    @State private var shown = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let card = BananaMenuTheme.current.card(colorScheme)
        BananaContextMenu(accent: .accentColor, card: card) {
            BananaMenuSections(sections: sections, accent: .accentColor, card: card, close: close)
        }
        .scaleEffect(shown || reduceMotion ? 1 : 0.95, anchor: placement.scaleAnchor)
        .opacity(shown ? 1 : 0)
        // A page shorter than the panel keeps the corner that was clicked.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: placement.alignment)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.86)) { shown = true }
        }
    }
}

extension ContextMenuPanel {
    /// The terminal's own menu; its items come without BananaUI so its checks compile alone.
    static func open(_ groups: [[TerminalMenuItem]], for event: NSEvent, in view: NSView) {
        guard let window = view.window else { return }
        open(groups.map { group in
            .actions(group.map { BananaMenuAction(title: $0.title, symbol: $0.symbol, enabled: $0.enabled, action: $0.action) })
        }, at: window.convertPoint(toScreen: event.locationInWindow), over: window)
    }
}
