import AppKit
import BananaUI
import Carbon.HIToolbox
import SwiftUI

extension BananaMenuTheme {
    /// Call before the first window: the shared menus and notch island take this app's type and surface.
    static func useBananaShell() {
        current = BananaMenuTheme(
            font: { size, weight in .bananaRole(weight == .semibold ? .badge : weight == .medium ? .caption : .secondary, size: size) },
            card: { $0 == .dark ? Color(nsColor: shellSurface) : defaultLightCard }
        )
        BananaIslandTheme.current = BananaIslandTheme(font: { size, weight in
            BananaTypeface.font(size: size, weight: weight == .bold ? .bold : weight == .semibold ? .semibold : .medium)
        })
    }
}

extension View {
    /// The Banana apps' right-click menu. The sections are built when it opens.
    /// `list` goes above them.
    func shellContextMenu(list: @escaping () -> ShellMenuTopList? = { nil }, _ sections: @escaping () -> [BananaMenuSection]) -> some View {
        overlay { ContextMenuArea(list: list, sections: sections).accessibilityHidden(true) }
            .accessibilityAction(named: Text(BananaMenuTheme.current.moreLabel)) {
                guard let window = NSApp.keyWindow else { return }
                ContextMenuPanel.open(sections(), under: list(), at: NSPoint(x: window.frame.midX, y: window.frame.midY), over: window)
            }
    }
}

/// One line of a list to choose from.
struct ShellMenuLine {
    let title: String
    /// A bundled program logo, shown in place of the symbol.
    var logo: String? = nil
    var symbol: String? = nil
    var dot: Color? = nil
    /// Shown at the end of the line.
    var value: String? = nil
    var isSelected = false
    var enabled = true
    let action: () -> Void
}

/// A header and a list that a right-click menu shows above its own sections.
struct ShellMenuTopList {
    let header: BananaMenuHeader
    let lines: [ShellMenuLine]

    fileprivate var height: CGFloat {
        BananaMenuSection.maximumHeight(for: [.header(header)]) - BananaMenuMetrics.inset * 2
            + ShellMenuList.height(lines, footer: nil) + BananaMenuMetrics.dividerHeight * 2
    }
}

/// A list that scrolls when it is long, with an optional line kept below it.
private struct ShellMenuList: View {
    let lines: [ShellMenuLine]
    var footer: ShellMenuLine? = nil
    let close: () -> Void

    private static func listHeight(_ count: Int) -> CGFloat { min(CGFloat(count), 9) * BananaMenuMetrics.rowHeight }
    static func height(_ lines: [ShellMenuLine], footer: ShellMenuLine?) -> CGFloat {
        listHeight(lines.count) + (footer == nil ? 0 : BananaMenuMetrics.dividerHeight + BananaMenuMetrics.rowHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) { ForEach(lines.indices, id: \.self) { button(lines[$0]).id($0) } }
                        .padding(.horizontal, BananaMenuMetrics.inset)
                }
                .onAppear { if let chosen = lines.firstIndex(where: \.isSelected) { proxy.scrollTo(chosen) } }
            }
            .frame(height: Self.listHeight(lines.count))
            // Its lines take clicks up to the menu's edges.
            .padding(.horizontal, -BananaMenuMetrics.inset)
            if let footer { BananaMenuDivider(); button(footer) }
        }
    }

    private func button(_ line: ShellMenuLine) -> some View {
        let logo = line.logo.flatMap { ProgramLogos.image(named: $0) == nil ? nil : $0 }
        // Values line up at the end, so the chosen line has its checkmark in place of its icon.
        let checksInFront = line.isSelected && line.value != nil && logo == nil
        return BananaMenuRowButton(title: line.value == nil ? line.title : "", symbol: checksInFront ? "checkmark" : logo == nil ? line.symbol : nil,
                                   dot: logo == nil ? line.dot : .clear, isSelected: line.isSelected && !checksInFront, accent: .accentColor) {
            close()
            line.action()
        }
        .overlay {
            // Drawn here so that a long title gives way to the value, and keeps its end.
            if let value = line.value {
                HStack(spacing: 9) {
                    Text(verbatim: line.title).font(BananaMenuTheme.current.font(12.5, line.isSelected ? .semibold : .medium))
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(verbatim: value).font(BananaMenuTheme.current.font(11.5, .regular)).foregroundStyle(.secondary).fixedSize()
                }
                .lineLimit(1)
                // After the row's inset, its icon column and their gap.
                .padding(.leading, 35).padding(.trailing, line.isSelected && !checksInFront ? 28 : 8)
                .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.title).accessibilityValue(line.value ?? "")
        .accessibilityAddTraits(line.isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { close(); line.action() }
        .disabled(!line.enabled)
        .opacity(line.enabled ? 1 : 0.42)
        .overlay(alignment: .leading) {
            // Over the row's 18 pt icon column, which the clear dot keeps open.
            if let logo {
                ProgramLogo(name: logo, size: 14).foregroundStyle(Color.accentColor)
                    .frame(width: 18).padding(.leading, 8).allowsHitTesting(false)
            }
        }
    }
}

extension BananaMenuPage {
    static func lines(title: String, _ lines: [ShellMenuLine], footer: ShellMenuLine? = nil) -> BananaMenuPage {
        // 36: the title line and the gap under it.
        BananaMenuPage(title: title, height: ShellMenuList.height(lines, footer: footer) + 36) { _, close in
            AnyView(ShellMenuList(lines: lines, footer: footer, close: close))
        }
    }
}

/// A button that opens a menu under itself.
struct ShellMenuButton<Label: View>: View {
    let sections: () -> [BananaMenuSection]
    @ViewBuilder let label: () -> Label
    @State private var anchor = MenuAnchor()

    var body: some View {
        Button { if let view = anchor.view { ContextMenuPanel.open(sections(), below: view) } } label: { label() }
            .background(MenuAnchorView(anchor: anchor))
    }
}

/// Shows the current choice; its menu lists the others.
struct ShellMenuPicker<Value: Hashable>: View {
    let title: String
    var showsTitle = true
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    @State private var anchor = MenuAnchor()
    @Environment(\.isEnabled) private var isEnabled

    private var current: String { options.first { $0.value == selection }?.title ?? "None" }

    var body: some View {
        HStack(spacing: 6) {
            if showsTitle { Text(title).bananaTypography(.caption).foregroundStyle(.secondary) }
            Button {
                guard let view = anchor.view else { return }
                ContextMenuPanel.open(options.map { option in
                    ShellMenuLine(title: option.title, isSelected: option.value == selection) { selection = option.value }
                }, below: view)
            } label: {
                HStack(spacing: 6) {
                    Text(current).bananaTypography(.caption).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 9).frame(height: 24)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: SurfaceRadius.control))
            }
            .buttonStyle(HoverButtonStyle())
            .background(MenuAnchorView(anchor: anchor))
            .accessibilityLabel(title).accessibilityValue(current)
        }
        .opacity(isEnabled ? 1 : 0.42)
    }
}

final class MenuAnchor { weak var view: NSView? }

struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor
    func makeNSView(context: Context) -> NSView { let view = NSView(); anchor.view = view; return view }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

/// Marks where a menu opens. Only `ContextMenuClicks` can find it, so everything else reaches the view below.
private struct ContextMenuArea: NSViewRepresentable {
    let list: () -> ShellMenuTopList?
    let sections: () -> [BananaMenuSection]

    final class Area: NSView {
        var list: () -> ShellMenuTopList? = { nil }
        var sections: () -> [BananaMenuSection] = { [] }
        override func hitTest(_ point: NSPoint) -> NSView? { ContextMenuClicks.probing ? super.hitTest(point) : nil }
    }

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.list = list; view.sections = sections }
}

/// Finds what a right-click or Control-click landed on before AppKit does: the toolbar holds
/// the group tabs and would show its own menu over them, and text fields would show the system's.
@MainActor enum ContextMenuClicks {
    fileprivate static var probing = false
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            MainActor.assumeIsolated { take(event) } ? nil : event
        }
    }

    private static func take(_ event: NSEvent) -> Bool {
        guard event.type == .rightMouseDown || event.modifierFlags.contains(.control),
              let window = event.window, !(window is ContextMenuPanel), !(window is NSSavePanel), window.attachedSheet == nil,
              let frame = window.contentView?.superview else { return false }
        // The window's own hit test, so nothing opens for a view that is covered.
        probing = true
        let hit = frame.hitTest(frame.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
        probing = false
        let point = window.convertPoint(toScreen: event.locationInWindow)
        if let area = hit as? ContextMenuArea.Area {
            ContextMenuPanel.open(area.sections(), under: area.list(), at: point, over: window)
            return true
        }
        if let hit, let text = textView(for: hit, in: window) {
            ContextMenuPanel.open(textMenu(text), at: point, over: window)
            return true
        }
        // SwiftUI's selectable text is a view of its own that only takes the standard actions.
        if let hit, String(describing: type(of: hit)).contains("TextInteraction"), hit.responds(to: #selector(NSText.copy(_:))) {
            window.makeFirstResponder(hit)
            let copy = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "")
            let selected = (hit as? NSUserInterfaceValidations)?.validateUserInterfaceItem(copy)
                ?? (hit as? NSMenuItemValidation)?.validateMenuItem(copy) ?? true
            var actions = [BananaMenuAction(title: "Copy", symbol: "doc.on.doc", enabled: selected) { hit.perform(#selector(NSText.copy(_:)), with: nil) }]
            if hit.responds(to: #selector(NSText.selectAll(_:))) {
                actions.append(.init(title: "Select All", symbol: "selection.pin.in.out") { hit.perform(#selector(NSText.selectAll(_:)), with: nil) })
            }
            ContextMenuPanel.open([.actions(actions)], at: point, over: window)
            return true
        }
        // Between the tabs, the toolbar would offer Icon Only and Icon and Text.
        if window.toolbar != nil, let hit, let content = window.contentView, !hit.isDescendant(of: content) {
            ContextMenuPanel.current?.dismiss()
            return true
        }
        return false
    }

    private static func textView(for view: NSView, in window: NSWindow) -> NSTextView? {
        // A terminal shows Korean and Japanese being typed in a text view of its own.
        if sequence(first: view, next: \.superview).contains(where: { $0 is ComposingProcessTerminalView }) { return nil }
        if let text = view as? NSTextView { return text }
        guard let field = view as? NSTextField, field.isEnabled, field.isEditable || field.isSelectable else { return nil }
        if field.currentEditor() == nil { window.makeFirstResponder(field) }
        return field.currentEditor() as? NSTextView
    }

    private static func textMenu(_ text: NSTextView) -> [BananaMenuSection] {
        let secret = text.delegate is NSSecureTextField
        let selected = text.selectedRange().length > 0
        var actions: [BananaMenuAction] = []
        if text.isEditable {
            actions.append(.init(title: "Cut", symbol: "scissors", enabled: selected && !secret) { text.cut(nil) })
        }
        actions.append(.init(title: "Copy", symbol: "doc.on.doc", enabled: selected && !secret) { text.copy(nil) })
        if text.isEditable {
            actions.append(.init(title: "Paste", symbol: "doc.on.clipboard",
                                 enabled: NSPasteboard.general.string(forType: .string)?.isEmpty == false) { text.pasteAsPlainText(nil) })
        }
        return [.actions(actions), .actions([.init(title: "Select All", symbol: "selection.pin.in.out", enabled: !text.string.isEmpty) { text.selectAll(nil) }])]
    }
}

/// Shows a menu in a panel of its own. The app's windows are made of several hosting
/// views, and the package's in-window menu would be cut off by the short tab rows.
/// Like a system menu, nothing behind it scrolls, highlights or takes the closing click.
@MainActor final class ContextMenuPanel: NSPanel {
    private(set) static var current: ContextMenuPanel?
    /// False in debug renders, which must not take the keyboard or see clicks meant for other apps.
    static var takesKeyboard = true
    /// Room around the menu for its shadow.
    private static let margin: CGFloat = 24
    private weak var previousKey: NSWindow?
    private var monitor: Any?
    private var outsideMonitor: Any?
    private var observers: [NSObjectProtocol] = []

    override var canBecomeKey: Bool { Self.takesKeyboard }
    override var canBecomeMain: Bool { false }

    static func open(_ sections: [BananaMenuSection], under list: ShellMenuTopList? = nil, at point: NSPoint, over parent: NSWindow) {
        guard sections.contains(where: { !$0.isEmpty }) else { current?.dismiss(); return }
        let top = list?.height ?? 0
        // The list is above the sections but not above the pages they open, which cover the whole menu.
        let closed = sections.map { section -> BananaMenuSection in
            guard case .rows(let rows) = section else { return section }
            return .rows(rows.map { .init(title: $0.title, symbol: $0.symbol, command: .perform {}) })
        }
        let height = max(top + BananaMenuSection.maximumHeight(for: closed), BananaMenuSection.maximumHeight(for: sections))
        open(width: list == nil ? BananaMenuMetrics.width : 300, height: height,
             unfolded: top + BananaMenuSection.unfoldedHeight(for: sections), at: point, over: parent) { card, close in
            AnyView(VStack(spacing: 0) {
                if let list {
                    BananaMenuSections(sections: [.header(list.header)], accent: .accentColor, card: card, close: close)
                    BananaMenuDivider()
                    ShellMenuList(lines: list.lines, close: close)
                    BananaMenuDivider()
                }
                BananaMenuSections(sections: sections, accent: .accentColor, card: card, close: close)
            })
        }
    }

    static func open(_ sections: [BananaMenuSection], below view: NSView, alignment: HorizontalAlignment = .leading,
                     width: CGFloat = BananaMenuMetrics.width) {
        guard sections.contains(where: { !$0.isEmpty }) else { current?.dismiss(); return }
        guard let (anchor, window) = spot(of: view) else { return }
        open(width: width, height: BananaMenuSection.maximumHeight(for: sections), unfolded: BananaMenuSection.unfoldedHeight(for: sections),
             below: anchor, alignment: alignment, over: window) { card, close in
            AnyView(BananaMenuSections(sections: sections, accent: .accentColor, card: card, close: close))
        }
    }

    static func open(_ lines: [ShellMenuLine], below view: NSView, width: CGFloat = BananaMenuMetrics.width) {
        guard !lines.isEmpty, let (anchor, window) = spot(of: view) else { return }
        open(width: width, height: ShellMenuList.height(lines, footer: nil) + BananaMenuMetrics.inset * 2, below: anchor, over: window) { _, close in
            AnyView(ShellMenuList(lines: lines, close: close))
        }
    }

    private static func spot(of view: NSView) -> (NSRect, NSWindow)? {
        guard let window = view.window else { return nil }
        return (window.convertToScreen(view.convert(view.bounds, to: nil)), window)
    }

    /// `unfolded` is the room a submenu wants below the menu's top; it gets what the screen has.
    private static func open(width: CGFloat, height: CGFloat, unfolded: CGFloat = 0, at point: NSPoint, over parent: NSWindow,
                             content: @escaping (Color, @escaping () -> Void) -> AnyView) {
        open(width: width, height: height, unfolded: unfolded, near: point, over: parent, place: { size, area in
            BananaMenuPlacement.resolve(clickPoint: CGPoint(x: point.x - area.minX, y: area.maxY - point.y),
                                        menuSize: size, containerSize: area.size)
        }, content: content)
    }

    /// Below what was clicked, or above it when the screen has no room.
    private static func open(width: CGFloat = BananaMenuMetrics.width, height: CGFloat, unfolded: CGFloat = 0, below anchor: NSRect,
                             alignment: HorizontalAlignment = .leading, over parent: NSWindow,
                             content: @escaping (Color, @escaping () -> Void) -> AnyView) {
        open(width: width, height: height, unfolded: unfolded, near: NSPoint(x: anchor.midX, y: anchor.midY), over: parent, place: { size, area in
            BananaMenuPlacement.resolve(anchor: CGRect(x: anchor.minX - area.minX, y: area.maxY - anchor.maxY, width: anchor.width, height: anchor.height),
                                        menuSize: size, containerSize: area.size, alignment: alignment, gap: 4)
        }, content: content)
    }

    private static func open(width: CGFloat, height: CGFloat, unfolded: CGFloat, near point: NSPoint, over parent: NSWindow,
                             place: (CGSize, NSRect) -> BananaMenuPlacement,
                             content: @escaping (Color, @escaping () -> Void) -> AnyView) {
        current?.dismiss()
        guard let area = (NSScreen.screens.first { $0.frame.contains(point) } ?? parent.screen ?? NSScreen.main)?.visibleFrame
        else { return }
        var size = CGSize(width: width, height: height)
        let placement = place(size, area)
        if !placement.opensUp { size.height = max(height, min(unfolded, area.height - placement.verticalPadding - 8)) }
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
            content: content, width: width, placement: placement, close: { [weak panel] in panel?.dismiss() })
            .padding(margin)))
        panel.previousKey = NSApp.keyWindow
        parent.addChildWindow(panel, ordered: .above)
        panel.level = max(parent.level, .popUpMenu)
        current = panel
        if takesKeyboard { panel.makeKeyAndOrderFront(nil) } else { panel.orderFront(nil) }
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
                MainActor.assumeIsolated {
                    // While another app is active, as with the notch terminal, it can take the
                    // keyboard back at once; only a click elsewhere closes the menu then.
                    if name == NSWindow.didResignKeyNotification, !NSApp.isActive { return }
                    self?.dismiss()
                }
            }
        }
        guard Self.takesKeyboard else { return }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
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
        [monitor, outsideMonitor].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        monitor = nil
        outsideMonitor = nil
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
    let content: (Color, @escaping () -> Void) -> AnyView
    let width: CGFloat
    let placement: BananaMenuPlacement
    let close: () -> Void
    @State private var shown = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let card = BananaMenuTheme.current.card(colorScheme)
        BananaContextMenu(width: width, accent: .accentColor, card: card) {
            content(card, close)
        }
        .scaleEffect(shown || reduceMotion ? 1 : 0.95, anchor: placement.scaleAnchor)
        .opacity(shown ? 1 : 0)
        // A page shorter than the panel keeps the corner that was clicked.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: placement.alignment)
        .bananaMenuBounds(margin: 0)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 1)) { shown = true }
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
