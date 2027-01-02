import AppKit
import SwiftUI

/// A finished terminal with what its tab says now.
struct DashboardCard: Equatable, Identifiable {
    let terminal: FinishedTerminal
    let title: String
    let group: String?
    let branch: String?
    let path: String
    /// The window that holds it.
    let window: UUID
    var id: UUID { terminal.id }
}

/// What every window's Dashboard shows.
@MainActor final class DashboardModel: ObservableObject {
    @Published private(set) var cards: [DashboardCard] = []
    /// Terminals whose agent is working now.
    @Published private(set) var working = 0
    var open: (UUID) -> Void = { _ in }
    var remove: (Set<UUID>) -> Void = { _ in }

    /// Empty when nothing finished or works.
    var summary: String {
        let fresh = cards.filter { !$0.terminal.seen }.count
        let working = self.working == 0 ? nil : "\(self.working) still working"
        guard !cards.isEmpty else { return working ?? "" }
        return (["\(cards.count) finished", fresh == 0 ? nil : "\(fresh) new", working] as [String?])
            .compactMap { $0 }.joined(separator: " · ")
    }

    func show(_ cards: [DashboardCard], working: Int) {
        if self.cards != cards { self.cards = cards }
        if self.working != working { self.working = working }
    }
}

/// The Dashboard's part of the title bar: how much is finished, and a button to clear it.
struct DashboardTitle: View {
    @ObservedObject var model: DashboardModel
    var showsSummary = true

    var body: some View {
        HStack(spacing: 7) {
            if showsSummary, !model.summary.isEmpty {
                Text(verbatim: model.summary).bananaTypography(.secondary).foregroundStyle(.secondary).lineLimit(1)
            }
            if !model.cards.isEmpty {
                let title = "Clear all finished terminals"
                Button { model.remove(Set(model.cards.map(\.id))) } label: {
                    Image(systemName: "xmark.circle").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.72))
                        .frame(width: WorkspaceTabMetrics.height, height: WorkspaceTabMetrics.height)
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: WorkspaceTabMetrics.height / 2))
                .help(title).accessibilityLabel(title).accessibilityValue(model.summary)
            }
        }
    }
}

/// The terminals of all windows whose work is done, newest first. The ones of this window
/// are the terminals themselves, borrowed from their groups while the page is open.
struct DashboardView: View {
    @ObservedObject var model: DashboardModel
    @ObservedObject var state: WorkspaceState
    @ObservedObject private var themes = ThemeStore.shared
    /// A terminal of this window and its background.
    let terminal: (UUID) -> (view: NSView, surface: NSColor)?

    // The slim tabs' list floats over the terminals, which would still notice the pointer.
    var body: some View {
        ZStack {
            // Kept while empty, so the last terminal can leave with its animation.
            tiles
            if model.cards.isEmpty { empty.transition(.opacity) }
        }
        .animation(TabMotion.dismissal, value: model.cards.map(\.id))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // It reaches into the title bar's empty space, like the groups.
        .ignoresSafeArea()
        .allowsHitTesting(!state.pointerOnFlyout)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "checklist").font(.system(size: 30, weight: .light)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("No finished work yet").bananaTypography(.headline)
            Text("When Claude, Codex or Grok finishes in a terminal, it appears here.")
                .bananaTypography(.secondary).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(MarketplaceMetrics.horizontalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tiles: some View {
        GeometryReader { geometry in
            let layout = DashboardLayout(viewport: geometry.size, count: model.cards.count)
            ScrollView(.vertical) {
                // Placed by offset, so a terminal keeps the keyboard when the order changes.
                ZStack(alignment: .topLeading) {
                    ForEach(Array(model.cards.enumerated()), id: \.element.id) { index, card in
                        let frame = layout.frame(at: index)
                        tile(card, size: frame.size)
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            // The one just typed in passes over the ones that take its place.
                            .zIndex(state.dashboardTerminal == card.id ? 1 : 0)
                            .transition(TabMotion.dashboardTile)
                    }
                }
                .frame(width: geometry.size.width, height: layout.height, alignment: .topLeading)
            }
        }
    }

    private func tile(_ card: DashboardCard, size: CGSize) -> some View {
        let own = card.window == state.id ? terminal(card.id) : nil
        return DashboardTile(card: card, focused: own != nil && state.dashboardTerminal == card.id, surface: own?.surface,
                             open: { model.open(card.id) }, remove: { model.remove([card.id]) }) {
            if let own, state.selected == .dashboard {
                ActivityTerminal(terminal: own.view, size: ActivityTileLayout.terminalSize(for: size),
                                 isVisible: { state.selected == .dashboard }, wantsFocus: { false })
                    .padding([.horizontal, .bottom], ActivityTileLayout.inset)
            } else {
                Spacer(minLength: 0)
            }
        }
    }
}

/// Equal tiles that fill the page, and scroll once they would be too small to read.
struct DashboardLayout {
    static let minimum = CGSize(width: 400, height: 240)
    let columns: Int
    let size: CGSize
    let height: CGFloat

    init(viewport: CGSize, count: Int) {
        let inset = ActivityTileLayout.outerInset, gap = ActivityTileLayout.gap
        let width = max(1, viewport.width - 2 * inset)
        let fitting = max(1, Int((width + gap) / (Self.minimum.width + gap)))
        columns = min(fitting, max(1, Int(Double(count).squareRoot().rounded(.up))))
        let rows = CGFloat(max(1, (count + columns - 1) / columns))
        let available = (viewport.height - 2 * inset - (rows - 1) * gap) / rows
        size = CGSize(width: (width - CGFloat(columns - 1) * gap) / CGFloat(columns), height: max(Self.minimum.height, available))
        height = rows * size.height + (rows - 1) * gap + 2 * inset
    }

    func frame(at index: Int) -> CGRect {
        let inset = ActivityTileLayout.outerInset, gap = ActivityTileLayout.gap
        return CGRect(origin: CGPoint(x: inset + CGFloat(index % columns) * (size.width + gap),
                                      y: inset + CGFloat(index / columns) * (size.height + gap)), size: size)
    }
}

/// A terminal under a title that says what finished and when. One that belongs to another
/// window stays there, and shows the start of its reply instead.
private struct DashboardTile<Content: View>: View {
    let card: DashboardCard
    let focused: Bool
    /// Nil for a terminal of another window.
    let surface: NSColor?
    let open: () -> Void
    let remove: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var hovered = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private static var relative: Date.RelativeFormatStyle {
        Date.RelativeFormatStyle(presentation: .numeric, unitsStyle: .abbreviated, locale: Locale(identifier: "en_US"))
    }
    private func time(_ now: Date) -> String {
        let finished = card.terminal.finished
        return now.timeIntervalSince(finished) < 60 ? "Just now" : finished.formatted(Self.relative)
    }
    private var light: Bool {
        guard let color = surface?.usingColorSpace(.sRGB) else { return false }
        return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent > 0.62
    }
    private var ink: Color { light ? .black : .white }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SurfaceRadius.terminalCard, style: .continuous)
        VStack(spacing: 0) {
            header
            if surface != nil { content() } else { elsewhere }
        }
        .background(surface.map { Color(nsColor: $0) } ?? Color.primary.opacity(0.05))
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(focused ? sessionAccent.opacity(0.86) : ink.opacity(hovered ? 0.18 : 0.10), lineWidth: focused ? 1.5 : 1)
                .allowsHitTesting(false)
        }
        .onHover { hovered = $0 }
        .animation(TabMotion.hover, value: focused)
        .animation(TabMotion.hover, value: hovered)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 6) {
                    if !card.terminal.seen { Circle().fill(sessionAccent).frame(width: 7, height: 7) }
                    if let logo = card.terminal.source.logo {
                        ProgramLogo(name: logo, size: 13)
                            .foregroundStyle(card.terminal.source == .claude ? Color(nsColor: CompletionOrigin.claudeTint) : ink.opacity(0.92))
                    }
                    Text(verbatim: card.title).bananaTypography(.headline).foregroundStyle(ink.opacity(0.95)).lineLimit(1)
                        .layoutPriority(1)
                    if let group = card.group { detail("square.grid.2x2", group) }
                    if let branch = card.branch { detail("arrow.triangle.branch", branch) }
                    if card.terminal.background == true {
                        Image(systemName: "hourglass").font(.system(size: 10, weight: .medium)).foregroundStyle(ink.opacity(0.55))
                            .help("Background work was still running")
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Go to " + card.title + " in " + card.path)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel([card.terminal.seen ? nil : "New", card.title, card.terminal.source.name + " finished " + time(.now),
                                 card.terminal.background == true ? "background work still running" : nil, card.group]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityAction(.default, open)
            if hovered || voiceOverEnabled {
                HStack(spacing: 2) {
                    action("arrow.up.right", "Go to terminal", open)
                    action("xmark", "Remove from Dashboard", remove)
                }
            } else {
                // Keeps the time current.
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    Text(time(context.date)).bananaTypography(.caption).foregroundStyle(ink.opacity(0.55)).fixedSize()
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ActivityTileLayout.header)
    }

    private var elsewhere: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: card.terminal.summary ?? "Open the terminal to see the result.")
                    .bananaTypography(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                detail("macwindow.on.rectangle", "In another window. Click to go there.")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func action(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            TabActionIcon(symbol: symbol, width: 20, height: 22, font: .caption).foregroundStyle(ink.opacity(0.68))
        }
        .buttonStyle(.plain)
        .help(title).accessibilityLabel(title + ", " + card.title)
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .medium)).accessibilityHidden(true)
            Text(verbatim: text).bananaTypography(.caption).lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(ink.opacity(0.55))
    }
}
