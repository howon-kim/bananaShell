import AppKit
import BananaUI
import SwiftUI

// The island itself (window, glass, mask, buttons, hover) is BananaUI's. It starts as a
// small pill around the notch and opens into a card on hover; several completions share one card.
// ObservableObject preserves macOS 13 support.
//
// Every display shows the same alerts, each on its own island. Opening, answering
// or closing one on any display takes it off the others; each display's countdown
// runs on its own.
@MainActor final class ClaudeCompletionNotch {
    private var displays: [CGDirectDisplayID: CompletionDisplayNotch] = [:]
    private var screenObserver: NSObjectProtocol?

    private static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// One island per connected display, made or dropped as displays come and go.
    private func currentDisplays() -> [CompletionDisplayNotch] {
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.screensChanged() } }
        }
        let ids = NSScreen.screens.compactMap(Self.displayID)
        for (id, display) in displays where !ids.contains(id) {
            display.stop()
            displays[id] = nil
        }
        for id in ids where displays[id] == nil {
            let display = CompletionDisplayNotch(displayID: id)
            display.resolved = { [weak self, weak display] keys in
                guard let self else { return }
                for other in self.displays.values where other !== display { other.withdraw(keys) }
            }
            displays[id] = display
        }
        return ids.compactMap { displays[$0] }
    }

    func show(title: String, summary: String? = nil, source: ClaudeCompletion.Source = .claude, terminal: UUID? = nil,
              origin: CompletionOrigin = CompletionOrigin(), open: @escaping () -> Void) {
        let key = terminal?.uuidString ?? UUID().uuidString
        for display in currentDisplays() {
            display.show(key: key, title: title, summary: summary, source: source, terminal: terminal, origin: origin, open: open)
        }
    }

    /// Display changes close each island; its brief cards do not come back.
    private func screensChanged() {
        for display in displays.values { display.screensChanged() }
        _ = currentDisplays()
    }

    func stop() {
        for display in displays.values { display.stop() }
        displays = [:]
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }
}

/// The alert island on one display.
@MainActor private final class CompletionDisplayNotch {
    private struct Alert {
        /// The same on every display, and when a terminal's newer reply replaces its earlier one.
        let key: String
        /// The terminal a completion belongs to; a newer one replaces it.
        var terminal: UUID? = nil
        let title: String
        let summary: String?
        let header: IslandHeader
        var origin = CompletionOrigin()
        let open: () -> Void
    }
    private var queue: [Alert] = []
    /// On screen: every completion that arrived while the island was up, gathered on one card instead of taking turns.
    private var shown: [Alert] = []
    private var panel: CompletionIslandPanel?
    private var hideTask: Task<Void, Never>?
    let displayID: CGDirectDisplayID
    /// Told the keys of alerts the user opened or closed here.
    var resolved: ([String]) -> Void = { _ in }

    init(displayID: CGDirectDisplayID) { self.displayID = displayID }

    private var screen: NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID }
    }

    /// How long completions stay; hovering pauses the countdown.
    private static let hideDelay: TimeInterval = 20
    /// Time left after the pointer leaves, at least.
    private static let resumeMinimum: TimeInterval = 4

    func show(key: String, title: String, summary: String?, source: ClaudeCompletion.Source, terminal: UUID?,
              origin: CompletionOrigin, open: @escaping () -> Void) {
        let summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let alert = Alert(key: key, terminal: terminal, title: title, summary: summary?.isEmpty == false ? summary : nil,
                          header: IslandHeader(source), origin: origin, open: open)
        // One entry per terminal: its latest reply replaces the earlier one.
        if let terminal { queue.removeAll { $0.terminal == terminal } }
        if let panel, !shown.isEmpty {
            // Show the newest; dots and swipes reach the others. An open card
            // keeps its page, so a click never lands on one that just arrived.
            let reading = panel.state.isExpanded && shown.indices.contains(panel.presentation.selected)
                ? shown[panel.presentation.selected].key : nil
            if let terminal { shown.removeAll { $0.terminal == terminal } }
            shown.append(alert)
            if shown.count > CompletionIslandMetrics.pageLimit,
               let oldest = shown.firstIndex(where: { $0.key != reading }) { shown.remove(at: oldest) }
            let selected = reading.flatMap { key in shown.firstIndex { $0.key == key } } ?? shown.count - 1
            panel.presentation.reset(count: shown.count, selected: selected)
            layout(panel)
            restartCountdown()
            return
        }
        queue.append(alert)
        if panel == nil { presentNext() }
    }

    /// Takes alerts handled on another display off this one.
    func withdraw(_ keys: [String]) {
        queue.removeAll { keys.contains($0.key) }
        guard shown.contains(where: { keys.contains($0.key) }) else { return }
        shown.removeAll { keys.contains($0.key) }
        if shown.isEmpty { dismiss() } else if let panel {
            panel.presentation.reset(count: shown.count, selected: min(panel.presentation.selected, shown.count - 1))
            layout(panel)
        }
    }

    /// Display changes close the island; its brief cards do not come back.
    func screensChanged() {
        hideTask?.cancel()
        panel?.hide()
        panel = nil
        queue = []
        shown = []
    }

    func stop() {
        hideTask?.cancel()
        panel?.hide()
        panel = nil
        shown = []
        queue.removeAll()
    }

    private func presentNext() {
        guard !queue.isEmpty else { return }
        // Completions waiting share one card.
        shown = Array(queue.suffix(CompletionIslandMetrics.pageLimit))
        queue = []
        let panel = CompletionIslandPanel()
        panel.presentation.reset(count: shown.count, selected: shown.count - 1)
        guard layout(panel) else { shown = []; return }
        self.panel = panel
        runCountdown(Self.hideDelay)
    }

    /// Sizes the pill and the card for the alerts on screen and installs their
    /// view. Also used when a completion joins the card already showing.
    @discardableResult
    private func layout(_ panel: CompletionIslandPanel) -> Bool {
        guard let alert = shown.first, let screen else { return false }
        typealias M = CompletionIslandMetrics
        let several = shown.count > 1
        panel.title = several ? alert.header.name + " · \(shown.count) terminals" : alert.header.announcement
        let notch = screen.bananaNotchSize
        let geometry = BananaIslandGeometry(rest: .bar(showsLine: true), notch: notch,
                                            cardWidth: max(BananaIslandMetrics.cardWidth, notch.width),
                                            screenWidth: screen.frame.width,
                                            valueHeight: M.cardValueHeight(header: notch.height == 0))
        let entries = shown.map { CompletionIslandView.Entry(title: $0.title, summary: $0.summary, header: $0.header, origin: $0.origin) }
        let rootView = CompletionIslandView(entries: entries, geometry: geometry, state: panel.state, presentation: panel.presentation,
            activate: { [weak self, weak panel] in
                // The second click of a double-click would open the next terminal's card.
                guard let self, NSApp.currentEvent.map({ $0.type != .leftMouseUp || $0.clickCount < 2 }) ?? true else { return }
                if several, let panel { self.openListed(panel.presentation.selected) } else {
                    self.resolved([alert.key])
                    self.dismiss()
                    alert.open()
                }
            },
            close: { [weak self] in
                guard let self else { return }
                self.resolved(self.shown.map(\.key))
                self.dismiss()
            },
            expansionChanged: { [weak self, weak panel] expanded, animated in
                guard let self, let panel else { return }
                self.requestExpansion(expanded, for: panel, animated: animated)
            })
        let presentation = panel.presentation
        panel.present(rootView, geometry: geometry, on: screen, motion: .soft) { presentation.step($0) }
        return true
    }

    /// Opens one completion of several; the others stay on the card.
    private func openListed(_ index: Int) {
        guard shown.indices.contains(index) else { return }
        let alert = shown.remove(at: index)
        resolved([alert.key])
        if shown.isEmpty { dismiss() } else if let panel {
            panel.presentation.reset(count: shown.count, selected: min(panel.presentation.selected, shown.count - 1))
            layout(panel)
        }
        alert.open()
    }

    private func requestExpansion(_ expanded: Bool, for panel: CompletionIslandPanel, animated: Bool) {
        expanded ? pauseCountdown() : resumeCountdown()
        panel.requestExpansion(expanded, animated: animated)
    }

    // MARK: Countdown

    private func runCountdown(_ seconds: TimeInterval) {
        panel?.presentation.countdown = CompletionCountdown(total: Self.hideDelay, deadline: Date().addingTimeInterval(seconds))
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) } catch { return }
            self?.dismiss()
        }
    }

    private func pauseCountdown() {
        guard let panel, var countdown = panel.presentation.countdown, countdown.paused == nil else { return }
        hideTask?.cancel()
        countdown.paused = countdown.remaining(at: Date())
        panel.presentation.countdown = countdown
    }

    private func resumeCountdown() {
        guard let paused = panel?.presentation.countdown?.paused else { return }
        runCountdown(max(paused, Self.resumeMinimum))
    }

    /// A new completion restarts the full time; paused while the card is open.
    private func restartCountdown() {
        guard let panel else { return }
        if panel.state.isExpanded {
            hideTask?.cancel()
            panel.presentation.countdown = CompletionCountdown(total: Self.hideDelay, deadline: Date(), paused: Self.hideDelay)
        } else {
            runCountdown(Self.hideDelay)
        }
    }

    private func dismiss() {
        hideTask?.cancel()
        panel?.hide()
        panel = nil
        shown = []
        presentNext()
    }
}

@MainActor
private final class CompletionIslandPanel: BananaIslandPanel {
    let presentation = CompletionIslandPresentation()
}

/// Time left before completions close. Paused while the card is open.
private struct CompletionCountdown: Equatable {
    let total: TimeInterval
    var deadline: Date
    var paused: TimeInterval? = nil
    func remaining(at now: Date) -> TimeInterval { paused ?? max(0, deadline.timeIntervalSince(now)) }
}

@MainActor
private final class CompletionIslandPresentation: ObservableObject {
    /// Which of several completions the card shows.
    @Published private(set) var selected = 0
    /// +1 when moving to a later completion, -1 to an earlier one.
    @Published private(set) var direction: CGFloat = 1
    @Published var countdown: CompletionCountdown?
    private(set) var count = 1

    func reset(count: Int, selected: Int) {
        self.count = max(1, count)
        self.selected = min(max(0, selected), self.count - 1)
    }

    func select(_ index: Int) {
        guard index != selected, (0..<count).contains(index) else { return }
        direction = index > selected ? 1 : -1
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? nil : .easeOut(duration: 0.22)) { selected = index }
    }

    func step(_ delta: Int) { select(selected + delta) }
}

private enum CompletionIslandMetrics {
    /// Reply previews wrap to 2 lines below metadata (or 3 when there is no metadata).
    static let summaryLineLimit = 2
    static let summaryLineSpacing: CGFloat = 2.5
    /// A card holds at most this many completions, one shown at a time.
    static let pageLimit = 9
    /// Up to this many completions show as dots; more show "3 / 9".
    static let dotLimit = 7

    private static var lineHeights: [String: CGFloat] = [:]

    /// Single-line height of a bundled font, so card heights are known before
    /// layout and the panel never resizes (flickers) after it appears.
    @MainActor
    static func lineHeight(_ size: CGFloat, _ weight: BananaTypeface.Weight) -> CGFloat {
        let key = "\(weight.rawValue)-\(size)"
        if let cached = lineHeights[key] { return cached }
        let height = ceil(NSLayoutManager().defaultLineHeight(for: BananaTypeface.nsFont(size: size, weight: weight)))
        lineHeights[key] = height
        return height
    }

    @MainActor static var headerHeight: CGFloat { max(lineHeight(11, .semibold), 19) }
    @MainActor static var metaHeight: CGFloat { max(lineHeight(11, .semibold), 17) }
    @MainActor static var summaryHeight: CGFloat {
        lineHeight(12.5, .medium) * CGFloat(summaryLineLimit) + summaryLineSpacing * CGFloat(summaryLineLimit - 1) + 2
    }
    /// Header (when non-notched), title + metadata block, then two airy lines of
    /// summary. Every card shares this height so paging never resizes the panel.
    @MainActor static func cardValueHeight(header: Bool) -> CGFloat {
        let titleBlock = lineHeight(15, .bold) + BananaIslandMetrics.titleSpacing + metaHeight
        return BananaIslandMetrics.valueHeight(lines: (header ? [headerHeight] : []) + [titleBlock, summaryHeight])
    }
}

/// Compact status pill for the right notch ear (and non-notched card header).
private struct IslandStatusBadge: View {
    let text: String
    let dotColor: Color
    var textColor: Color = .white.opacity(0.8)

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(dotColor)
                .frame(width: 5.5, height: 5.5)
            Text(verbatim: text)
                .font(BananaTypeface.font(size: 10.5, weight: .semibold))
                .foregroundStyle(textColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background {
            Capsule(style: .continuous)
                .fill(Color.white.opacity(0.08))
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.5)
                }
        }
        .fixedSize()
    }
}

/// The sender's logo when bananaShell has one, else the header's symbol.
private struct IslandLogo: View {
    let header: IslandHeader
    let origin: CompletionOrigin
    let size: CGFloat

    var body: some View {
        if let image = origin.logo {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(origin.logoTint.map { Color(nsColor: $0) } ?? .orange)
        } else {
            Image(systemName: header.icon)
                .font(.system(size: size * 0.75, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: size, height: size)
        }
    }
}

private struct CompletionIslandView: View {
    struct Entry {
        let title: String
        let summary: String?
        let header: IslandHeader
        let origin: CompletionOrigin
    }
    /// Oldest first; the card shows one at a time.
    let entries: [Entry]
    let geometry: BananaIslandGeometry
    @ObservedObject var state: BananaIslandState
    @ObservedObject var presentation: CompletionIslandPresentation
    let activate: () -> Void
    let close: () -> Void
    let expansionChanged: (Bool, Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private typealias M = BananaIslandMetrics

    private var expanded: Bool { state.isExpanded }
    private var index: Int { min(max(0, presentation.selected), entries.count - 1) }
    private var entry: Entry { entries[index] }
    private var several: Bool { entries.count > 1 }
    private var accent: Color { entry.origin.accent.map { Color(nsColor: $0) } ?? .orange }

    var body: some View {
        let g = geometry
        let pill = g.restSize
        BananaIslandView(state: state, geometry: g, motion: .soft, expansionChanged: expansionChanged) {
            pillContent
                .frame(width: pill.width, height: pill.height, alignment: .top)
            // On the pill only: the open card holds the countdown anyway.
            CompletionCountdownBar(presentation: presentation, color: accent)
                .frame(width: pill.width - 2 * (g.hasNotch ? M.horizontalPadding : max(14, g.restRadius)), height: M.lineHeight)
                .offset(y: pill.height - M.lineHeight - 2)
        } card: {
            cardContent
        } ears: {
            if g.hasNotch {
                // The logo stays put in the left ear, aligned with the card's left edge.
                IslandLogo(header: entry.header, origin: entry.origin, size: 15)
                    .padding(.leading, M.horizontalPadding)
                    .frame(width: g.cardWidth, height: g.notch.height, alignment: .leading)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                rightEar
            }
        }
    }

    /// On the open card: page dots for multiple alerts, or a compact status badge for one.
    private var rightEar: some View {
        Group {
            if several {
                CompletionPageDots(count: entries.count, titles: entries.map(\.title), presentation: presentation,
                                   activeColor: accent,
                                   maxWidth: (geometry.cardWidth - geometry.notch.width) / 2 - M.horizontalPadding - 2)
            } else {
                IslandStatusBadge(text: entry.header.badge,
                                  dotColor: Color(red: 0.188, green: 0.820, blue: 0.345),
                                  textColor: .white.opacity(0.80))
                    .accessibilityHidden(true)
            }
        }
        .padding(.trailing, M.horizontalPadding)
        .frame(width: geometry.cardWidth, height: geometry.notch.height, alignment: .trailing)
        .opacity(expanded ? 1 : 0)
        .animation(reduceMotion ? nil : expanded ? .easeOut(duration: 0.2).delay(0.08) : .easeIn(duration: 0.1),
                   value: expanded)
        .allowsHitTesting(expanded && several)
        .accessibilityHidden(!expanded || !several)
    }

    /// The closed island: the sender's logo in the left ear, the count (or the
    /// group's color) in the right. Without a notch the title sits between.
    private var pillContent: some View {
        HStack(spacing: 8) {
            if !geometry.hasNotch {
                IslandLogo(header: entry.header, origin: entry.origin, size: 15)
                Text(verbatim: entry.title)
                    .font(BananaTypeface.font(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if several {
                Text(verbatim: String(entries.count))
                    .font(BananaTypeface.font(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.black.opacity(0.86))
                    .padding(.horizontal, 5)
                    .frame(minWidth: 17, minHeight: 17)
                    .background(accent, in: Capsule())
                    .contentTransition(.numericText())
            } else {
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
                    .shadow(color: accent.opacity(0.6), radius: 4)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, geometry.hasNotch ? M.horizontalPadding : 12)
        .frame(height: geometry.hasNotch ? geometry.notch.height : geometry.restSize.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(several ? entry.header.name + ", \(entries.count) terminals" : entry.header.announcement)
        .accessibilityValue(entry.title)
    }

    private var cardContent: some View {
        VStack(spacing: 0) {
            cardButton
                // Outside the card's button, so a dot switches instead of opening.
                .overlay(alignment: .topTrailing) {
                    if several && !geometry.hasNotch {
                        CompletionPageDots(count: entries.count, titles: entries.map(\.title), presentation: presentation,
                                           activeColor: accent)
                            .padding(.top, M.topPadding)
                            .padding(.trailing, M.horizontalPadding)
                    }
                }
                .frame(height: geometry.valueHeight, alignment: .top)

            trayControls
                .frame(maxWidth: .infinity)
                .frame(height: M.trayHeight, alignment: .bottom)
        }
    }

    // Separate from `cardContent`: older Swift compilers can't type-check them as one expression.
    private var cardButton: some View {
        let value: String = entry.summary.map { entry.title + ", " + $0 } ?? entry.title
        return Button(action: activate) {
            ZStack(alignment: .topLeading) {
                CompletionAlertIslandCard(entry: entry, showsHeader: !geometry.hasNotch, showsStatus: !several)
                    .id(index)
                    .transition(pageTransition)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .clipped()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.header.announcement)
        .accessibilityValue(value)
        .accessibilityHint("Open terminal")
        .help("Open terminal")
    }

    /// Pages slide the way the dots move.
    private var pageTransition: AnyTransition {
        let distance: CGFloat = 28 * presentation.direction
        let insertion = AnyTransition.offset(x: distance).combined(with: .opacity)
        let removal = AnyTransition.offset(x: -distance).combined(with: .opacity)
        return .asymmetric(insertion: insertion, removal: removal)
    }

    private var trayControls: some View {
        BananaIslandFooter([
            .init(title: "Open Terminal", symbol: "terminal", role: .primary, help: "Open terminal", action: activate),
            .init(title: "Close", symbol: "xmark", help: several ? "Dismiss all alerts" : "Dismiss alert", action: close)
        ])
        .padding(.horizontal, M.horizontalPadding)
    }
}

private struct CompletionAlertIslandCard: View {
    let entry: CompletionIslandView.Entry
    /// Off beside a notch, whose ears hold the logo and status/dots.
    var showsHeader = true
    /// Off when page dots take the status's place.
    var showsStatus = true
    private typealias M = CompletionIslandMetrics

    private var accentColor: Color { entry.origin.accent.map { Color(nsColor: $0) } ?? .orange }
    private var hasAccent: Bool { entry.origin.accent != nil }

    var body: some View {
        let hasMeta = entry.origin.hasMeta
        VStack(alignment: .leading, spacing: BananaIslandMetrics.lineSpacing) {
            if showsHeader {
                HStack(spacing: 6) {
                    IslandLogo(header: entry.header, origin: entry.origin, size: 13)
                    Text(verbatim: entry.header.name)
                        .font(BananaTypeface.font(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                    Spacer(minLength: 8)
                    IslandStatusBadge(text: entry.header.badge,
                                      dotColor: Color(red: 0.188, green: 0.820, blue: 0.345),
                                      textColor: .white.opacity(0.80))
                        .opacity(showsStatus ? 1 : 0)
                        .accessibilityHidden(!showsStatus)
                }
                .frame(height: M.headerHeight)
            }
            BananaIslandTitleBlock(title: entry.title, accent: entry.origin.accent.map { Color(nsColor: $0) }) {
                if hasMeta { metadataRow }
            }
            Text(verbatim: entry.summary ?? "Check the terminal for the result")
                .font(BananaTypeface.font(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .lineSpacing(M.summaryLineSpacing)
                .lineLimit(entry.summary == nil ? 1 : hasMeta ? M.summaryLineLimit : M.summaryLineLimit + 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, hasAccent ? BananaIslandMetrics.accentBarWidth + BananaIslandMetrics.accentBarGap : 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, BananaIslandMetrics.horizontalPadding)
        .padding(.top, BananaIslandMetrics.topPadding)
        .padding(.bottom, BananaIslandMetrics.bottomGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var metadataRow: some View {
        let group = entry.origin.group?.isEmpty == false ? entry.origin.group : nil
        let project = entry.origin.distinctProject
        let branch = entry.origin.branch?.isEmpty == false ? entry.origin.branch : nil
        return HStack(spacing: 6) {
            if let group {
                HStack(spacing: 4) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(verbatim: group)
                        .font(BananaTypeface.font(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            if let project {
                Text(verbatim: group == nil ? project : "· " + project)
                    .font(BananaTypeface.font(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let branch {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 9, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(verbatim: branch)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced)) // typography: system — a branch name, in the system's monospaced type
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(.white.opacity(0.68))
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .layoutPriority(1)
            }
            Spacer(minLength: 0)
        }
        .frame(height: M.metaHeight)
    }
}

/// Dots for switching between completions on one card, oldest first. Past
/// `dotLimit` they read "3 / 9". A two-finger swipe also switches.
private struct CompletionPageDots: View {
    let count: Int
    let titles: [String]
    @ObservedObject var presentation: CompletionIslandPresentation
    var activeColor: Color = .orange
    /// Falls back to "3 / 9" when the dots would be wider.
    var maxWidth: CGFloat = .infinity

    private var compact: Bool { maxWidth.isFinite }
    private var dotsFit: Bool {
        count <= CompletionIslandMetrics.dotLimit
            && CompletionPageDot.width(selected: true, compact: compact)
                + CGFloat(count - 1) * CompletionPageDot.width(selected: false, compact: compact) <= maxWidth
    }

    var body: some View {
        Group {
            if dotsFit {
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { index in
                        CompletionPageDot(selected: presentation.selected == index, activeColor: activeColor, compact: compact) {
                            presentation.select(index)
                        }
                        .accessibilityLabel("Show \(titles[index])")
                        .accessibilityValue("\(index + 1) of \(count)")
                        .accessibilityAddTraits(presentation.selected == index ? .isSelected : [])
                    }
                }
            } else {
                Text(verbatim: "\(presentation.selected + 1) / \(count)")
                    .font(BananaTypeface.font(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .accessibilityLabel("\(presentation.selected + 1) of \(count)")
            }
        }
        .frame(height: compact ? nil : CompletionIslandMetrics.headerHeight)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: presentation.selected)
    }
}

private struct CompletionPageDot: View {
    let selected: Bool
    var activeColor: Color = .orange
    /// Tighter spacing, to fit beside a notch.
    var compact = false
    let action: () -> Void
    @State private var hovered = false

    /// The width each dot takes, its hit area included.
    static func width(selected: Bool, compact: Bool) -> CGFloat {
        (selected ? 14 : 6) + (compact ? 4 : 6)
    }

    var body: some View {
        Button(action: action) {
            Capsule()
                .fill(selected ? activeColor : Color.white.opacity(hovered ? 0.75 : 0.35))
                .frame(width: selected ? 14 : 6, height: 6)
                .frame(width: Self.width(selected: selected, compact: compact), height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The island never becomes key; this tracker reports hover anyway.
        .background { BananaHoverTracker { hovered = $0 } }
    }
}

/// A thin bar that empties as the time to close runs out, and holds while paused.
private struct CompletionCountdownBar: View {
    @ObservedObject var presentation: CompletionIslandPresentation
    let color: Color

    var body: some View {
        let countdown = presentation.countdown
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: countdown == nil || countdown?.paused != nil)) { context in
            let fraction = countdown.map { min(1, $0.remaining(at: context.date) / $0.total) } ?? 0
            BananaIslandLine(fraction: fraction, color: color)
        }
        .opacity(countdown == nil ? 0 : 1)
    }
}
