import AppKit
import SwiftUI
import CoreText
import QuartzCore

struct ClaudeCompletion {
    enum Source: String, Decodable {
        case claude, grok, codex, test
        var name: String {
            switch self {
            case .claude: return "Claude"
            case .grok: return "Grok"
            case .codex: return "Codex"
            case .test: return "bananaShell Test"
            }
        }
        var status: String { self == .test ? "Test complete" : "Response complete" }
        var announcement: String { name + " · " + status }
        /// The program logo in ProgramLogos.
        var logo: String? {
            switch self {
            case .claude: return "claude"
            case .grok: return "grok"
            case .codex: return "openai"
            case .test: return nil
            }
        }
    }
    let source: Source?
    var sender: Source { source ?? .claude }
    let pane: UUID
    let timestamp: TimeInterval
    /// Plain-text preview of the agent's final reply, already trimmed by the hook.
    let summary: String?
    /// Background work is still running: count the reply without showing an alert.
    let quiet: Bool

    /// What a hook writes: Claude and Codex name their terminal; Grok names its
    /// session, which `resolve` maps to a terminal.
    private struct Record: Decodable {
        let source: Source?
        let pane: UUID?
        let session: String?
        let timestamp: TimeInterval
        let summary: String?
        let quiet: Bool?
    }

    static func drain(_ directory: URL, now: Date = Date(),
                      resolve: (_ source: Source, _ session: String) -> UUID? = { _, _ in nil }) -> [ClaudeCompletion] {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            defer { try? manager.removeItem(at: file) }
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 4096,
                  let data = try? Data(contentsOf: file),
                  let record = try? JSONDecoder().decode(Record.self, from: data),
                  (0...60).contains(now.timeIntervalSince1970 - record.timestamp),
                  let pane = record.pane ?? record.session.flatMap({ resolve(record.source ?? .claude, $0) })
            else { return nil }
            return ClaudeCompletion(source: record.source, pane: pane, timestamp: record.timestamp, summary: record.summary,
                                    quiet: record.quiet ?? false)
        }.sorted { $0.timestamp < $1.timestamp }
    }
}

/// Grok Build reports finished replies through a hook file in its own folder.
/// Its hooks may run in a background service that every terminal shares, so
/// the event names the session, and Grok's list of open sessions names the
/// process that shows it.
enum GrokCompletions {
    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["GROK_HOME"], custom.hasPrefix("/") {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".grok", isDirectory: true)
    }

    /// Install the hook when Grok is installed, pointing at the stable link to
    /// the running app's scripts. The file is rewritten only when it differs.
    /// The hook does nothing for a session bananaShell cannot find in one of
    /// its terminals.
    static func install(scripts: URL, completions: URL, profile: String, grokHome: URL = home) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: grokHome.path, isDirectory: &isDirectory), isDirectory.boolValue,
              let data = try? hookFile(scripts: scripts, completions: completions) else { return }
        let hooks = grokHome.appendingPathComponent("hooks", isDirectory: true)
        let file = hooks.appendingPathComponent("bananashell" + profile + ".json")
        guard (try? Data(contentsOf: file)) != data else { return }
        try? FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    static func hookFile(scripts: URL, completions: URL) throws -> Data {
        let command = ["/bin/sh", scripts.appendingPathComponent("agent-completed.sh").path, "grok", completions.path]
            .map(shellQuoted).joined(separator: " ")
        let hook: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": command, "timeout": 5]]]]]]
        return try JSONSerialization.data(withJSONObject: hook, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    static func shellQuoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The terminal whose processes include the one showing this Grok session.
    static func pane(session: String, panes: [UUID: pid_t], grokHome: URL = home) -> UUID? {
        guard let data = try? Data(contentsOf: grokHome.appendingPathComponent("active_sessions.json")),
              let sessions = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
              let entry = sessions.first(where: { $0["session_id"] as? String == session }),
              let number = entry["pid"] as? NSNumber else { return nil }
        let owners = Dictionary(panes.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        var pid = pid_t(truncatingIfNeeded: number.int64Value)
        for _ in 0..<32 where pid > 1 {
            if let pane = owners[pid] { return pane }
            var info = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
            pid = pid_t(bitPattern: info.pbsi_ppid)
        }
        return nil
    }
}

/// The small label row of a notch card: who is speaking and what happened.
struct IslandHeader {
    let name: String
    let status: String
    /// Short label for the right notch ear badge on single-alert cards.
    let badge: String
    let icon: String
    var announcement: String { name + " · " + status }
    init(name: String, status: String, badge: String = "Done", icon: String = "bell.fill") {
        self.name = name; self.status = status; self.badge = badge; self.icon = icon
    }
    init(_ source: ClaudeCompletion.Source) {
        self.init(name: source.name, status: source.status, badge: source == .test ? "Test" : "Done")
    }
    static let automation = IslandHeader(name: "Automation", status: "Needs input", badge: "Input", icon: "gearshape.2.fill")
}

/// Where a completion came from, shown on its card: the program's logo, the
/// terminal's project folder, group (also its accent color) and git branch.
struct CompletionOrigin {
    /// A template image, drawn in `logoTint`.
    var logo: NSImage? = nil
    var logoTint: NSColor? = nil
    /// The project folder, when the title does not already name it.
    var project: String? = nil
    var group: String? = nil
    var branch: String? = nil
    var accent: NSColor? = nil
    /// Project folder only when it adds information beyond the group name.
    var distinctProject: String? {
        guard let project, !project.isEmpty else { return nil }
        if let group, group.caseInsensitiveCompare(project) == .orderedSame { return nil }
        return project
    }
    var hasMeta: Bool {
        !(group?.isEmpty ?? true) || distinctProject != nil || !(branch?.isEmpty ?? true)
    }
    var meta: String? {
        let parts = [group, distinctProject, branch].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Claude's brand color, for its logo.
    static let claudeTint = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)

    /// One color per group, by its position in the window.
    static let groupAccents: [NSColor] = [.systemBlue, .systemPurple, .systemPink, .systemTeal,
                                          .systemGreen, .systemYellow, .systemIndigo, .systemRed]

    /// The checked-out branch (or short commit) of the repository containing `directory`.
    static func branch(in directory: String) -> String? {
        let fm = FileManager.default
        var folder = URL(fileURLWithPath: directory)
        for _ in 0..<32 {
            let dotGit = folder.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                var gitDir = dotGit
                if !isDirectory.boolValue {
                    // Worktrees and submodules: ".git" is a file naming the real folder.
                    guard let text = try? String(contentsOf: dotGit, encoding: .utf8),
                          let line = text.split(separator: "\n").first, line.hasPrefix("gitdir: ") else { return nil }
                    let path = String(line.dropFirst(8))
                    gitDir = path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path)
                }
                guard let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
                if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst(16)) }
                return head.count >= 7 ? String(head.prefix(7)) : nil
            }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path { return nil }
            folder = parent
        }
        return nil
    }
}

// The surface, tracking, glass and tray buttons come from BananaCal's
// ToolsIslandController.swift. This island starts as a small pill around the
// notch and opens into a card on hover; several completions share one card.
// ObservableObject preserves macOS 13 support.
//
// Every display shows the same alerts, each on its own island. Opening, answering
// or closing one on any display takes it off the others; each display's countdown
// runs on its own.
@MainActor final class ClaudeCompletionNotch {
    private struct Question {
        let id: String, automation: String, question: String, options: [String]
        let open: () -> Void, answer: (Int) -> Void
    }
    private var displays: [CGDirectDisplayID: CompletionDisplayNotch] = [:]
    /// Unanswered questions, for displays connected while they wait.
    private var questions: [Question] = []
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
                self.questions.removeAll { keys.contains(CompletionDisplayNotch.questionKey($0.id)) }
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

    /// An automation waiting for an answer; it stays on every display until answered or withdrawn.
    func showQuestion(id: String, automation: String, question: String, options: [String],
                      open: @escaping () -> Void, answer: @escaping (Int) -> Void) {
        guard !options.isEmpty, !questions.contains(where: { $0.id == id }) else { return }
        let entry = Question(id: id, automation: automation, question: question, options: options, open: open, answer: answer)
        questions.append(entry)
        for display in currentDisplays() { present(entry, on: display) }
    }

    private func present(_ question: Question, on display: CompletionDisplayNotch) {
        display.showQuestion(id: question.id, automation: question.automation, question: question.question,
                             options: question.options, open: question.open, answer: question.answer)
    }

    /// Withdraw an alert that no longer applies, e.g. a question answered elsewhere.
    func retract(id: String) {
        questions.removeAll { $0.id == id }
        for display in displays.values { display.retract(id: id) }
    }

    /// Display changes rebuild each island; unanswered questions survive, brief
    /// cards do not, and a newly connected display shows the questions still waiting.
    private func screensChanged() {
        let existing = Set(displays.keys)
        for display in displays.values { display.screensChanged() }
        for display in currentDisplays() where !existing.contains(display.displayID) {
            for question in questions { present(question, on: display) }
        }
    }

    func stop() {
        for display in displays.values { display.stop() }
        displays = [:]
        questions = []
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }
}

/// The alert island on one display.
@MainActor private final class CompletionDisplayNotch {
    private struct Alert {
        /// The same on every display, and when a terminal's newer reply replaces its earlier one.
        let key: String
        /// Set for alerts that can be withdrawn, such as automation questions.
        var id: String? = nil
        /// The terminal a completion belongs to; a newer one replaces it.
        var terminal: UUID? = nil
        let title: String
        let summary: String?
        let header: IslandHeader
        var origin = CompletionOrigin()
        /// Answer buttons; a card with choices stays until answered, closed or withdrawn.
        var choices: [String] = []
        var answer: (Int) -> Void = { _ in }
        let open: () -> Void
        var persistent: Bool { !choices.isEmpty }
    }
    private var queue: [Alert] = []
    /// On screen: one question, or every completion that arrived while the
    /// island was up, gathered on one card instead of taking turns.
    private var shown: [Alert] = []
    private var current: Alert? { shown.first }
    private var panel: CompletionIslandPanel?
    private var hideTask: Task<Void, Never>?
    let displayID: CGDirectDisplayID
    /// Told the keys of alerts the user opened, answered or closed here.
    var resolved: ([String]) -> Void = { _ in }

    init(displayID: CGDirectDisplayID) { self.displayID = displayID }

    static func questionKey(_ id: String) -> String { "question." + id }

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
        if let panel, let current, !current.persistent {
            // Show the newest; dots and swipes reach the others. An open card
            // keeps its page, so a click never lands on one that just arrived.
            let reading = panel.presentation.isExpanded && shown.indices.contains(panel.presentation.selected)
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

    /// An automation waiting for an answer. It jumps ahead of completion cards,
    /// interrupting one on screen (which returns afterwards), and stays visible.
    func showQuestion(id: String, automation: String, question: String, options: [String],
                      open: @escaping () -> Void, answer: @escaping (Int) -> Void) {
        guard !options.isEmpty, current?.id != id, !queue.contains(where: { $0.id == id }) else { return }
        let alert = Alert(key: Self.questionKey(id), id: id, title: automation, summary: question, header: .automation,
                          choices: options, answer: answer, open: open)
        queue.insert(alert, at: queue.firstIndex(where: { !$0.persistent }) ?? queue.endIndex)
        guard let current else { return presentNext() }
        if !current.persistent {
            queue.insert(contentsOf: shown, at: queue.firstIndex(where: { !$0.persistent }) ?? queue.endIndex)
            dismiss()
        }
    }

    /// Withdraw an alert that no longer applies, e.g. a question answered elsewhere.
    func retract(id: String) {
        queue.removeAll { $0.id == id }
        if current?.id == id { dismiss() }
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

    /// Display changes rebuild the panel; unanswered questions survive, brief cards do not.
    func screensChanged() {
        hideTask?.cancel()
        panel?.collapseTask?.cancel()
        panel?.orderOut(nil)
        panel = nil
        queue = (shown + queue).filter(\.persistent)
        shown = []
        presentNext()
    }

    func stop() {
        hideTask?.cancel()
        panel?.collapseTask?.cancel()
        panel?.orderOut(nil)
        panel = nil
        shown = []
        queue.removeAll()
    }

    private func presentNext() {
        guard !queue.isEmpty else { return }
        let first = queue.removeFirst()
        var alerts = [first]
        if !first.persistent {
            // Completions waiting share one card.
            while let index = queue.firstIndex(where: { !$0.persistent }) {
                alerts.append(queue.remove(at: index))
            }
        }
        shown = Array(alerts.suffix(CompletionIslandMetrics.pageLimit))
        let panel = makePanel()
        panel.presentation.reset(count: shown.count, selected: shown.count - 1)
        // Questions open as a card at once; completions start as the pill.
        panel.presentation.isExpanded = first.persistent
        guard layout(panel) else { shown = []; return }
        self.panel = panel
        panel.orderFrontRegardless()
        if !first.persistent { runCountdown(Self.hideDelay) }
    }

    /// Sizes the pill and the card for the alerts on screen and installs their
    /// view. Also used when a completion joins the card already showing.
    @discardableResult
    private func layout(_ panel: CompletionIslandPanel) -> Bool {
        guard let alert = shown.first, let screen else { return false }
        typealias M = CompletionIslandMetrics
        let several = shown.count > 1
        panel.title = several ? alert.header.name + " · \(shown.count) terminals" : alert.header.announcement
        let notchHeight = screen.safeAreaInsets.top
        let notchWidth: CGFloat
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchWidth = max(0, right.minX - left.maxX)
        } else { notchWidth = 0 }
        let hasNotch = notchHeight > 0 && notchWidth > 0
        let cardWidth = min(max(M.mediumWidth, hasNotch ? notchWidth : 0), screen.frame.width - 16)
        let pill = hasNotch
            ? CGSize(width: cardWidth, height: notchHeight + M.pillChin)
            : CGSize(width: min(cardWidth, M.pillWidth), height: M.pillHeight)
        let geometry = IslandGeometry(notchHeight: notchHeight, notchWidth: hasNotch ? notchWidth : 0,
                                      hasNotch: hasNotch, cardWidth: cardWidth,
                                      valueHeight: M.cardValueHeight(header: !hasNotch), pill: pill)
        let cardSize = NSSize(width: cardWidth, height: geometry.cardHeight)
        panel.cardFrame = NSRect(x: screen.frame.midX - cardSize.width / 2, y: screen.frame.maxY - cardSize.height,
                                 width: cardSize.width, height: cardSize.height)
        panel.pillFrame = NSRect(x: screen.frame.midX - pill.width / 2, y: screen.frame.maxY - pill.height,
                                 width: pill.width, height: pill.height)
        panel.pillRadius = M.pillRadius(height: pill.height)
        let entries = shown.map { CompletionIslandView.Entry(title: $0.title, summary: $0.summary, header: $0.header, origin: $0.origin) }
        let rootView = CompletionIslandView(entries: entries, geometry: geometry, presentation: panel.presentation,
            choices: alert.choices,
            activate: { [weak self, weak panel] in
                // The second click of a double-click would open the next terminal's card.
                guard let self, NSApp.currentEvent.map({ $0.type != .leftMouseUp || $0.clickCount < 2 }) ?? true else { return }
                if several, let panel { self.openListed(panel.presentation.selected) } else {
                    self.resolved([alert.key])
                    self.dismiss()
                    alert.open()
                }
            },
            answer: { [weak self] index in
                self?.resolved([alert.key])
                self?.dismiss()
                alert.answer(index)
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
        let expanded = panel.presentation.isExpanded
        panel.setFrame(expanded ? panel.cardFrame : panel.pillFrame, display: false)
        let surface = CompletionIslandSurfaceView(frame: NSRect(origin: .zero, size: panel.frame.size), rootView: rootView,
            canvas: geometry.canvas, visible: expanded ? panel.cardFrame.size : panel.pillFrame.size,
            cornerRadius: expanded ? M.cornerRadius : panel.pillRadius)
        let presentation = panel.presentation
        surface.swiped = { step in presentation.step(step) }
        panel.contentView = surface
        panel.display()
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
        panel.collapseTask?.cancel()
        let persistent = current?.persistent == true
        if !persistent { expanded ? pauseCountdown() : resumeCountdown() }
        // Answer buttons must stay reachable without hovering.
        let expanded = expanded || persistent
        if expanded || !animated {
            setExpanded(expanded, for: panel, animated: animated)
        } else {
            panel.collapseTask = Task { @MainActor [weak self, weak panel] in
                do { try await Task.sleep(for: CompletionIslandMetrics.collapseDelay) } catch { return }
                guard let self, let panel else { return }
                self.setExpanded(false, for: panel, animated: true)
            }
        }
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
        if panel.presentation.isExpanded {
            hideTask?.cancel()
            panel.presentation.countdown = CompletionCountdown(total: Self.hideDelay, deadline: Date(), paused: Self.hideDelay)
        } else {
            runCountdown(Self.hideDelay)
        }
    }

    private func dismiss() {
        hideTask?.cancel()
        panel?.collapseTask?.cancel()
        panel?.orderOut(nil)
        panel = nil
        shown = []
        presentNext()
    }
    private func makePanel() -> CompletionIslandPanel {
        let panel = CompletionIslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none
        panel.isMovable = false
        return panel
    }

    /// Opens the pill into the card, or closes it back. The window grows before
    /// the reveal and shrinks after the close, so only the mask animates.
    private func setExpanded(_ expanded: Bool, for panel: CompletionIslandPanel, animated: Bool) {
        guard self.panel === panel, panel.presentation.isExpanded != expanded,
              let surface = panel.contentView as? CompletionIslandSurfaceView else { return }
        let animationID = UUID()
        panel.animationID = animationID
        if expanded || !animated {
            panel.setFrame(expanded ? panel.cardFrame : panel.pillFrame, display: true)
        }
        panel.presentation.isExpanded = expanded
        surface.setVisible(expanded ? panel.cardFrame.size : panel.pillFrame.size,
                           cornerRadius: expanded ? CompletionIslandMetrics.cornerRadius : panel.pillRadius,
                           animated: animated) { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel,
                  panel.animationID == animationID, !panel.presentation.isExpanded else { return }
            panel.setFrame(panel.pillFrame, display: true)
        }
    }
}
@MainActor
private final class CompletionIslandPanel: NSPanel {
    let presentation = CompletionIslandPresentation()
    var cardFrame = NSRect.zero
    var pillFrame = NSRect.zero
    var pillRadius: CGFloat = 12
    var animationID = UUID()
    var collapseTask: Task<Void, Never>?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Liquid Glass renders its subdued (heavily frosted) variant in any window
    /// without key appearance. The island never takes key focus, so claim key
    /// appearance to keep `.clear` glass crisp and refracting over other apps.
    /// Not in the public SDK headers; if AppKit stops consulting it, the island
    /// simply falls back to the frosted look.
    @objc func hasKeyAppearance() -> Bool { true }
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
    /// The card (with its buttons) instead of the pill.
    @Published var isExpanded = false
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

/// Sizes of the pill and the card on one display.
private struct IslandGeometry {
    let notchHeight: CGFloat
    let notchWidth: CGFloat
    let hasNotch: Bool
    let cardWidth: CGFloat
    let valueHeight: CGFloat
    let pill: CGSize
    var topInset: CGFloat { CompletionIslandMetrics.topInset(for: notchHeight) }
    /// Room for the page dots in the right ear.
    var cardEarWidth: CGFloat { (cardWidth - notchWidth) / 2 - CompletionIslandMetrics.earTrailing - 2 }
    /// The open card below the top of the screen.
    var cardHeight: CGFloat { topInset + CompletionIslandMetrics.bodyHeight(isExpanded: true, valueHeight: valueHeight) }
    var canvas: CGSize {
        CGSize(width: cardWidth, height: CompletionIslandMetrics.bezelOverflow + cardHeight)
    }
}

private enum CompletionIslandMetrics {
    static let bezelOverflow: CGFloat = 20
    static let mediumWidth: CGFloat = 356
    /// Reply previews wrap to 2 lines below metadata (or 3 when there is no metadata).
    static let summaryLineLimit = 2
    static let summaryLineSpacing: CGFloat = 2.5
    /// A card holds at most this many completions, one shown at a time.
    static let pageLimit = 9
    /// Up to this many completions show as dots; more show "3 / 9".
    static let dotLimit = 7

    /// The pill is as wide as the card, with a chin below the notch for the countdown.
    static let pillChin: CGFloat = 8
    /// The countdown line along the bottom of the pill.
    static let countdownHeight: CGFloat = 3.5
    /// Unified horizontal margin for ears, card content, and the anchored footer.
    static let earHorizontal: CGFloat = 16
    static let earTrailing: CGFloat = earHorizontal
    /// Width of the header accent bar plus its gap to the title.
    static let accentBarWidth: CGFloat = 3
    static let accentBarGap: CGFloat = 9
    static let accentContentOffset: CGFloat = accentBarWidth + accentBarGap
    /// The pill on displays without a notch.
    static let pillWidth: CGFloat = 248
    static let pillHeight: CGFloat = 30
    static func pillRadius(height: CGFloat) -> CGFloat { min(16, height / 2) }

    /// Medium cards: padding above the first line, spacing between sections, and the
    /// gap kept between the summary and the anchored footer.
    static let mediumTopPadding: CGFloat = 6
    static let titleToMetaSpacing: CGFloat = 4
    static let mediumLineSpacing: CGFloat = 7
    static let mediumBottomGap: CGFloat = 10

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
        let titleBlock = lineHeight(15, .bold) + titleToMetaSpacing + metaHeight
        let sections = (header ? [headerHeight] : []) + [titleBlock, summaryHeight]
        return mediumValueHeight(lines: sections)
    }

    /// Height of a medium card from its section heights, top to bottom.
    static func mediumValueHeight(lines: [CGFloat]) -> CGFloat {
        mediumTopPadding + lines.reduce(0, +)
            + mediumLineSpacing * CGFloat(max(0, lines.count - 1)) + mediumBottomGap
    }
    /// Anchored 32 pt footer controls with a 4 pt gap below the summary.
    static let expandedTrayHeight: CGFloat = 36
    static let collapseDelay: Duration = .milliseconds(160)
    /// Glass band at the very bottom below the footer.
    static let glassRimHeight: CGFloat = 14
    /// The black starts fading above the footer so the buttons sit over subtle glass.
    static let fadeOverlap: CGFloat = 14
    /// A faint tint left at the very bottom so the glass never reads as a hard cut.
    static let fadeEndOpacity: Double = 0.14
    static let cornerRadius: CGFloat = 20

    static func bodyHeight(isExpanded: Bool, valueHeight: CGFloat) -> CGFloat {
        valueHeight + (isExpanded ? expandedTrayHeight : 0) + glassRimHeight
    }

    static func topInset(for notchHeight: CGFloat) -> CGFloat {
        notchHeight > 0 ? notchHeight : 16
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
    let geometry: IslandGeometry
    @ObservedObject var presentation: CompletionIslandPresentation
    let choices: [String]
    let activate: () -> Void
    let answer: (Int) -> Void
    let close: () -> Void
    let expansionChanged: (Bool, Bool) -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private typealias M = CompletionIslandMetrics

    private var expanded: Bool { presentation.isExpanded }
    private var index: Int { min(max(0, presentation.selected), entries.count - 1) }
    private var entry: Entry { entries[index] }
    private var several: Bool { entries.count > 1 }
    private var accent: Color { entry.origin.accent.map { Color(nsColor: $0) } ?? .orange }

    var body: some View {
        let g = geometry
        ZStack(alignment: .top) {
            islandGlass
            notchBlend
            // The pill's contents leave at once and return once the card has closed.
            Group {
                pillContent
                    .frame(width: g.pill.width, height: g.pill.height, alignment: .top)
                // On the pill only: the open card holds the countdown anyway.
                if choices.isEmpty {
                    CompletionCountdownBar(presentation: presentation, color: accent)
                        .frame(width: g.hasNotch ? g.pill.width - 2 * M.earTrailing
                                                : g.pill.width - 2 * max(14, M.pillRadius(height: g.pill.height)),
                               height: M.countdownHeight)
                        .offset(y: g.pill.height - M.countdownHeight - 2)
                        .accessibilityHidden(true)
                }
            }
            .offset(y: M.bezelOverflow)
            .opacity(expanded ? 0 : 1)
            .animation(reduceMotion ? nil : expanded ? .easeOut(duration: 0.08) : .easeOut(duration: 0.18).delay(0.14),
                       value: expanded)
            .accessibilityHidden(expanded)
            // The card's contents drop down from the menu bar as the island
            // opens, and slide back up into the notch first when it closes.
            if g.hasNotch {
                // The logo stays put in the left ear, aligned with the card's left edge.
                IslandLogo(header: entry.header, origin: entry.origin, size: 15)
                    .padding(.leading, M.earHorizontal)
                    .frame(width: g.pill.width, height: g.notchHeight, alignment: .leading)
                    .offset(y: M.bezelOverflow)
                    .accessibilityHidden(true)
            }
            cardContent
                .padding(.top, M.bezelOverflow + g.topInset)
                .frame(width: g.cardWidth)
                .opacity(expanded ? 1 : 0)
                .offset(y: expanded || reduceMotion ? 0 : -14)
                .animation(reduceMotion ? nil : expanded ? .spring(response: 0.42, dampingFraction: 0.86).delay(0.05)
                                                        : .easeIn(duration: 0.12),
                           value: expanded)
                .allowsHitTesting(expanded)
                .accessibilityHidden(!expanded)
            if g.hasNotch {
                // Right ear on the open card: page dots for multiple alerts, or a compact status badge for one.
                Group {
                    if several {
                        CompletionPageDots(count: entries.count, titles: entries.map(\.title), presentation: presentation,
                                           activeColor: accent, maxWidth: g.cardEarWidth)
                    } else {
                        IslandStatusBadge(text: entry.header.badge,
                                          dotColor: choices.isEmpty ? Color(red: 0.188, green: 0.820, blue: 0.345) : .orange,
                                          textColor: choices.isEmpty ? .white.opacity(0.80) : .orange)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.trailing, M.earHorizontal)
                .frame(width: g.cardWidth, height: g.notchHeight, alignment: .trailing)
                .offset(y: M.bezelOverflow)
                .opacity(expanded ? 1 : 0)
                .animation(reduceMotion ? nil : expanded ? .easeOut(duration: 0.2).delay(0.08) : .easeIn(duration: 0.1),
                           value: expanded)
                .allowsHitTesting(expanded && several)
                .accessibilityHidden(!expanded || !several)
            }
        }
        .frame(width: g.canvas.width, height: g.canvas.height, alignment: .top)
        .contentShape(Rectangle())
        .background {
            IslandHoverTracker { hovered in
                isHovered = hovered
                expansionChanged(hovered || voiceOverEnabled, !reduceMotion)
            }
        }
        .onAppear {
            DispatchQueue.main.async { expansionChanged(isHovered || voiceOverEnabled, !reduceMotion) }
        }
        .onChange(of: voiceOverEnabled) { enabled in
            DispatchQueue.main.async { expansionChanged(isHovered || enabled, !reduceMotion) }
        }
    }

    // Glass and black always fill the whole card. The surface's mask alone
    // shapes the pill and the card, so the outline moves on one clock.
    private var cardSize: CGSize { CGSize(width: geometry.cardWidth, height: M.bezelOverflow + geometry.cardHeight) }

    /// The official SwiftUI Liquid Glass, sized to the card so its refracting
    /// edge sits on the card's bottom rim.
    @ViewBuilder
    private var islandGlass: some View {
        let shape = RoundedRectangle(cornerRadius: M.cornerRadius, style: .continuous)
        Group {
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(.clear, in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .accessibilityHidden(true)
    }

    /// Solid black where the panel meets the hardware notch, melting into the
    /// clear glass so only the card's rim reads as glass. The pill lies wholly
    /// inside the solid part.
    private var notchBlend: some View {
        let g = geometry
        let solid = M.bezelOverflow + g.topInset
        let height = M.bezelOverflow + g.cardHeight
        // One long, gentle fade from just above the last line to the bottom
        // edge; the tray sits inside it and the bottom keeps a faint tint.
        // Smoothstep keeps both ends flat, avoiding visible bands.
        let fadeStart = max(solid, solid + g.valueHeight - M.fadeOverlap) / height
        let floor = M.fadeEndOpacity
        let samples = 32
        let stops: [Gradient.Stop] = [.init(color: .black, location: 0)]
            + (0...samples).map { step in
                let u = Double(step) / Double(samples)
                let eased = 0.5 * u + 0.5 * u * u * (3 - 2 * u)
                return .init(color: .black.opacity(1 - (1 - floor) * eased),
                             location: fadeStart + (1 - fadeStart) * u)
            }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
        .frame(width: cardSize.width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: M.cornerRadius, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
        .padding(.trailing, geometry.hasNotch ? M.earTrailing : 12)
        .frame(height: geometry.hasNotch ? geometry.notchHeight : geometry.pill.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(several ? entry.header.name + ", \(entries.count) terminals" : entry.header.announcement)
        .accessibilityValue(entry.title)
    }

    private var cardContent: some View {
        VStack(spacing: 0) {
            Button(action: activate) {
                ZStack(alignment: .topLeading) {
                    CompletionAlertIslandCard(entry: entry, showsHeader: !geometry.hasNotch, showsStatus: !several,
                                              isQuestion: !choices.isEmpty)
                        .id(index)
                        .transition(.asymmetric(
                            insertion: .offset(x: 28 * presentation.direction).combined(with: .opacity),
                            removal: .offset(x: -28 * presentation.direction).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .clipped()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.header.announcement)
            .accessibilityValue(entry.summary.map { entry.title + ", " + $0 } ?? entry.title)
            .accessibilityHint(choices.isEmpty ? "Open terminal" : "Open automation")
            .help(choices.isEmpty ? "Open terminal" : "Open automation")
            // Outside the card's button, so a dot switches instead of opening.
            .overlay(alignment: .topTrailing) {
                if several && !geometry.hasNotch {
                    CompletionPageDots(count: entries.count, titles: entries.map(\.title), presentation: presentation,
                                       activeColor: accent)
                        .padding(.top, M.mediumTopPadding)
                        .padding(.trailing, M.earHorizontal)
                }
            }
            .frame(height: geometry.valueHeight, alignment: .top)

            trayControls
                .frame(maxWidth: .infinity)
                .frame(height: M.expandedTrayHeight, alignment: .bottom)
        }
    }

    private var trayControls: some View {
        HStack(spacing: 8) {
            if choices.isEmpty {
                Button(action: activate) {
                    HStack(spacing: 6) {
                        Image(systemName: "terminal")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Open Terminal")
                            .font(BananaTypeface.font(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(IslandFooterButtonStyle(role: .primary, fullWidth: true))
                .help("Open terminal")
                .accessibilityLabel("Open terminal")
            } else {
                ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                    Button { answer(index) } label: {
                        Text(verbatim: choice)
                            .font(BananaTypeface.font(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(IslandFooterButtonStyle(role: index == 0 ? .accent(accent) : .secondary, fullWidth: true))
                    .accessibilityLabel(choice)
                }
                Button(action: activate) {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(IslandFooterButtonStyle(role: .secondary, fullWidth: false))
                .help("Open automation")
                .accessibilityLabel("Open automation")
            }
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(IslandFooterButtonStyle(role: .secondary, fullWidth: false))
            .help(several ? "Dismiss all alerts" : "Dismiss alert")
            .accessibilityLabel(several ? "Dismiss all alerts" : "Dismiss alert")
        }
        .padding(.horizontal, M.earHorizontal)
    }
}

private struct CompletionAlertIslandCard: View {
    let entry: CompletionIslandView.Entry
    /// Off beside a notch, whose ears hold the logo and status/dots.
    var showsHeader = true
    /// Off when page dots take the status's place.
    var showsStatus = true
    var isQuestion = false
    private typealias M = CompletionIslandMetrics

    private var accentColor: Color { entry.origin.accent.map { Color(nsColor: $0) } ?? .orange }
    private var hasAccent: Bool { entry.origin.accent != nil }

    var body: some View {
        let hasMeta = entry.origin.hasMeta
        VStack(alignment: .leading, spacing: M.mediumLineSpacing) {
            if showsHeader {
                HStack(spacing: 6) {
                    IslandLogo(header: entry.header, origin: entry.origin, size: 13)
                    Text(verbatim: entry.header.name)
                        .font(BananaTypeface.font(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                    Spacer(minLength: 8)
                    IslandStatusBadge(text: entry.header.badge,
                                      dotColor: isQuestion ? .orange : Color(red: 0.188, green: 0.820, blue: 0.345),
                                      textColor: isQuestion ? .orange : .white.opacity(0.80))
                        .opacity(showsStatus ? 1 : 0)
                        .accessibilityHidden(!showsStatus)
                }
                .frame(height: M.headerHeight)
            }
            // Title + structured metadata, with the group's color bar scoped to this header block.
            VStack(alignment: .leading, spacing: M.titleToMetaSpacing) {
                Text(verbatim: entry.title)
                    .font(BananaTypeface.font(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if hasMeta {
                    metadataRow
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, hasAccent ? M.accentContentOffset : 0)
            .overlay(alignment: .leading) {
                if let accent = entry.origin.accent {
                    Capsule(style: .continuous)
                        .fill(Color(nsColor: accent))
                        .frame(width: M.accentBarWidth)
                        .padding(.vertical, 2)
                        .accessibilityHidden(true)
                }
            }
            Text(verbatim: entry.summary ?? "Check the terminal for the result")
                .font(BananaTypeface.font(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .lineSpacing(M.summaryLineSpacing)
                .lineLimit(entry.summary == nil ? 1 : hasMeta ? M.summaryLineLimit : M.summaryLineLimit + 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, hasAccent ? M.accentContentOffset : 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, M.earHorizontal)
        .padding(.top, M.mediumTopPadding)
        .padding(.bottom, M.mediumBottomGap)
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
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced)) // typography: system — a branch name; standalone checks compile this file without the terminal font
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
        .background { IslandButtonHoverTracker { hovered = $0 } }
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
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule().fill(color.opacity(0.92))
                        .frame(width: proxy.size.width * fraction)
                }
            }
        }
        .opacity(countdown == nil ? 0 : 1)
    }
}

/// Anchored capsule controls at the bottom of the card. Each button uses a dark
/// translucent wash + subtle rim so it stays crisp over any wallpaper behind the glass.
private struct IslandFooterButtonStyle: ButtonStyle {
    enum Role {
        case primary
        case secondary
        case accent(Color)
    }
    let role: Role
    let fullWidth: Bool

    func makeBody(configuration: Configuration) -> some View {
        IslandFooterButton(configuration: configuration, role: role, fullWidth: fullWidth)
    }
}

/// Hover state lives in a real view; ButtonStyle itself is not a stable state host.
private struct IslandFooterButton: View {
    let configuration: ButtonStyleConfiguration
    let role: IslandFooterButtonStyle.Role
    let fullWidth: Bool
    @State private var isHovered = false

    private var baseFill: Color {
        switch role {
        case .primary: return Color.black.opacity(isHovered ? 0.56 : 0.44)
        case .secondary: return Color.black.opacity(isHovered ? 0.48 : 0.32)
        case .accent(let color): return color.opacity(isHovered ? 0.96 : 0.84)
        }
    }

    private var whiteWash: Double {
        switch role {
        case .primary: return isHovered ? 0.18 : 0.11
        case .secondary: return isHovered ? 0.14 : 0.07
        case .accent: return isHovered ? 0.10 : 0.0
        }
    }

    private var borderOpacity: Double {
        switch role {
        case .primary: return isHovered ? 0.38 : 0.22
        case .secondary: return isHovered ? 0.30 : 0.14
        case .accent: return isHovered ? 0.42 : 0.26
        }
    }

    private var foregroundOpacity: Double {
        switch role {
        case .primary, .accent: return 1.0
        case .secondary: return isHovered ? 0.96 : 0.78
        }
    }

    var body: some View {
        let pressed = configuration.isPressed
        return configuration.label
            .foregroundStyle(Color.white.opacity(foregroundOpacity))
            .padding(.horizontal, fullWidth ? 12 : 0)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(minWidth: 32, minHeight: 32, maxHeight: 32)
            .background {
                Capsule(style: .continuous)
                    .fill(baseFill)
                    .overlay { Capsule(style: .continuous).fill(Color.white.opacity(whiteWash)) }
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(borderOpacity), lineWidth: isHovered ? 0.8 : 0.5)
                    }
            }
            .contentShape(Capsule(style: .continuous))
            .scaleEffect(pressed ? 0.97 : 1)
            .opacity(pressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .animation(.easeOut(duration: 0.10), value: pressed)
            .background { IslandButtonHoverTracker { isHovered = $0 } }
    }
}

/// Per-button hover for the non-key island. Unlike the island's tracker it
/// decides the initial state only after layout, from the real bounds, so a
/// freshly shown tray doesn't start with every button "hovered".
/// Hover that works in panels of an inactive app (the notch views never make the app active).
struct IslandButtonHoverTracker: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.changed = changed
        return view
    }

    func updateNSView(_ nsView: TrackingView, context: Context) { nsView.changed = changed }

    final class TrackingView: NSView {
        var changed: (Bool) -> Void = { _ in }
        private var area: NSTrackingArea?
        private var isInside = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let area = NSTrackingArea(rect: .zero,
                                      options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            self.area = area
            DispatchQueue.main.async { [weak self] in self?.syncWithPointer() }
        }

        private func syncWithPointer() {
            guard let window, !bounds.isEmpty else { return set(false) }
            let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            set(bounds.contains(point))
        }

        private func set(_ inside: Bool) {
            guard inside != isInside else { return }
            isInside = inside
            changed(inside)
        }

        override func mouseEntered(with event: NSEvent) { set(true) }
        override func mouseExited(with event: NSEvent) { set(false) }
        override func mouseMoved(with event: NSEvent) { syncWithPointer() }
    }
}

/// Track non-key panels on every display, including while another app is active.
private struct IslandHoverTracker: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.changed = changed
        return view
    }

    func updateNSView(_ nsView: TrackingView, context: Context) {
        nsView.changed = changed
    }

    final class TrackingView: NSView {
        var changed: (Bool) -> Void = { _ in }
        private var area: NSTrackingArea?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .enabledDuringMouseDrag],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            self.area = area
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // A newly presented panel may already be underneath the pointer.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                let point = self.convert(window.mouseLocationOutsideOfEventStream, from: nil)
                self.changed(self.visibleRect.contains(point))
            }
        }

        override func mouseEntered(with event: NSEvent) { changed(true) }
        override func mouseExited(with event: NSEvent) { changed(false) }
    }
}

/// Hosts the island at a fixed size and reveals part of it through a mask, so
/// opening and closing only animates the mask: the content never resizes or
/// moves while the window grows before an opening or shrinks after a close.
@MainActor
private final class CompletionIslandSurfaceView: NSView {
    private let host: NSView
    private let shape = CALayer()
    private let canvas: CGSize
    private var visible: CGSize
    private var radius: CGFloat
    /// Called with +1 or -1 for a two-finger swipe left or right.
    var swiped: (Int) -> Void = { _ in }
    private var swipe: CGFloat = 0
    private var swipeUsed = false

    init(frame: NSRect, rootView: CompletionIslandView, canvas: CGSize, visible: CGSize, cornerRadius: CGFloat) {
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        self.host = host
        self.canvas = canvas
        self.visible = visible
        self.radius = cornerRadius
        super.init(frame: frame)
        wantsLayer = true
        addSubview(host)
        shape.backgroundColor = NSColor.black.cgColor
        shape.cornerCurve = .continuous
        layer?.mask = shape
        place()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { false }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    /// Keeps the content centered under the top edge and the mask on the visible part.
    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.frame = NSRect(x: (bounds.width - canvas.width) / 2,
                            y: bounds.height + CompletionIslandMetrics.bezelOverflow - canvas.height,
                            width: canvas.width, height: canvas.height)
        shape.frame = maskRect(visible)
        shape.cornerRadius = radius
        CATransaction.commit()
    }

    /// Centered at the top; it extends above the window so only the bottom corners show.
    private func maskRect(_ size: CGSize) -> CGRect {
        CGRect(x: (bounds.width - size.width) / 2, y: bounds.height - size.height,
               width: size.width, height: size.height + CompletionIslandMetrics.bezelOverflow)
    }

    /// Opening springs out from the pill; closing tucks back quickly. Each
    /// starts from what is on screen, so a reversal midway never jumps.
    func setVisible(_ size: CGSize, cornerRadius: CGFloat, animated: Bool, completion: @escaping () -> Void) {
        let opening = size.width * size.height > visible.width * visible.height
        // Only the size on screen carries over: the window may have just grown,
        // and the last rendered position still sits in its old coordinates.
        let shown = shape.presentation() ?? shape
        let start = maskRect(CGSize(width: shown.bounds.width,
                                    height: shown.bounds.height - CompletionIslandMetrics.bezelOverflow))
        let from = (bounds: CGRect(origin: .zero, size: start.size),
                    position: CGPoint(x: start.midX, y: start.midY), radius: shown.cornerRadius)
        visible = size
        radius = cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        shape.frame = maskRect(size)
        shape.cornerRadius = cornerRadius
        if animated {
            shape.removeAllAnimations()
            // Opening reads like a menu dropping from the menu bar: the width
            // snaps out first, then the height falls on a slightly softer spring.
            // Closing pulls the bottom up into the notch.
            let to = (bounds: shape.bounds, position: shape.position)
            let changes: [(key: String, from: CGFloat, to: CGFloat, horizontal: Bool)] = [
                ("bounds.size.width", from.bounds.width, to.bounds.width, true),
                ("position.x", from.position.x, to.position.x, true),
                ("bounds.size.height", from.bounds.height, to.bounds.height, false),
                ("position.y", from.position.y, to.position.y, false),
                ("cornerRadius", from.radius, cornerRadius, false),
            ]
            for change in changes where change.from != change.to {
                let animation: CABasicAnimation
                if opening {
                    // Nearly critically damped: a soft settle without overshooting
                    // the window, which would clip the outline flat.
                    let spring = CASpringAnimation(keyPath: change.key)
                    spring.mass = 1
                    spring.stiffness = change.horizontal ? 420 : 230
                    spring.damping = change.horizontal ? 40 : 28
                    spring.duration = spring.settlingDuration
                    if !change.horizontal { spring.beginTime = CACurrentMediaTime() + 0.03; spring.fillMode = .backwards }
                    animation = spring
                } else {
                    animation = CABasicAnimation(keyPath: change.key)
                    animation.duration = change.horizontal ? 0.26 : 0.22
                    animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
                }
                animation.fromValue = change.from
                animation.toValue = change.to
                shape.add(animation, forKey: change.key)
            }
        }
        CATransaction.commit()
    }

    /// One page per trackpad swipe; momentum and mouse wheels are ignored.
    override func scrollWheel(with event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { swipe = 0; swipeUsed = false }
        guard !swipeUsed, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return }
        swipe += event.scrollingDeltaX
        if abs(swipe) > 36 {
            swipeUsed = true
            swiped(swipe < 0 ? 1 : -1)
        }
    }
}
