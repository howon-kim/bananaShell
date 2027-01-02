import Combine
import BananaUI
import SwiftUI
import AppKit
import QuartzCore

enum ProgramLogos {
    private final class CachedImage {
        let image: NSImage?
        init(_ image: NSImage?) { self.image = image }
    }
    private static let cache: NSCache<NSString, CachedImage> = {
        let cache = NSCache<NSString, CachedImage>()
        cache.countLimit = 400
        return cache
    }()
    private static let bundle: Bundle = {
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        return Bundle.main
        #endif
    }()

    static func image(named name: String) -> NSImage? {
        let key = name as NSString
        if let cached = cache.object(forKey: key) { return cached.image }
        // Load only icons the UI uses, and cache missing names for SF Symbol
        // fallbacks. NSCache can release decoded images under memory pressure.
        let image = bundle.url(forResource: name, withExtension: "svg", subdirectory: "ProgramLogos")
            .flatMap { NSImage(contentsOf: $0) }
        image?.isTemplate = true
        cache.setObject(CachedImage(image), forKey: key)
        return image
    }

    /// Every bundled logo by what it is for: general signs and AI tools in a chosen order, the rest by title.
    /// Logos in no list here are Tools.
    static let categories: [(title: String, logos: [String])] = {
        var rest = Set((bundle.urls(forResourcesWithExtension: "svg", subdirectory: "ProgramLogos") ?? [])
            .map { $0.deletingPathExtension().lastPathComponent })
        func take(_ names: String) -> [String] {
            names.split(whereSeparator: \.isWhitespace).map(String.init).filter { rest.remove($0) != nil }
        }
        func byTitle(_ names: [String]) -> [String] {
            names.sorted { title($0).localizedCaseInsensitiveCompare(title($1)) == .orderedAscending }
        }
        let ai = take("claude openai grok gemini cursor githubcopilot opencode amp cline goose kimi kiro mistral ollama openclaw openhands qwen codebuddy")
        let languages = take("bun dart deno dotnet elixir gcc go java julia kotlin lua node perl php python ruby rust scala swift typescript zig c cplusplus csharp fsharp clojure haskell erlang crystal nim ocaml fortran objectivec r solidity bash javascript wasm matlab vala")
        let web = take("angularjs astro django fastapi flask flutter hugo laravel nextjs nuxtjs rollup ruby_on_rails vite webpack react vuejs svelte solidjs qwik ember gatsby nestjs express fastify tailwindcss bootstrap sass html5 css3 jquery graphql threejs storybook electron tauri symfony spring phoenix wordpress drupal redux webflow woocommerce eleventy trpc ionic")
        let data = take("firebase influxdb jupyter mariadb mongodb mysql postgresql prisma redis sqlite supabase elasticsearch neo4j couchdb dynamodb rabbitmq kafka spark pandas numpy pytorch tensorflow keras opencv kaggle rstudio streamlit")
        let cloud = take("ansible argocd aws azure cloudflare consul digitalocean docker googlecloud helm heroku kubernetes netlify nomad packer podman pulumi railway terraform vagrant vault vercel nginx apache jenkins circleci githubactions bitbucket grafana prometheus rancher k3s openstack traefik sentry opentelemetry kibana")
        let general = take("""
            home office store factory school hospital bank warehouse briefcase folder archive inbox file notebook book bookmark clipboard calendar
            clock mail chat phone cellphone laptop monitor tablet watch television printer keyboard mouse headphones microphone speaker camera image
            video movie music palette brush pencil_sign ruler scissors code console api database server chip robot brain bug wrench
            hammer tools cog tune puzzle toolbox web cloud wifi lock key shield fingerprint cart cash credit_card wallet chart
            pie_chart tag gift receipt map compass map_pin car bus train subway airplane bicycle ship rocket earth star heart
            flag bell lightbulb fire flash target trophy crown diamond sun moon snowflake umbrella leaf tree flower water paw
            cat dog fish bird coffee food pizza cake beer apple_fruit gamepad dice cards basketball soccer dumbbell run meditation
            account team baby ghost alien skull emoticon flask_lab atom telescope microscope dna pill stethoscope newspaper translate anchor infinity
            cube
            """)
        return [("General", general), ("AI", ai), ("Languages", byTitle(languages)), ("Web", byTitle(web)), ("Data", byTitle(data)),
                ("Cloud", byTitle(cloud)), ("Tools", byTitle(Array(rest)))].filter { !$0.1.isEmpty }
    }()

    private static let titles = [
        "openai": "OpenAI Codex", "githubcopilot": "GitHub Copilot", "opencode": "OpenCode", "openclaw": "OpenClaw",
        "openhands": "OpenHands", "codebuddy": "CodeBuddy", "angularjs": "Angular", "argocd": "Argo CD", "aws": "AWS",
        "cmake": "CMake", "digitalocean": "DigitalOcean", "dotnet": ".NET", "eslint": "ESLint", "fastapi": "FastAPI",
        "gcc": "GCC", "github": "GitHub", "gitlab": "GitLab", "googlecloud": "Google Cloud", "influxdb": "InfluxDB",
        "mariadb": "MariaDB", "mongodb": "MongoDB", "mysql": "MySQL", "nextjs": "Next.js", "nixos": "NixOS",
        "node": "Node.js", "npm": "npm", "nuxtjs": "Nuxt", "php": "PHP", "pnpm": "pnpm", "postgresql": "PostgreSQL",
        "powershell": "PowerShell", "ruby_on_rails": "Ruby on Rails", "sqlite": "SQLite", "ssh": "SSH", "typescript": "TypeScript",
        "androidstudio": "Android Studio", "api": "API", "archlinux": "Arch Linux", "circleci": "CircleCI", "couchdb": "CouchDB",
        "cplusplus": "C++", "csharp": "C#", "css3": "CSS", "dna": "DNA", "dynamodb": "DynamoDB", "flask_lab": "Lab Flask",
        "fsharp": "F#", "gimp": "GIMP", "githubactions": "GitHub Actions", "graphql": "GraphQL", "html5": "HTML",
        "intellij": "IntelliJ IDEA", "javascript": "JavaScript", "jquery": "jQuery", "json": "JSON", "k3s": "K3s",
        "matlab": "MATLAB", "nestjs": "NestJS", "numpy": "NumPy", "objectivec": "Objective-C", "ocaml": "OCaml",
        "opencv": "OpenCV", "openstack": "OpenStack", "opentelemetry": "OpenTelemetry", "pandas": "pandas", "pencil_sign": "Pencil",
        "pycharm": "PyCharm", "pytorch": "PyTorch", "rabbitmq": "RabbitMQ", "redhat": "Red Hat", "ros": "ROS",
        "rstudio": "RStudio", "solidjs": "SolidJS", "sonarqube": "SonarQube", "sublime": "Sublime Text",
        "tailwindcss": "Tailwind CSS", "tensorflow": "TensorFlow", "threejs": "Three.js", "trpc": "tRPC",
        "unrealengine": "Unreal Engine", "vscode": "VS Code", "vuejs": "Vue", "wasm": "WebAssembly",
        "webstorm": "WebStorm", "woocommerce": "WooCommerce", "wordpress": "WordPress"
    ]
    static func title(_ name: String) -> String { titles[name] ?? name.replacingOccurrences(of: "_", with: " ").capitalized }
}

/// A program's logo in the current foreground color; nothing when it is not bundled.
struct ProgramLogo: View {
    let name: String
    let size: CGFloat
    var body: some View {
        if let image = ProgramLogos.image(named: name) {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                .frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

struct TabActivity: Identifiable, Equatable {
    let id: Int
    let shortcutSlot: Int
    let programIcon: String?
    let name: String
    let status: String
    let directory: String
    @ViewBuilder func icon(fallback: String, size: CGFloat) -> some View {
        if let programIcon, let image = ProgramLogos.image(named: programIcon) {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: programIcon == "network" || programIcon == "pencil" ? programIcon! : fallback)
        }
    }

    private var titlePath: Substring? {
        var path = name[...]
        if let colon = path.firstIndex(of: ":"), path[..<colon].contains("@") {
            path = path[path.index(after: colon)...]
        }
        guard path == "~" || path.hasPrefix("~/") || path.hasPrefix("/") else { return nil }
        return path
    }

    /// The title without a leading status mark such as Claude Code's "✳ " or its
    /// spinner: the tab's icon already says which program is running.
    var displayName: String {
        let trimmed = name.drop { !$0.isLetter && !$0.isNumber && !"~/[(<".contains($0) }
        return trimmed.isEmpty || trimmed.count == name.count || !name[..<trimmed.startIndex].contains(" ")
            ? name : String(trimmed)
    }

    /// The last folder of the terminal's directory, usually the project's name.
    var projectName: String? {
        var path = directory
        if path.hasPrefix("Started in: ") { path.removeFirst("Started in: ".count) }
        guard !path.isEmpty else { return nil }
        let folder = path == "/" ? "/" : path.split(separator: "/").last.map(String.init) ?? path
        return folder == displayName ? nil : folder
    }

    /// The title, or only the project's folder when the whole title does not fit.
    @ViewBuilder func fittingTitle(selected: Bool) -> some View {
        if titlePath == nil, let projectName {
            ViewThatFits(in: .horizontal) {
                titleLabel(selected: selected).fixedSize()
                Text(verbatim: projectName).font(TabTypography.path(size: 12))
            }
        } else {
            titleLabel(selected: selected)
        }
    }

    /// The text the tab shows: its title, or the last folder of a title that is a path.
    var label: String {
        guard let path = titlePath else { return displayName }
        return path.split(separator: "/").last.map(String.init) ?? "/"
    }

    func titleLabel(selected: Bool) -> Text {
        Text(verbatim: label)
            .font(titlePath == nil ? TabTypography.Style.title(selected: selected).font : TabTypography.path(size: 12))
            .kerning(titlePath == nil ? TabTypography.Style.title(selected: selected).kerning : 0)
    }
    let busy: Bool
    /// An AI program working on a reply, rather than waiting for the user.
    var working = false
    let limits: [String]
    var resources: ProcessResources? = nil
    /// The same reading, counted toward the group's total. Nil when that readout is off.
    var groupResources: ProcessResources? = nil
    var branch: String? = nil
    /// Its shell's process, whose tree the usage menu lists.
    var pid: pid_t? = nil

    /// Its folder, without the note that it has not been reported yet.
    var path: String {
        directory.hasPrefix("Started in: ") ? String(directory.dropFirst("Started in: ".count)) : directory
    }

    /// Leaf folder name when it adds context beyond both the tab's title and its group's name.
    func distinctFolder(inGroup groupTitle: String?) -> String? {
        let clean = path
        guard !clean.isEmpty else { return nil }
        let leaf = clean == "/" ? "/" : clean.split(separator: "/").last.map(String.init) ?? clean
        if clean.caseInsensitiveCompare(label) == .orderedSame
            || clean.caseInsensitiveCompare(displayName) == .orderedSame
            || leaf.caseInsensitiveCompare(label) == .orderedSame { return nil }
        if let groupTitle, !groupTitle.isEmpty,
           leaf.caseInsensitiveCompare(groupTitle) == .orderedSame { return nil }
        return leaf
    }

    /// Resource use for the card header: while a task runs, or when background work is busy.
    /// Everything known about the terminal, for a tooltip.
    var details: String {
        ([name, directory, status] + limits + [resources?.detail].compactMap { $0 })
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var resourceSummary: String? {
        guard let resources, busy || resources.isNotable else { return nil }
        return resources.summary
    }
}

enum NavigationModifier: String, CaseIterable {
    case control, option, command
    var symbol: String {
        switch self { case .control: return "⌃"; case .option: return "⌥"; case .command: return "⌘" }
    }
    var flags: NSEvent.ModifierFlags {
        switch self { case .control: return .control; case .option: return .option; case .command: return .command }
    }
}

enum ShortcutScope: String, CaseIterable {
    case group = "Group", page = "Page", terminal = "Terminal"
    var icon: String {
        switch self { case .group: return "folder"; case .page: return "rectangle.grid.2x2"; case .terminal: return "terminal" }
    }
}

final class NavigationKeys: ObservableObject {
    static let shared = NavigationKeys()
    private static let defaults: [ShortcutScope: NavigationModifier] = [.group: .control, .page: .option, .terminal: .command]
    private let storage: UserDefaults
    @Published private var assignments = defaults
    init(storage: UserDefaults = .standard) {
        self.storage = storage
        if let saved = storage.dictionary(forKey: "navigationModifiers") as? [String: String] {
            let pairs = ShortcutScope.allCases.compactMap { scope in
                saved[scope.rawValue].flatMap(NavigationModifier.init).map { (scope, $0) }
            }
            if Set(pairs.map { $0.1 }).count == ShortcutScope.allCases.count { assignments = Dictionary(uniqueKeysWithValues: pairs) }
        }
    }
    func modifier(_ scope: ShortcutScope) -> NavigationModifier { assignments[scope]! }
    func owner(_ modifier: NavigationModifier) -> ShortcutScope { assignments.first { $0.value == modifier }!.key }
    var isDefault: Bool { assignments == Self.defaults }
    func assign(_ modifier: NavigationModifier, to scope: ShortcutScope) {
        var next = assignments
        next[owner(modifier)] = assignments[scope]
        next[scope] = modifier
        save(next)
    }
    func reset() { save(Self.defaults) }
    private func save(_ next: [ShortcutScope: NavigationModifier]) {
        assignments = next
        storage.set(Dictionary(uniqueKeysWithValues: next.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: "navigationModifiers")
        MainActor.assumeIsolated {
            for item in MainMenu.items("selectTab:") {
                item.keyEquivalentModifierMask = modifier(.terminal).flags
            }
        }
    }
}

enum GridTabKind {
    case group, page

    var shortcutPrefix: String { NavigationKeys.shared.modifier(self == .group ? .group : .page).symbol }

    func shortcut(at index: Int) -> String? {
        (0..<10).contains(index) ? shortcutPrefix + String((index + 1) % 10) : nil
    }

    func hint(at index: Int) -> String {
        shortcut(at: index).map { " (" + $0 + ")" } ?? ""
    }
}

private struct TabShortcutLabel: View {
    let keys: String
    var body: some View {
        Text(verbatim: keys).tabTypography(.shortcut)
            .foregroundStyle(.secondary).fixedSize()
    }
}

enum GridTabTarget {
    case index(Int), step(Int)
}

final class WorkspaceState: ObservableObject {
    let id = UUID()
    @Published var titleDirectory = ""
    @Published var tabColor = shellSurface
    let focusActivityTerminal = PassthroughSubject<Int, Never>()
    @Published var activityBoards = ActivityBoards() {
        didSet {
            // When every page shows one terminal, number the whole group;
            // otherwise numbers follow the current page.
            let board = activityBoards.current
            visibleTerminalSlots = board.isAllSingle ? board.slots : Array(board.visibleSlots)
            terminalPositions = Dictionary(visibleTerminalSlots.enumerated().map { ($0.element, $0.offset) },
                                           uniquingKeysWith: { first, _ in first })
        }
    }
    @Published var activityTerminal: Int?
    /// The terminal with the keyboard on the Dashboard.
    @Published var dashboardTerminal: UUID?
    /// Terminals picked with ⌘-click. Typing in one of them types in all of them.
    @Published private(set) var selectedTerminals: Set<Int> = []

    /// ⌘-click: adds a terminal to the selection or takes it out. The first one
    /// joins the terminal already being typed in.
    func toggleSelection(_ id: Int) {
        var selection = selectedTerminals
        if selection.contains(id) {
            selection.remove(id)
            if selection.count < 2 { selection = [] }
        } else {
            if selection.isEmpty {
                if case .shell(let current) = selected { selection.insert(current) }
                else if let activityTerminal { selection.insert(activityTerminal) }
            }
            selection.insert(id)
        }
        selectedTerminals = selection
    }
    func selectTerminals(_ ids: [Int]) { selectedTerminals = ids.count > 1 ? Set(ids) : [] }
    func clearSelection() { if !selectedTerminals.isEmpty { selectedTerminals = [] } }
    /// A plain click on a terminal that is not selected ends the selection.
    func clickOutsideSelection(_ id: Int) { if !selectedTerminals.contains(id) { clearSelection() } }
    @Published var selected: WorkspaceTab = .keys
    /// The terminal bar stays out of the way until the pointer is on a group
    /// name, on the bar itself, or a tab is being dragged.
    @Published var hoveredGroupTab: Int?
    @Published var hoveringTerminalBar = false
    private var groupTabUnhover: DispatchWorkItem?
    /// How long a group tab keeps its hover controls after the pointer leaves.
    static let groupTabHoverGrace: TimeInterval = 0.6

    /// Marks a group tab hovered at once; clears it only after a grace period,
    /// so the controls inside the tab don't vanish the moment the pointer slips off.
    func groupTabHover(_ id: Int, inside: Bool) {
        groupTabUnhover?.cancel()
        groupTabUnhover = nil
        if inside {
            withAnimation(.easeOut(duration: 0.12)) { hoveredGroupTab = id }
            return
        }
        guard hoveredGroupTab == id else { return }
        let clear = DispatchWorkItem { [weak self] in
            guard let self, self.hoveredGroupTab == id else { return }
            self.groupTabUnhover = nil
            withAnimation(.easeOut(duration: 0.12)) { self.hoveredGroupTab = nil }
        }
        groupTabUnhover = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.groupTabHoverGrace, execute: clear)
    }
    /// Selected group tabs that have shown their controls during this hover of the
    /// row. The selected one keeps them until the pointer leaves the row. Other
    /// tabs do not keep the space.
    @Published var heldGroupControls: Set<Int> = []
    private var groupRowUnhover: DispatchWorkItem?

    /// Lets the tabs shrink back once the pointer has left the whole row.
    func groupRowHover(inside: Bool) {
        groupRowUnhover?.cancel()
        groupRowUnhover = nil
        guard !inside else { return }
        let clear = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.groupRowUnhover = nil
            guard !self.heldGroupControls.isEmpty else { return }
            withAnimation(.easeOut(duration: 0.12)) { self.heldGroupControls = [] }
        }
        groupRowUnhover = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.groupTabHoverGrace, execute: clear)
    }
    @Published var draggingWorkspaceItem = false

    /// How wide the vertical tabs are in this window; every window takes the saved width once a drag ends.
    @Published var tabsWidth = VerticalTabs.fitted(UserDefaults.standard.verticalTabsWidth)
    var slimTabs: Bool { tabsWidth < VerticalTabs.narrowest }
    /// The group whose terminals float beside the slim tabs.
    @Published private(set) var flyoutGroup: Int?
    /// What lies under the floating list must not react to the pointer.
    @Published var pointerOnFlyout = false
    private var flyoutChange: DispatchWorkItem?

    /// Opens a group's list after a moment, so passing over the tabs does not, and
    /// switches at once between groups. Nil closes it, unless the pointer comes back.
    func showFlyout(_ group: Int?) {
        flyoutChange?.cancel()
        flyoutChange = nil
        guard group != flyoutGroup else { return }
        if group != nil, flyoutGroup != nil { flyoutGroup = group; return }
        let change = DispatchWorkItem { [weak self] in
            self?.flyoutChange = nil
            self?.flyoutGroup = group
        }
        flyoutChange = change
        DispatchQueue.main.asyncAfter(deadline: .now() + (group == nil ? 0.25 : 0.10), execute: change)
    }

    func closeFlyout() {
        flyoutChange?.cancel()
        flyoutChange = nil
        if flyoutGroup != nil { flyoutGroup = nil }
        if pointerOnFlyout { pointerOnFlyout = false }
    }
    @Published var tabs: [TabActivity] = [] {
        didSet {
            tabsBySlot = Dictionary(tabs.map { ($0.shortcutSlot, $0) }, uniquingKeysWith: { first, _ in first })
            tabsByID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // Closed terminals and those moved to another window leave the selection.
            if selectedTerminals.contains(where: { tabsByID[$0] == nil }) {
                selectTerminals(selectedTerminals.filter { tabsByID[$0] != nil })
            }
        }
    }
    /// Alerts the user has not looked at yet, by terminal. The Dock badge leaves out
    /// replies that came while background work was still running.
    @Published var unseenAlerts: [Int: Int] = [:]
    func hasUnseenAlerts(_ id: Int) -> Bool { (unseenAlerts[id] ?? 0) > 0 }
    /// What VoiceOver says for a terminal's red outline; empty without alerts.
    func alertLabel(for id: Int) -> String { hasUnseenAlerts(id) ? AlertCountBadge.label(unseenAlerts[id] ?? 0) : "" }
    func unseenAlerts(in board: ActivityBoard) -> Int { unseenAlerts(in: board.slots) }
    func unseenAlerts(in slots: some Sequence<Int>) -> Int {
        slots.reduce(0) { $0 + (tab(slot: $1).flatMap { unseenAlerts[$0.id] } ?? 0) }
    }
    private var tabsBySlot: [Int: TabActivity] = [:]
    private var tabsByID: [Int: TabActivity] = [:]
    private var visibleTerminalSlots: [Int] = []
    private var terminalPositions: [Int: Int] = [:]
    func tab(slot: Int) -> TabActivity? { tabsBySlot[slot] }
    func tab(id: Int) -> TabActivity? { tabsByID[id] }

    // Stored slots identify sessions; keyboard numbers identify positions in
    // the current page (the whole group in the one-terminal layout). Both
    // dispatch and visible key hints use this mapping.
    func terminal(at position: Int) -> TabActivity? {
        guard visibleTerminalSlots.indices.contains(position) else { return nil }
        return tab(slot: visibleTerminalSlots[position])
    }
    func terminalShortcutIndex(for slot: Int) -> Int? { terminalPositions[slot] }

    // MARK: The title bar beside the vertical tabs

    private var shownTerminals: [TabActivity] {
        switch selected {
        case .shell(let id): return [tab(id: id)].compactMap { $0 }
        case .activity: return activityBoards.current.visibleSlots.compactMap { tab(slot: $0) }
        default: return []
        }
    }
    /// The terminal the title bar describes: the one being typed in, or the first one shown.
    var titleTerminal: TabActivity? {
        let shown = shownTerminals
        return shown.first { $0.id == activityTerminal } ?? shown.first
    }
    /// Every terminal shown with plan limits has the same ones, so the title bar alone shows them.
    var sharesLimits: Bool {
        let limits = shownTerminals.map { ClaudeLimits.remaining($0.limits) }.filter { !$0.isEmpty }
        return limits.dropFirst().allSatisfy { $0.map(\.period) == limits[0].map(\.period) && $0.map(\.label) == limits[0].map(\.label) }
    }
    /// Every terminal shown in a repository is in the same folder and branch.
    var sharesBranch: Bool {
        let tabs = shownTerminals.filter { $0.branch?.isEmpty == false }
        return tabs.dropFirst().allSatisfy { $0.branch == tabs[0].branch && $0.path == tabs[0].path }
    }
    /// The terminal whose limits the title bar shows. Limits that differ stay on their
    /// terminals too, and are never shown for a terminal without any.
    var titleLimitsTerminal: TabActivity? {
        if let terminal = titleTerminal, !terminal.limits.isEmpty { return terminal }
        return sharesLimits ? shownTerminals.first { !$0.limits.isEmpty } : nil
    }
    var titleBranchTerminal: TabActivity? {
        if let terminal = titleTerminal, terminal.branch?.isEmpty == false { return terminal }
        return sharesBranch ? shownTerminals.first { $0.branch?.isEmpty == false } : nil
    }

    /// The current group is one of the app's pages, and the window shows it.
    var showsGroupPage: Bool { activityBoards.current.appPage.map { $0.tab == selected } ?? false }

    func navigate(_ kind: GridTabKind, to target: GridTabTarget) -> Bool {
        let groups = activityBoards.boards
        let board = activityBoards.current
        if kind == .page && (!selected.showsTerminals || board.pageCount < 2) { return false }
        let count = kind == .group ? groups.count : board.pageCount
        let index: Int
        switch target {
        case .index(let position):
            guard kind == .group else { index = position; break }
            // Digits follow the numbers on the tabs, which skip app pages.
            let numbered = activityBoards.numbered
            guard numbered.indices.contains(position),
                  let found = groups.firstIndex(where: { $0.id == numbered[position].id }) else { return false }
            index = found
        case .step(let delta):
            let current = kind == .group ? (groups.firstIndex { $0.id == board.id } ?? 0) : board.page
            index = (current + delta + count) % count
        }
        guard (0..<count).contains(index) else { return false }
        activityTerminal = nil
        switch kind {
        case .group: activityBoards.select(groups[index].id)
        case .page: activityBoards.setPage(index)
        }
        return true
    }
}

enum WorkspaceTab: Hashable {
    case dashboard, keys, activity, themes, extensions, settings, shell(Int)

    var showsTerminals: Bool {
        switch self {
        case .activity, .shell: return true
        default: return false
        }
    }
}

extension AppPage {
    var tab: WorkspaceTab {
        switch self {
        case .dashboard: return .dashboard
        case .keys: return .keys
        case .themes: return .themes
        case .extensions: return .extensions
        case .settings: return .settings
        }
    }
}

let sessionAccent = Color.accentColor

enum WorkspaceTabMetrics {
    static let height: CGFloat = 28
    static let trayPadding: CGFloat = 3
    static let trayHeight: CGFloat = height + trayPadding * 2
}

enum SurfaceRadius {
    static let control: CGFloat = 5
    static let tab: CGFloat = 7
    static let tile: CGFloat = 9
    static let panel: CGFloat = 12

    /// The system's window corner radius, read once from a window styled like the
    /// workspace window: 16 on macOS 26 and later, 10 before.
    @MainActor static let window: CGFloat = {
        let probe = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                             backing: .buffered, defer: true)
        probe.isReleasedWhenClosed = false
        probe.toolbarStyle = .unifiedCompact
        let key = "_cornerRadius"
        if probe.responds(to: NSSelectorFromString(key)), let radius = probe.value(forKey: key) as? CGFloat,
           radius > 0, radius < 64 { return radius }
        if #available(macOS 26, *) { return 16 }
        return 10
    }()

    /// Floating spatial terminal cards use a generous continuous radius (14 on macOS 26+, 10 before).
    @MainActor static var terminalCard: CGFloat { max(10, min(14, window - 2)) }
}

enum TabMotion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var lift: Animation? { reduced ? nil : .easeOut(duration: 0.12) }
    static var hover: Animation? { reduced ? nil : .easeOut(duration: 0.14) }
    static var settle: Animation? { reduced ? nil : .spring(response: 0.28, dampingFraction: 0.90) }
    /// Tabs making room for a dragged one, as in bananaCal's page editor.
    static var reflow: Animation? { reduced ? nil : .spring(response: 0.28, dampingFraction: 0.84) }
    /// A terminal leaves the Dashboard upwards, like a sent message, and a finished one rises into it.
    static var dismissal: Animation? { reduced ? .easeOut(duration: 0.2) : .spring(response: 0.46, dampingFraction: 0.86) }
    static var dashboardTile: AnyTransition {
        reduced ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 28)),
                                         removal: .opacity.combined(with: .offset(y: -90)))
    }
    static var insertion: AnyTransition {
        reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.97))
    }
}

private struct TabInsertionMarker: View {
    var body: some View {
        Capsule().fill(sessionAccent).frame(width: 2, height: 20)
            .shadow(color: sessionAccent.opacity(0.24), radius: 3)
            .allowsHitTesting(false)
    }
}

private struct TabDragSource: ViewModifier {
    let lifted: Bool
    func body(content: Content) -> some View {
        content.opacity(lifted ? 0.38 : 1)
            .overlay(RoundedRectangle(cornerRadius: SurfaceRadius.tab)
                .strokeBorder(Color.primary.opacity(lifted ? 0.15 : 0), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .allowsHitTesting(false))
            .animation(TabMotion.lift, value: lifted)
    }
}

// Follow the pointer directly; only lift, landing and cancellation animate.
// Retain the panel through landing even if a drop removes its source view.
private final class TabDragPreview {
    private let panel: NSPanel
    private let sourceFrame: NSRect
    private let grabOffset: NSPoint

    init(title: String, icon: String, count: Int, source: NSView, grabPoint: NSPoint) {
        let originalFrame = source.window?.convertToScreen(source.convert(source.bounds, to: nil)) ?? .zero
        let face = HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(sessionAccent)
            Text(verbatim: title).tabTypography(.title(selected: true)).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: 180, alignment: .leading)
            if count > 1 {
                Text(verbatim: String(count)).tabTypography(.badge)
                    .monospacedDigit().padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.white.opacity(0.10), in: Capsule())
            }
        }.foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 7)
            .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: SurfaceRadius.tile))
            .overlay(RoundedRectangle(cornerRadius: SurfaceRadius.tile).strokeBorder(sessionAccent.opacity(0.45)))
        let host = NSHostingView(rootView: face)
        let size = host.fittingSize
        let offset = NSPoint(x: min(max(grabPoint.x - originalFrame.minX, 18), max(18, size.width - 18)), y: size.height / 2)
        grabOffset = offset
        sourceFrame = NSRect(origin: NSPoint(x: grabPoint.x - offset.x, y: grabPoint.y - offset.y), size: size)
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.contentView = host
        panel.alphaValue = 0
    }

    func follow(_ point: NSPoint) {
        panel.setFrameOrigin(NSPoint(x: point.x - grabOffset.x, y: point.y - grabOffset.y))
        guard !panel.isVisible else { return }
        panel.orderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = TabMotion.reduced ? 0 : 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    func finish(accepted: Bool, at target: NSRect? = nil) {
        let destination = accepted ? target : sourceFrame
        let panel = self.panel
        NSAnimationContext.runAnimationGroup { context in
            context.duration = TabMotion.reduced ? 0 : (accepted ? 0.16 : 0.20)
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            if !TabMotion.reduced, let destination {
                panel.animator().setFrameOrigin(NSPoint(x: destination.midX - panel.frame.width / 2,
                                                        y: destination.midY - panel.frame.height / 2))
            }
            panel.animator().alphaValue = 0
        } completionHandler: { panel.orderOut(nil) }
    }

    func discard() { panel.orderOut(nil) }
}

/// Floating translucent capsule tray grouping related titlebar controls
/// (workspace group tabs on the left, utility actions on the right).
private struct CapsuleTray: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(WorkspaceTabMetrics.trayPadding)
            .background(Color.primary.opacity(0.075), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1).allowsHitTesting(false))
            .clipShape(Capsule())
    }
}

private struct GroupDockWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

/// The one look for every tab in the top bar: an elevated capsule pill when selected,
/// a soft capsule highlight on hover, and quiet bare text at rest.
private struct TabFace: ViewModifier {
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func body(content: Content) -> some View {
        let fill = selected ? 0.145 : hovered && isEnabled ? 0.085 : 0
        return content
            .foregroundStyle(selected ? Color.primary : Color.primary.opacity(hovered && isEnabled ? 0.94 : 0.72))
            .background(Color.primary.opacity(fill), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(selected ? 0.17 : 0), lineWidth: 1).allowsHitTesting(false))
            .shadow(color: selected ? Color.black.opacity(0.24) : .clear, radius: 1.5, y: 1)
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(TabMotion.hover, value: hovered)
    }
}

private extension View {
    func capsuleTray() -> some View { modifier(CapsuleTray()) }
    func tabFace(selected: Bool) -> some View { modifier(TabFace(selected: selected)) }
}

enum BrowserTabMetrics {
    /// Floating capsule pill height inside the terminal tab strip.
    static let height: CGFloat = 26
    /// Every terminal tab is this wide; long titles truncate cleanly.
    static let width: CGFloat = 190
}

/// Soft capsule pill for terminal tabs on the unified top bar surface.
private struct BrowserTabFace: ViewModifier {
    let selected: Bool
    @State private var hovered = false

    func body(content: Content) -> some View {
        let fill = selected ? 0.135 : hovered ? 0.065 : 0
        return content
            .foregroundStyle(selected ? Color.primary : Color.primary.opacity(hovered ? 0.84 : 0.56))
            .background(Color.primary.opacity(fill), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(selected ? 0.15 : 0), lineWidth: 1).allowsHitTesting(false))
            .shadow(color: selected ? Color.black.opacity(0.20) : .clear, radius: 1.5, y: 1)
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(TabMotion.hover, value: hovered)
    }
}

private extension View {
    func browserTabFace(selected: Bool) -> some View {
        modifier(BrowserTabFace(selected: selected))
    }
}

/// The close button inside a page's capsule label.
private struct PageCloseIcon: View {
    @State private var hovered = false
    var body: some View {
        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            .frame(width: 15, height: 15)
            .background(Color.primary.opacity(hovered ? 0.14 : 0), in: Circle())
            .contentShape(Circle())
            .onHover { hovered = $0 }
    }
}

/// Modifier keys held right now, so shortcut hints show only while they're useful.
@MainActor
final class HeldModifiers: ObservableObject {
    static let shared = HeldModifiers()
    @Published private(set) var flags: NSEvent.ModifierFlags = []
    private var monitor: Any?
    private var resign: NSObjectProtocol?

    private init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            return event
        }
        // A key released in another app never reports here.
        resign = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                        object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flags = [] }
        }
    }

    func holds(_ modifier: NavigationModifier) -> Bool { flags.contains(modifier.flags) }

    /// Holding the terminals' modifier shows every shortcut; the groups' and pages' show their own.
    func showsHints(for scope: ShortcutScope) -> Bool {
        holds(NavigationKeys.shared.modifier(scope)) || holds(NavigationKeys.shared.modifier(.terminal))
    }
}

/// The app icon's symbol (the peel prompt and cursor), for the title bar.
private let appSymbol: NSImage? = Bundle.main.image(forResource: "TitleSymbol")

/// Asks before closing a page or group, until the user turns the question off
/// in the alert or in Settings.
@MainActor enum CloseConfirmation {
    case page, group

    nonisolated static let pageKey = "confirmClosingPage"
    nonisolated static let groupKey = "confirmClosingGroup"
    private var key: String { self == .page ? Self.pageKey : Self.groupKey }

    func ask(_ title: String, message: String, close: @escaping () -> Void) {
        guard UserDefaults.standard.object(forKey: key) as? Bool ?? true else { close(); return }
        let alert = alert(title, message: message)
        let finish: (NSApplication.ModalResponse) -> Void = { [self] response in
            guard response == .alertFirstButtonReturn else { return }
            // Cancelling leaves the question on, even with the box checked.
            if alert.suppressionButton?.state == .on { UserDefaults.standard.set(false, forKey: key) }
            close()
        }
        // A click in an inactive app can arrive before it has a key window.
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.currentEvent?.window else {
            finish(alert.runModal())
            return
        }
        guard window.attachedSheet == nil else { return }
        alert.beginSheetModal(for: window, completionHandler: finish)
    }

    private func alert(_ title: String, message: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: self == .page ? "Close Page" : "Close Group").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        return alert
    }
}

/// New alerts the user has not looked at, on a group or a page. The terminal they
/// came from gets a red outline instead of a count.
struct AlertCountBadge: View {
    static let outline = Color.red.opacity(0.85)
    let count: Int

    static func label(_ count: Int) -> String { count == 1 ? "1 new alert" : "\(count) new alerts" }

    var body: some View {
        Text(verbatim: count > 99 ? "99+" : String(count))
            .tabTypography(.badge).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 5).frame(minWidth: 15, minHeight: 15)
            .background(Color.red, in: Capsule())
            .fixedSize().layoutPriority(1)
            .accessibilityLabel(Self.label(count))
    }
}

/// Groups and terminals in a sidebar instead of along the top.
enum VerticalTabs {
    static let key = "verticalTabs"
    static let width: CGFloat = 244
    static let rowHeight: CGFloat = 28
    static let pageHeight: CGFloat = 22
    /// Only the groups' icons. The list narrower than `narrowest` turns into this.
    static let slimWidth: CGFloat = 56
    static let narrowest: CGFloat = 180
    static let widest: CGFloat = 420
    /// Dragged narrower than this, the tabs turn slim; wider again, they come back.
    private static let slimBelow: CGFloat = 140
    /// The floating list beside the slim tabs, and the gap before it.
    static let flyoutWidth: CGFloat = 236
    static let flyoutGap: CGFloat = 6

    /// A width the tabs can have, nearest to where the edge was dragged.
    static func fitted(_ width: CGFloat) -> CGFloat {
        width < slimBelow ? slimWidth : min(max(width, narrowest), widest)
    }

    static func toggle() { UserDefaults.standard.verticalTabs.toggle() }
}

extension UserDefaults {
    /// Named as its key, so changes to it can be observed.
    @objc dynamic var verticalTabs: Bool {
        get { bool(forKey: VerticalTabs.key) }
        set { set(newValue, forKey: VerticalTabs.key) }
    }
    @objc dynamic var verticalTabsWidth: Double {
        get { object(forKey: "verticalTabsWidth") == nil ? VerticalTabs.width : double(forKey: "verticalTabsWidth") }
        set { set(newValue, forKey: "verticalTabsWidth") }
    }
}

/// A window with its tabs along the top or down the side, drawn with the rounded
/// corners and light line of the tabs around it.
private struct TabPlacementIcon: View {
    let sidebar: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(lineWidth: 1.2)
            .overlay(alignment: sidebar ? .leading : .top) {
                Capsule()
                    .frame(width: sidebar ? 2.5 : nil, height: sidebar ? nil : 2.5)
                    .padding(3)
            }
            .frame(width: 16, height: 13)
    }
}

/// Switches between the two places for tabs. The icon shows where they will go.
/// A round tray of its own, the same as the one that holds the groups.
private struct TabPlacementButton: View {
    let vertical: Bool

    var body: some View {
        let title = vertical ? "Show Tabs Along the Top" : "Show Tabs in a Sidebar"
        Button { VerticalTabs.toggle() } label: {
            TabPlacementIcon(sidebar: !vertical)
                .foregroundStyle(Color.primary.opacity(0.72))
                .frame(width: WorkspaceTabMetrics.height, height: WorkspaceTabMetrics.height)
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: WorkspaceTabMetrics.height / 2))
        .capsuleTray()
        .help(title).accessibilityLabel(title)
    }

    static let width = WorkspaceTabMetrics.trayHeight
}

/// Opens the Dashboard from the top of the sidebar, and goes back from it.
private struct HomeButton: View {
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let title = selected ? "Back to Terminals" : "Dashboard"
        Button(action: action) {
            Image(systemName: selected ? "house.fill" : "house").font(.system(size: 12, weight: .medium))
                .foregroundStyle(selected ? sessionAccent : Color.primary.opacity(0.72))
                .frame(width: WorkspaceTabMetrics.height, height: WorkspaceTabMetrics.height)
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: WorkspaceTabMetrics.height / 2))
        .capsuleTray()
        .help(title).accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Reports how far a view is from its window's left edge, which the title bar
/// changes when it makes room for the window buttons.
private struct WindowLeadingReader: NSViewRepresentable {
    let changed: (CGFloat) -> Void

    final class Reader: NSView {
        var changed: ((CGFloat) -> Void)?
        private var last: CGFloat?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); report() }
        override func layout() { super.layout(); report() }
        func report() {
            guard window != nil else { return }
            let x = convert(bounds, to: nil).minX
            guard x != last else { return }
            last = x
            DispatchQueue.main.async { [weak self] in self?.changed?(x) }
        }
    }

    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ view: Reader, context: Context) { view.changed = changed; view.report() }
}

/// The groups: along the title bar, or as a tree with their terminals in the sidebar.
/// With the tree showing, the title bar names the current group.
struct FavoriteTabs: View {
    enum Placement { case titleBar, sidebar }
    var placement = Placement.titleBar
    @AppStorage(VerticalTabs.key) private var vertical = false
    @ObservedObject private var held = HeldModifiers.shared
    @ObservedObject private var drag = WorkspaceTabDrag.shared
    @ObservedObject private var navigationKeys = NavigationKeys.shared
    @ObservedObject var state: WorkspaceState
    @ObservedObject private var themes = ThemeStore.shared
    let select: (WorkspaceTab) -> Void
    var detach: (Int, NSPoint) -> Void = { _, _ in }
    var receiveDrop: (WorkspaceDragPayload, Int) -> Bool = { _, _ in false }
    var receiveGroup: (WorkspaceGroupDragPayload) -> Bool = { _ in false }
    var closeGroup: (Int) -> Void = { _ in }
    var createTerminal: () -> Void = {}
    var openDashboard: () -> Void = {}
    var dashboard: DashboardModel?
    /// Shows a terminal in its group's grid and puts the keyboard in it.
    var focusTerminal: (Int) -> Void = { _ in }
    var closeTerminal: (Int) -> Void = { _ in }
    var receivePage: (WorkspaceDragPayload, Int, Int) -> Bool = { _, _, _ in false }
    var receiveTerminal: (WorkspaceDragPayload, Int, Int) -> Bool = { _, _, _ in false }
    private var showsAppName: Bool {
        if case .shell = state.selected { return false }
        return true
    }
    @State private var renaming: ActivityBoard?
    @State private var pointerGroupID: Int?
    @State private var pointerTerminalID: Int?
    @State private var titleBarLeading: CGFloat = 0
    /// Where each group of the slim tabs is, for the list beside it.
    @State private var slimTops: [Int: CGFloat] = [:]
    @State private var groupDockContentWidth: CGFloat = 0

    private func showBoard(_ id: Int) {
        state.activityTerminal = nil
        state.activityBoards.select(id)
        select(.activity)
    }

    var body: some View {
        content
        .sheet(item: $renaming) { board in
            // A sheet does not inherit the theme's accent.
            ThemedRoot(content: EditBoardSheet(board: board) { name, icon in
                // An untouched default name stays automatic.
                if name != board.title { state.activityBoards.rename(board.id, to: name) }
                state.activityBoards.setIcon(board.id, to: icon)
            })
        }
    }

    @ViewBuilder private var content: some View {
        switch placement {
        case .titleBar: if vertical { titleRow } else { tabRow }
        case .sidebar: if vertical { if state.slimTabs { slimTabs } else { tree } }
        }
    }

    private var tabRow: some View {
        GeometryReader { geometry in
            let showName = geometry.size.width >= 490 && showsAppName
            let showDirectory = geometry.size.width >= 680 && !state.titleDirectory.isEmpty
            HStack(spacing: 5) {
                if showName || showDirectory {
                    if showName, let symbol = appSymbol {
                        Image(nsImage: symbol).resizable().interpolation(.high).scaledToFit()
                            .frame(height: 15).padding(.horizontal, 3)
                            .accessibilityLabel("bananaShell")
                    }
                    if showDirectory {
                        Text(verbatim: state.titleDirectory).font(TabTypography.path(size: NSFont.systemFontSize)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: 160, alignment: .leading)
                            .help(state.titleDirectory)
                    }
                }
                primaryRow.padding(.leading, showName || showDirectory ? 5 : 0)
                if state.selected == .dashboard, let dashboard {
                    DashboardTitle(model: dashboard, showsSummary: geometry.size.width >= 900).fixedSize()
                }
                // In line with the cards' right edge.
                TabPlacementButton(vertical: false).padding(.trailing, 6)
            }.frame(maxHeight: .infinity)
        }
        .buttonStyle(HoverButtonStyle())
    }

    /// One number per page, right of the group name; the shown page is marked.
    private func pageNumbers(_ board: ActivityBoard, inSelectedGroup: Bool) -> some View {
        let pages = board.paginatedSlots
        return HStack(spacing: 1) {
            ForEach(0..<board.pageCount, id: \.self) { page in
                pageNumber(page, board: board, alerts: pages.indices.contains(page) ? state.unseenAlerts(in: pages[page]) : 0,
                           inSelectedGroup: inSelectedGroup)
            }
        }.padding(.trailing, 1)
    }

    private func pageNumber(_ page: Int, board: ActivityBoard, alerts: Int, inSelectedGroup: Bool) -> some View {
        let current = page == board.page
        let marked = current && inSelectedGroup
        let ink: Color = marked ? .white : current ? .primary : .secondary
        let label: String = "Page \(page + 1) of \(board.pageCount)"
        let alertsLabel: String = alerts > 0 ? AlertCountBadge.label(alerts) : ""
        let help: String = alerts > 0 ? label + " · " + alertsLabel : label
        // In the number's own box, so the tabs stay still. Page shortcuts work in the current group.
        let hint = inSelectedGroup && held.showsHints(for: .page) ? GridTabKind.page.shortcut(at: page) : nil
        return Button {
            showBoard(board.id)
            state.activityBoards.setPage(page)
        } label: {
            TabActionBox(selected: marked, width: 19) {
                Text(verbatim: hint ?? String(page + 1)).tabTypography(hint == nil ? .badge : .compactShortcut).monospacedDigit()
                    .foregroundStyle(ink).fixedSize()
            }
            .overlay(alignment: .topTrailing) {
                if alerts > 0 { Circle().fill(Color.red).frame(width: 5, height: 5).padding(2) }
            }
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityValue(alertsLabel)
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private func closeBoard(_ id: Int) {
        guard let board = state.activityBoards.boards.first(where: { $0.id == id }) else { return }
        if board.slots.isEmpty { closeGroup(id) }
        else {
            CloseConfirmation.group.ask("Close \(board.title)?",
                message: "Terminals to close: \(board.slots.count). All pages in this group will close. Running processes in these terminals will stop.") {
                closeGroup(id)
            }
        }
    }

    /// The group's name, over what its terminals use together when that readout is on.
    private func groupName(_ board: ActivityBoard, selected: Bool, resources: ProcessResources?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: board.title).tabTypography(selected ? .selectedGroup : .title(selected: false)).lineLimit(1)
            if let resources {
                // Room for the widest usual reading, so the tabs beside it stay still as the numbers change.
                Text(verbatim: "888% · 888 MB").hidden()
                    .overlay(alignment: .leading) { Text(verbatim: resources.compact).fixedSize() }
                    .tabTypography(.groupResources).monospacedDigit().lineLimit(1)
                    .foregroundStyle(resources.isHot ? Color.orange : Color.secondary)
                    .accessibilityLabel(resources.detail)
            }
        }
        // Lifts the small second line off the tab's bottom edge.
        .padding(.bottom, resources == nil ? 0 : 1)
    }

    // The tab is in parts: older Swift compilers can't type-check it as one expression.
    private func groupTab(_ board: ActivityBoard) -> some View {
        let selected = (state.selected.showsTerminals || state.showsGroupPage) && state.activityBoards.selected == board.id
        let hovered = pointerGroupID == board.id
        let showsPages = !board.isAllSingle && board.pageCount > 1
        return HStack(spacing: 0) {
            groupTitle(board, selected: selected)
            if showsPages {
                pageNumbers(board, inSelectedGroup: selected)
                    .padding(.leading, 2)
            }
            // Inside the selected tab, left of its close button, while the
            // pointer is on it or still somewhere in the row.
            // Not on an app page, whose close button would move from under the pointer.
            if selected && board.appPage == nil && (state.hoveredGroupTab == board.id || state.heldGroupControls.contains(board.id)) {
                GroupTerminalControls(create: createTerminal)
                    .onAppear { state.heldGroupControls.insert(board.id) }
                    .transition(.opacity)
            }
            groupCloseButton(board, revealed: selected || hovered)
        }
        .tabFace(selected: selected)
        .onHover { inside in
            if inside { pointerGroupID = board.id }
            else if pointerGroupID == board.id { pointerGroupID = nil }
            state.groupTabHover(board.id, inside: inside)
        }
        .modifier(TabDragSource(lifted: drag.groupPayload == WorkspaceGroupDragPayload(sourceWindow: state.id, sourceGroup: board.id)))
        .overlay(Capsule().strokeBorder(
            drag.target == .group(state.id, board.id) ? sessionAccent : .clear, lineWidth: 2)
            .allowsHitTesting(false))
        .background(drag.target == .group(state.id, board.id) ? sessionAccent.opacity(0.14) : .clear,
                    in: Capsule())
        .shellContextMenu(list: { terminalUsage(board) }) { groupMenu(board) }
        .modifier(ReorderableTab(item: .group(state.id, board.id)) { source in
            guard case let .group(_, dragged) = source else { return false }
            return state.activityBoards.reorderGroup(dragged, to: board.id)
        })
        .transition(TabMotion.insertion).id(board.id)
    }

    private func groupTitle(_ board: ActivityBoard, selected: Bool) -> some View {
        // A group showing an app page has no number.
        let index = state.activityBoards.numbered.firstIndex { $0.id == board.id }
        let alerts = state.unseenAlerts(in: board)
        let resources = ProcessResources.total(board.slots.compactMap { state.tab(slot: $0)?.groupResources })
        var help: String = board.title
        if let index { help += GridTabKind.group.hint(at: index) }
        if alerts > 0 { help += " · " + AlertCountBadge.label(alerts) }
        if let resources { help += "\n" + resources.detail }
        let inTree = placement == .sidebar
        // An open group shows them on its terminals.
        let shownAlerts = inTree && board.isFolded != true ? 0 : alerts
        return groupLabel(board, index: index, alerts: shownAlerts, resources: resources, selected: selected)
            .padding(.leading, inTree ? 2 : 10)
            .padding(.trailing, 2)
            .frame(maxWidth: inTree ? .infinity : 210, alignment: .leading)
            .frame(height: inTree ? VerticalTabs.rowHeight + 4 : WorkspaceTabMetrics.height)
            .fixedSize(horizontal: !inTree, vertical: false)
            .contentShape(Rectangle())
            .overlay {
                GroupTabDragArea(title: board.title, terminalCount: board.slots.count, select: {
                                     if inTree { fold(board, false) }
                                     showBoard(board.id)
                                 },
                                 rename: { renaming = board }, detach: { detach(board.id, $0) },
                                 payload: WorkspaceGroupDragPayload(sourceWindow: state.id, sourceGroup: board.id),
                                 receiveGroup: receiveGroup,
                                 dropTarget: .group(state.id, board.id), receive: { receiveDrop($0, board.id) })
                    .accessibilityHidden(true)
            }
            .help(help)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityAction { showBoard(board.id) }
    }

    private func groupHint(_ index: Int?) -> String? {
        held.showsHints(for: .group) ? index.flatMap { GridTabKind.group.shortcut(at: $0) } : nil
    }

    private func groupLabel(_ board: ActivityBoard, index: Int?, alerts: Int, resources: ProcessResources?, selected: Bool) -> some View {
        HStack(spacing: 6) {
            if let index {
                let hint = placement == .titleBar ? groupHint(index) : nil
                Text(verbatim: String(index + 1)).opacity(hint == nil ? 1 : 0)
                    // Reaches into the space before the number, so the tabs stay still.
                    .overlay(alignment: .trailing) { if let hint { Text(verbatim: hint).tabTypography(.compactShortcut).fixedSize() } }
                    .tabTypography(.position).monospacedDigit()
                    .foregroundStyle(selected ? sessionAccent : Color.primary.opacity(hint == nil ? 0.42 : 0.72))
                    .fixedSize()
                    .accessibilityLabel("Group \(index + 1)")
            }
            if let icon = board.icon { ProgramLogo(name: icon, size: 13) }
            else if let page = board.appPage {
                Image(systemName: page.icon).font(.system(size: 11, weight: .medium)).accessibilityHidden(true)
            }
            groupName(board, selected: selected, resources: resources)
            if alerts > 0 {
                AlertCountBadge(count: alerts)
            }
        }
    }

    private func groupCloseButton(_ board: ActivityBoard, revealed: Bool) -> some View {
        Button { closeBoard(board.id) } label: {
            TabActionIcon(width: 18, glyph: 7.5)
                .opacity(revealed ? 1 : 0)
        }.buttonStyle(.plain)
         .allowsHitTesting(revealed)
         .padding(.trailing, 4)
         .help(board.appPage == nil ? "Close group and all its terminals" : "Close " + board.title)
         .accessibilityLabel("Close group " + board.title)
         .animation(TabMotion.hover, value: revealed)
    }

    /// What each terminal of a group uses, busiest first. Nil when nothing is measured.
    private func terminalUsage(_ board: ActivityBoard) -> ShellMenuTopList? {
        let readings = board.slots.compactMap { state.tab(slot: $0) }.map { (tab: $0, resources: $0.groupResources ?? $0.resources) }
        guard let total = ProcessResources.total(readings.compactMap(\.resources)) else { return nil }
        let sorted = readings.enumerated().sorted { a, b in
            // By the CPU use shown, so idle terminals stay in order of memory.
            let (first, second) = (a.element.resources, b.element.resources)
            let (cpu, otherCPU) = ((first?.cpuPercent ?? -1).rounded(), (second?.cpuPercent ?? -1).rounded())
            if cpu != otherCPU { return cpu > otherCPU }
            let (memory, otherMemory) = (first?.memoryBytes ?? 0, second?.memoryBytes ?? 0)
            return memory == otherMemory ? a.offset < b.offset : memory > otherMemory
        }.map(\.element)
        return ShellMenuTopList(header: .init(title: board.title, subtitle: total.detail, symbol: "cpu"), lines: sorted.map { tab, resources in
            ShellMenuLine(title: tab.label, logo: tab.programIcon, symbol: "terminal", value: resources?.compact ?? "–") { focusTerminal(tab.id) }
        })
    }

    private func groupMenu(_ board: ActivityBoard) -> [BananaMenuSection] {
        typealias Line = ShellMenuLine
        func color(_ id: String?, _ name: String, _ dot: Color) -> Line {
            Line(title: name, dot: dot, isSelected: board.colorScheme == id) { state.activityBoards.setColorScheme(board.id, to: id) }
        }
        // A scheme's blue tells it apart better than its background, which is often near black.
        let colors = [color(nil, "Same as Theme", .accentColor),
                      color(TerminalTheme.defaultScheme, "bananaShell Default", .secondary)]
            + themes.installed.compactMap { theme in theme.scheme.map { color(theme.id, theme.name, $0.ansiColor(4)) } }
        let page = BananaMenuPage.lines(title: "Terminal Colors", colors, footer: Line(title: "Get More Colors…", symbol: "plus") {
            NSApp.sendAction(Selector(("showThemeMarketplace:")), to: nil, from: nil)
        })
        return [
            .rows([
                .init(title: "Edit Name and Icon…", symbol: "pencil", command: .perform { renaming = board }),
                .init(title: "Terminal Colors", symbol: "paintpalette", value: board.colorScheme == nil ? nil : colors.first(where: \.isSelected)?.title,
                      command: .open(page)),
                .init(title: "Move Group to New Window", symbol: "macwindow.on.rectangle", command: .perform { detach(board.id, NSEvent.mouseLocation) })
            ]),
            .actions([.init(title: "Close Group", symbol: "xmark", destructive: true) { closeBoard(board.id) }])
        ]
    }

    private var primaryRow: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(state.activityBoards.boards) { groupTab($0) }
                        Button { state.activityBoards.add(); showBoard(state.activityBoards.selected) } label: {
                            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                                .frame(width: WorkspaceTabMetrics.height, height: WorkspaceTabMetrics.height)
                        }.buttonStyle(HoverButtonStyle(cornerRadius: WorkspaceTabMetrics.height / 2))
                         .foregroundStyle(.secondary)
                         .help("New group tab").accessibilityLabel("New group tab")
                    }
                    .background(GeometryReader { Color.clear.preference(key: GroupDockWidthKey.self, value: $0.size.width) })
                    .animation(TabMotion.settle, value: state.activityBoards.boards.map(\.id))
                }
                .frame(maxWidth: groupDockContentWidth > 0 ? groupDockContentWidth : nil)
                .onPreferenceChange(GroupDockWidthKey.self) { groupDockContentWidth = $0 }
                .onHover { state.groupRowHover(inside: $0) }
                .onChange(of: state.activityBoards.selected) { proxy.scrollTo($0) }
            }
            .capsuleTray()
            .background(drag.groupTarget == state.id ? sessionAccent.opacity(0.14) : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(
                drag.groupTarget == state.id ? sessionAccent : .clear, lineWidth: 2).allowsHitTesting(false))

            Spacer(minLength: 4)
        }
    }

    // MARK: Vertical tabs

    private func fold(_ board: ActivityBoard, _ folded: Bool) {
        guard (board.isFolded == true) != folded else { return }
        withAnimation(TabMotion.settle) { state.activityBoards.setFolded(board.id, folded) }
    }

    /// The title bar beside the sidebar: what the window shows, starting where its content does,
    /// with the branch and plan limits its terminals have in common.
    private var titleRow: some View {
        let board = state.activityBoards.current
        let page = state.showsGroupPage ? nil : AppPage.allCases.first { $0.tab == state.selected }
        return HStack(spacing: 7) {
            TabPlacementButton(vertical: true)
            HomeButton(selected: state.selected == .dashboard) {
                if state.selected == .dashboard { select(.activity) } else { openDashboard() }
            }
            Color.clear.frame(width: max(0, state.tabsWidth - titleBarLeading - 2 * TabPlacementButton.width - 7), height: 1)
            if let icon = board.icon, page == nil { ProgramLogo(name: icon, size: 13) }
            else if let symbol = page?.icon ?? board.appPage?.icon {
                Image(systemName: symbol).font(.system(size: 11, weight: .medium)).accessibilityHidden(true)
            }
            Text(verbatim: page?.title ?? board.title).tabTypography(.selectedGroup).lineLimit(1).layoutPriority(0.8)
            if !state.titleDirectory.isEmpty {
                Text(verbatim: state.titleDirectory).font(TabTypography.path(size: NSFont.systemFontSize)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(state.titleDirectory)
            }
            if let tab = state.titleBranchTerminal, let branch = tab.branch {
                BranchLabel(branch: branch, ink: .primary, strength: 0.68, fill: 0.065)
                    .modifier(TerminalBranchButton(tab: tab))
                    .layoutPriority(0.5)
            }
            Spacer(minLength: 8)
            if state.selected == .dashboard, let dashboard {
                DashboardTitle(model: dashboard).padding(.trailing, 6).layoutPriority(1)
            }
            if let tab = state.titleLimitsTerminal {
                let summary = ClaudeLimits.summary(tab.limits)
                TerminalUsageMeters(limits: ClaudeLimits.remaining(tab.limits), resources: nil, ink: .primary, inline: true)
                    .anchorPreference(key: UsageAnchorKey.self, value: .bounds) { $0 }
                    .accessibilityElement(children: .ignore).accessibilityLabel(summary)
                    .modifier(TerminalUsageButton(tab: tab, resize: titleResize(tab), close: { closeTerminal(tab.id) }))
                    .padding(.trailing, 4).layoutPriority(1)
            }
            if state.selected.showsTerminals {
                Button(action: createTerminal) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.72))
                        .frame(width: WorkspaceTabMetrics.height, height: WorkspaceTabMetrics.height)
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: WorkspaceTabMetrics.height / 2))
                .help("New terminal in this group").accessibilityLabel("New terminal")
                // In line with the cards' right edge.
                .padding(.trailing, 6).layoutPriority(1)
            }
        }
        .frame(maxHeight: .infinity)
        .background(WindowLeadingReader { titleBarLeading = $0 })
    }

    private func titleResize(_ tab: TabActivity) -> BananaMenuAction {
        if state.selected == .shell(tab.id) {
            return .init(title: "Restore to Grid", symbol: "arrow.down.right.and.arrow.up.left") { focusTerminal(tab.id) }
        }
        return .init(title: "Expand Terminal", symbol: "arrow.up.left.and.arrow.down.right") { select(.shell(tab.id)) }
    }

    private var tree: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(state.activityBoards.boards) { treeGroup($0) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .animation(TabMotion.settle, value: state.activityBoards.boards.map(\.slots))
                }
                .onAppear { scrollToCurrent(proxy) }
                .onChange(of: state.activityBoards.selected) { _ in scrollToCurrent(proxy) }
                .onChange(of: state.activityTerminal) { _ in scrollToCurrent(proxy) }
            }
            Divider()
            treeFooter
        }
        .overlay(RoundedRectangle(cornerRadius: SurfaceRadius.tab, style: .continuous)
            .strokeBorder(drag.groupTarget == state.id ? sessionAccent : .clear, lineWidth: 2)
            .padding(3).allowsHitTesting(false))
    }

    // MARK: Slim vertical tabs

    /// Only the groups. Pointing at one floats its terminals beside it, over the content.
    private var slimTabs: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 6) {
                                ForEach(state.activityBoards.boards) { slimGroup($0) }
                            }
                            .frame(width: VerticalTabs.slimWidth).padding(.vertical, 8)
                            .animation(TabMotion.settle, value: state.activityBoards.boards.map(\.id))
                        }
                        .onAppear { proxy.scrollTo(state.activityBoards.selected) }
                        .onChange(of: state.activityBoards.selected) { proxy.scrollTo($0) }
                    }
                    Divider()
                    VStack(spacing: 2) { newTerminalButton(slim: true); newGroupButton }
                        .buttonStyle(HoverButtonStyle(cornerRadius: SurfaceRadius.tab))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
                .frame(width: VerticalTabs.slimWidth)
                .overlay(RoundedRectangle(cornerRadius: SurfaceRadius.tab, style: .continuous)
                    .strokeBorder(drag.groupTarget == state.id ? sessionAccent : .clear, lineWidth: 2)
                    .padding(3).allowsHitTesting(false))
                if let board = state.activityBoards.boards.first(where: { $0.id == state.flyoutGroup }) {
                    let height = min(flyoutHeight(board), geometry.size.height - 12)
                    flyout(board)
                        .frame(width: VerticalTabs.flyoutWidth, height: height)
                        .offset(x: VerticalTabs.slimWidth + VerticalTabs.flyoutGap,
                                y: max(4, min(slimTops[board.id] ?? 0, geometry.size.height - height - 8)))
                }
            }
            .coordinateSpace(name: Self.slimSpace)
            .onPreferenceChange(SlimTopsKey.self) { slimTops = $0 }
        }
        .onChange(of: drag.payload == nil && drag.groupPayload == nil) { ended in
            // A drag that left the list keeps it open until the drop.
            if ended, pointerGroupID == nil, !state.pointerOnFlyout { state.showFlyout(nil) }
        }
        .onDisappear { state.closeFlyout() }
    }

    private static let slimSpace = "slimTabs"

    private func slimHover(_ group: Int?) {
        if group == nil, drag.payload != nil || drag.groupPayload != nil { return }
        state.showFlyout(group)
    }

    private func slimGroup(_ board: ActivityBoard) -> some View {
        let selected = (state.selected.showsTerminals || state.showsGroupPage) && state.activityBoards.selected == board.id
        let hovered = pointerGroupID == board.id
        let alerts = state.unseenAlerts(in: board)
        let busy = board.slots.contains { state.tab(slot: $0)?.busy == true }
        let working = board.slots.contains { state.tab(slot: $0)?.working == true }
        let targeted = drag.target == .group(state.id, board.id)
        return slimIcon(board, selected: selected)
            .frame(width: 40, height: 40)
            .modifier(TreeRowFace(selected: selected, hovered: hovered, outline: targeted ? sessionAccent : nil, cornerRadius: SurfaceRadius.panel))
            .overlay {
                GroupTabDragArea(title: board.title, terminalCount: board.slots.count, select: { showBoard(board.id) },
                                 rename: { renaming = board }, detach: { detach(board.id, $0) },
                                 payload: WorkspaceGroupDragPayload(sourceWindow: state.id, sourceGroup: board.id),
                                 receiveGroup: receiveGroup,
                                 dropTarget: .group(state.id, board.id), receive: { receiveDrop($0, board.id) })
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .topTrailing) {
                if alerts > 0 { AlertCountBadge(count: alerts).offset(x: 4, y: -3).allowsHitTesting(false) }
            }
            .overlay(alignment: .bottomTrailing) {
                if busy { RunningMark(working: working).padding(working ? 3 : 5).allowsHitTesting(false) }
            }
            .background(GeometryReader {
                Color.clear.preference(key: SlimTopsKey.self, value: [board.id: $0.frame(in: .named(Self.slimSpace)).minY])
            })
            .onHover { inside in
                if inside { pointerGroupID = board.id }
                else if pointerGroupID == board.id { pointerGroupID = nil }
                slimHover(inside ? board.id : nil)
            }
            .shellContextMenu(list: { terminalUsage(board) }) { groupMenu(board) }
            .modifier(TabDragSource(lifted: drag.groupPayload == WorkspaceGroupDragPayload(sourceWindow: state.id, sourceGroup: board.id)))
            .modifier(ReorderableTab(item: .group(state.id, board.id), vertical: true) { source in
                guard case let .group(_, dragged) = source else { return false }
                return state.activityBoards.reorderGroup(dragged, to: board.id)
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(board.title)
            .accessibilityValue([working ? "Working" : busy ? "Running" : nil, alerts > 0 ? AlertCountBadge.label(alerts) : nil].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { showBoard(board.id) }
            .id(board.id)
    }

    /// The group's icon, or its number; its shortcut while those show.
    @ViewBuilder private func slimIcon(_ board: ActivityBoard, selected: Bool) -> some View {
        let index = state.activityBoards.numbered.firstIndex { $0.id == board.id }
        Group {
            if let hint = groupHint(index) {
                Text(verbatim: hint).tabTypography(.title(selected: true))
            } else if let icon = board.icon {
                ProgramLogo(name: icon, size: 18)
            } else if let page = board.appPage {
                Image(systemName: page.icon).font(.system(size: 15, weight: .medium))
            } else {
                Text(verbatim: String((index ?? 0) + 1)).tabTypography(.title(selected: true)).monospacedDigit()
            }
        }
        .foregroundStyle(selected ? sessionAccent : Color.primary.opacity(0.72))
    }

    private static let flyoutHeader: CGFloat = 42
    private static let flyoutPadding: CGFloat = 6

    /// The rows have set heights, so the list knows its own before it is drawn.
    private func flyoutHeight(_ board: ActivityBoard) -> CGFloat {
        let pages = board.isAllSingle || board.pageCount < 2 ? 0 : board.pageCount
        let rows = CGFloat(board.slots.count) * (VerticalTabs.rowHeight + 1) + CGFloat(pages) * (VerticalTabs.pageHeight + 1)
        return Self.flyoutHeader + rows + Self.flyoutPadding
    }

    private func flyout(_ board: ActivityBoard) -> some View {
        let resources = ProcessResources.total(board.slots.compactMap { state.tab(slot: $0)?.groupResources })
        let shape = RoundedRectangle(cornerRadius: SurfaceRadius.panel, style: .continuous)
        return VStack(spacing: 0) {
            groupName(board, selected: true, resources: resources)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Self.flyoutHeader)
            ScrollView(.vertical, showsIndicators: false) { treePages(board) }
        }
        .padding(.horizontal, Self.flyoutPadding).padding(.bottom, Self.flyoutPadding)
        .background(Color.primary.opacity(0.07), in: shape)
        .background(Color(nsColor: state.tabColor), in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.45), radius: 12, y: 5)
        .onHover { inside in
            state.pointerOnFlyout = inside
            slimHover(inside ? board.id : nil)
        }
    }

    private enum TreeAnchor: Hashable { case group(Int), terminal(Int) }

    private func scrollToCurrent(_ proxy: ScrollViewProxy) {
        let board = state.activityBoards.current
        if board.isFolded != true, let id = state.activityTerminal { proxy.scrollTo(TreeAnchor.terminal(id)) }
        else { proxy.scrollTo(TreeAnchor.group(board.id)) }
    }

    private var treeFooter: some View {
        HStack(spacing: 4) { newTerminalButton(slim: false); newGroupButton }
            .buttonStyle(HoverButtonStyle(cornerRadius: SurfaceRadius.tab))
            .foregroundStyle(.secondary)
            .padding(8)
    }

    private func newTerminalButton(slim: Bool) -> some View {
        Button(action: createTerminal) {
            HStack(spacing: 7) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                if !slim {
                    Text("New Terminal").tabTypography(.title(selected: false)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, slim ? 0 : 9)
            .frame(width: slim ? VerticalTabs.rowHeight : nil, height: VerticalTabs.rowHeight)
        }
        .help("New terminal in this group").accessibilityLabel("New terminal")
    }

    private var newGroupButton: some View {
        Button { state.activityBoards.add(); showBoard(state.activityBoards.selected) } label: {
            Image(systemName: "folder.badge.plus").font(.system(size: 12, weight: .medium))
                .frame(width: VerticalTabs.rowHeight, height: VerticalTabs.rowHeight)
        }
        .help("New group").accessibilityLabel("New group")
    }

    private func treeGroup(_ board: ActivityBoard) -> some View {
        VStack(spacing: 1) {
            treeGroupRow(board).id(TreeAnchor.group(board.id))
            if board.isFolded != true, !board.slots.isEmpty {
                treePages(board)
                    .padding(.leading, 7)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1)
                    }
                    .padding(.leading, 13)
            }
        }
        .modifier(TabDragSource(lifted: drag.groupPayload == WorkspaceGroupDragPayload(sourceWindow: state.id, sourceGroup: board.id)))
        .modifier(ReorderableTab(item: .group(state.id, board.id), vertical: true) { source in
            guard case let .group(_, dragged) = source else { return false }
            return state.activityBoards.reorderGroup(dragged, to: board.id)
        })
        .transition(TabMotion.insertion)
    }

    private func treeGroupRow(_ board: ActivityBoard) -> some View {
        let selected = (state.selected.showsTerminals || state.showsGroupPage) && state.activityBoards.selected == board.id
        let hovered = pointerGroupID == board.id
        let targeted = drag.target == .group(state.id, board.id)
        let hint = groupHint(state.activityBoards.numbered.firstIndex { $0.id == board.id })
        return HStack(spacing: 0) {
            foldButton(board)
            groupTitle(board, selected: selected)
            groupCloseButton(board, revealed: hovered && hint == nil)
        }
        // In the close button's place, in line with the terminals' shortcuts.
        .overlay(alignment: .trailing) {
            if let hint { TabShortcutLabel(keys: hint).padding(.trailing, 8).allowsHitTesting(false) }
        }
        .modifier(TreeRowFace(selected: false, hovered: hovered, outline: targeted ? sessionAccent : nil))
        .onHover { inside in
            if inside { pointerGroupID = board.id }
            else if pointerGroupID == board.id { pointerGroupID = nil }
        }
        .shellContextMenu(list: { terminalUsage(board) }) { groupMenu(board) }
    }

    private func foldButton(_ board: ActivityBoard) -> some View {
        let folded = board.isFolded == true
        let title = (folded ? "Expand " : "Collapse ") + board.title
        return Button { fold(board, !folded) } label: {
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                .rotationEffect(.degrees(folded ? 0 : 90))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: VerticalTabs.rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // An empty group, or one of the app's pages, has nothing to unfold.
        .opacity(board.slots.isEmpty ? 0 : 1).disabled(board.slots.isEmpty)
        .help(title).accessibilityLabel(title)
    }

    @ViewBuilder private func treePages(_ board: ActivityBoard) -> some View {
        let pages = board.paginatedSlots.map(Array.init)
        if board.isAllSingle || pages.count < 2 {
            VStack(spacing: 1) {
                ForEach(board.slots.compactMap { state.tab(slot: $0) }) { treeTerminal($0, board: board, page: nil) }
            }
        } else {
            VStack(spacing: 1) {
                ForEach(Array(pages.enumerated()), id: \.element.first) { page, slots in
                    VStack(spacing: 1) {
                        treePageLabel(page, slots: slots, board: board)
                        ForEach(slots.compactMap { state.tab(slot: $0) }) { treeTerminal($0, board: board, page: page) }
                    }
                    .modifier(ReorderableTab(item: .page(state.id, board.id, page), pageSlots: slots, vertical: true) { source in
                        guard case let .page(_, _, from) = source else { return false }
                        return state.activityBoards.reorderPage(in: board.id, from: from, to: page)
                    })
                }
            }
        }
    }

    private func showPage(_ page: Int, of board: ActivityBoard) {
        showBoard(board.id)
        state.activityBoards.setPage(page)
    }

    private func treePageLabel(_ page: Int, slots: [Int], board: ActivityBoard) -> some View {
        let current = board.id == state.activityBoards.selected && page == board.page
        let targeted = drag.target == .page(state.id, board.id, page)
        let holdsKey = current || board.id == state.activityBoards.selected
        return HStack(spacing: 6) {
            Text("Page \(page + 1)").tabTypography(.badge).monospacedDigit()
                .foregroundStyle(current ? Color.primary.opacity(0.8) : Color.secondary)
            Spacer(minLength: 0)
            if holdsKey, held.showsHints(for: .page), let shortcut = GridTabKind.page.shortcut(at: page) {
                TabShortcutLabel(keys: shortcut).opacity(0.7)
            }
        }
        .padding(.horizontal, 8).frame(height: VerticalTabs.pageHeight)
        .contentShape(Rectangle())
        .overlay {
            WorkspaceItemDragArea(title: "Page \(page + 1)", payload: WorkspaceDragPayload(
                sourceWindow: state.id, sourceGroup: board.id, slots: slots, isPage: true),
                dropTarget: .page(state.id, board.id, page), receive: { receivePage($0, board.id, page) }) {
                showPage(page, of: board)
            }.accessibilityHidden(true)
        }
        .overlay(RoundedRectangle(cornerRadius: SurfaceRadius.tab, style: .continuous)
            .strokeBorder(targeted ? sessionAccent : .clear, lineWidth: 1.5).allowsHitTesting(false))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(page + 1) of \(board.pageCount)")
        .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { showPage(page, of: board) }
    }

    private func isShown(_ tab: TabActivity, in board: ActivityBoard) -> Bool {
        guard board.id == state.activityBoards.selected else { return false }
        let alone = board.visibleGrid == .single && board.visibleSlots.first == tab.shortcutSlot
        return state.selected == .shell(tab.id) || (state.selected == .activity && (state.activityTerminal == tab.id || alone))
    }

    private func treeTerminal(_ tab: TabActivity, board: ActivityBoard, page: Int?) -> some View {
        let hovered = pointerTerminalID == tab.id
        let selected = isShown(tab, in: board)
        let targeted = drag.target == .terminal(state.id, board.id, tab.shortcutSlot)
        let outline: Color? = targeted ? sessionAccent : state.hasUnseenAlerts(tab.id) ? AlertCountBadge.outline
            : state.selectedTerminals.contains(tab.id) ? sessionAccent : nil
        let lifted = drag.payload.map { $0.sourceWindow == state.id && $0.slots.contains(tab.shortcutSlot) } ?? false
        return HStack(spacing: 0) {
            treeTerminalTitle(tab, board: board, selected: selected)
            if hovered {
                Button { closeTerminal(tab.id) } label: { TabActionIcon(width: 19, height: 19, glyph: 7.5) }
                    .buttonStyle(.plain)
                    .help("Close tab").accessibilityLabel("Close " + tab.label)
                    .padding(.trailing, 4)
            }
        }
        .modifier(TreeRowFace(selected: selected, hovered: hovered, outline: outline))
        .onHover { inside in
            if inside { pointerTerminalID = tab.id }
            else if pointerTerminalID == tab.id { pointerTerminalID = nil }
        }
        .modifier(TabDragSource(lifted: lifted))
        .modifier(ReorderableTab(item: .terminal(state.id, board.id, tab.shortcutSlot), page: page, vertical: true) { source in
            guard case let .terminal(_, _, slot) = source else { return false }
            return place(WorkspaceDragPayload(sourceWindow: state.id, sourceGroup: board.id, slots: [slot], isPage: false), at: tab, in: board)
        })
        .id(TreeAnchor.terminal(tab.id))
    }

    private func treeTerminalTitle(_ tab: TabActivity, board: ActivityBoard, selected: Bool) -> some View {
        let isCurrentGroup = board.id == state.activityBoards.selected
        let shortcut = isCurrentGroup ? state.terminalShortcutIndex(for: tab.shortcutSlot) : nil
        return treeTerminalLabel(tab, shortcut: shortcut, selected: selected)
            .overlay {
                WorkspaceItemDragArea(title: tab.name, payload: WorkspaceDragPayload(
                    sourceWindow: state.id, sourceGroup: board.id, slots: [tab.shortcutSlot], isPage: false),
                    dropTarget: .terminal(state.id, board.id, tab.shortcutSlot), receive: { place($0, at: tab, in: board) },
                    commandSelect: { state.toggleSelection(tab.id) }) {
                    state.clickOutsideSelection(tab.id)
                    focusTerminal(tab.id)
                }.accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(state.alertLabel(for: tab.id))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { focusTerminal(tab.id) }
            .accessibilityAction(named: Text("Toggle selection")) { state.toggleSelection(tab.id) }
            .help(tab.details)
    }

    private func treeTerminalLabel(_ tab: TabActivity, shortcut: Int?, selected: Bool) -> some View {
        HStack(spacing: 7) {
            tab.icon(fallback: "terminal", size: 14)
                .font(.system(size: 11)) // typography: system — sizes the SF Symbol fallback of a program logo
                .foregroundStyle(selected ? sessionAccent : Color.secondary)
                .frame(width: 15)
                .accessibilityHidden(true)
            tab.titleLabel(selected: selected)
                .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.78))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let resources = tab.resources, resources.isHot {
                Text(verbatim: resources.cpuLabel).tabTypography(.badge).monospacedDigit().foregroundStyle(.orange)
                    .accessibilityLabel("CPU " + resources.cpuLabel)
            }
            if let shortcut, held.showsHints(for: .terminal), ShellTabShortcuts.keys.indices.contains(shortcut) {
                TabShortcutLabel(keys: navigationKeys.modifier(.terminal).symbol + ShellTabShortcuts.keys[shortcut])
            } else if tab.busy {
                RunningMark(working: tab.working)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: VerticalTabs.rowHeight)
        .contentShape(Rectangle())
    }

    /// Puts a dragged terminal in the place of `tab`.
    private func place(_ payload: WorkspaceDragPayload, at tab: TabActivity, in board: ActivityBoard) -> Bool {
        // One terminal to a page: the order of the tabs is the order of the pages.
        if payload.sourceWindow == state.id, payload.sourceGroup == board.id, board.isAllSingle, let slot = payload.slots.first,
           let from = board.page(containing: slot), let to = board.page(containing: tab.shortcutSlot) {
            return state.activityBoards.reorderPage(in: board.id, from: from, to: to)
        }
        return receiveTerminal(payload, board.id, tab.shortcutSlot)
    }
}

/// A green dot for a program that is open, or a turning yellow ring while an AI works on a reply.
private struct RunningMark: View {
    let working: Bool

    var body: some View {
        if working {
            WorkingRing().frame(width: 10, height: 10).help("Working").accessibilityLabel("Working")
        } else {
            Circle().fill(Color.green).frame(width: 6, height: 6).help("Running").accessibilityLabel("Running")
        }
    }
}

/// Turned by Core Animation, so many at once cost the app nothing. Still with Reduce Motion.
private struct WorkingRing: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    final class Ring: NSView {
        private let arc = CAShapeLayer()
        var turns = true { didSet { if turns != oldValue { animate() } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            arc.fillColor = nil
            arc.strokeColor = NSColor.systemYellow.cgColor
            arc.lineWidth = 1.8
            arc.lineCap = .round
            arc.strokeEnd = 0.7
            layer?.addSublayer(arc)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            arc.bounds = bounds
            arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
            arc.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil)
            CATransaction.commit()
        }
        // A layer loses its animations while it is out of a window.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); animate() }

        private func animate() {
            arc.removeAnimation(forKey: "turn")
            guard turns, window != nil else { return }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = -2 * Double.pi
            turn.duration = 1.1
            turn.repeatCount = .infinity
            turn.isRemovedOnCompletion = false
            arc.add(turn, forKey: "turn")
        }
    }

    func makeNSView(context: Context) -> Ring { Ring() }
    func updateNSView(_ view: Ring, context: Context) { view.turns = !reduceMotion }
}

private struct SlimTopsKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) { value.merge(nextValue()) { $1 } }
}

/// A row of the vertical tabs: tinted when selected, a soft fill on hover.
private struct TreeRowFace: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let outline: Color?
    var cornerRadius = SurfaceRadius.tab

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background(selected ? sessionAccent.opacity(0.18) : Color.primary.opacity(hovered ? 0.065 : 0), in: shape)
            .overlay(shape.strokeBorder(outline ?? (selected ? sessionAccent.opacity(0.45) : .clear), lineWidth: outline == nil ? 1 : 1.5)
                .allowsHitTesting(false))
            .contentShape(shape)
    }
}

// A group moves intact to an existing window, or detaches when dropped outside.
// A small preview follows the pointer; Escape cancels without moving any sessions.
private struct GroupTabDragArea: NSViewRepresentable {
    let title: String
    let terminalCount: Int
    let select: () -> Void
    let rename: () -> Void
    let detach: (NSPoint) -> Void
    let payload: WorkspaceGroupDragPayload
    let receiveGroup: (WorkspaceGroupDragPayload) -> Bool
    let dropTarget: WorkspaceTabDrag.Target
    let receive: (WorkspaceDragPayload) -> Bool

    final class HitArea: WorkspaceDragDestinationView {
        var title = ""
        var terminalCount = 0
        var select: (() -> Void)?
        var rename: (() -> Void)?
        var detach: ((NSPoint) -> Void)?
        var payload: WorkspaceGroupDragPayload?
        private var origin: NSPoint?
        private var preview: TabDragPreview?
        private var keyMonitor: Any?
        private var dragging = false
        private var cancelled = false
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            guard window?.attachedSheet == nil else { return }
            origin = event.locationInWindow
            cancelled = false
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] key in
                guard let self, key.keyCode == 53 else { return key }
                self.cancelled = true
                self.clearPreview()
                return nil
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard !cancelled, let origin, let window, let payload else { return }
            let distance = hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y)
            guard dragging || distance >= 6 else { return }
            if !dragging {
                dragging = true
                NSCursor.closedHand.push()
                preview = TabDragPreview(title: title, icon: "folder", count: terminalCount,
                                         source: self, grabPoint: window.convertPoint(toScreen: origin))
                WorkspaceTabDrag.shared.groupPayload = payload
                WorkspaceTabDrag.shared.grab(window.convertPoint(toScreen: origin))
            }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            preview?.follow(point)
            WorkspaceTabDrag.shared.updateReorder(at: point)
            let destination = WorkspaceTabDrag.shared.groupDestination(at: point, payload: payload)
            let targetWindow: UUID?
            if case let .group(id, _) = destination?.dropTarget { targetWindow = id }
            else { targetWindow = nil }
            WorkspaceTabDrag.shared.hover(group: targetWindow)
        }

        override func mouseUp(with event: NSEvent) {
            guard origin != nil, let window else { clearPreview(); return }
            let wasDragging = dragging
            let point = window.convertPoint(toScreen: event.locationInWindow)
            let payload = self.payload
            if wasDragging { WorkspaceTabDrag.shared.updateReorder(at: point) }
            let reordering = WorkspaceTabDrag.shared.reorder != nil
            let destination = payload.flatMap { WorkspaceTabDrag.shared.groupDestination(at: point, payload: $0) }
            let frontWindow = WorkspaceTabDrag.shared.frontWindow(at: point)
            let preview = self.preview
            self.preview = nil
            let landing = cancelled ? nil : WorkspaceTabDrag.shared.commitReorder()
            clearPreview()
            guard !cancelled else { preview?.finish(accepted: false); return }
            if wasDragging {
                let accepted: Bool
                if reordering { accepted = landing != nil }
                else if let payload, let destination { accepted = destination.receiveGroup?(payload) ?? false }
                else if frontWindow == nil && !window.frame.insetBy(dx: -8, dy: -8).contains(point) {
                    detach?(point)
                    accepted = true
                } else { accepted = false }
                preview?.finish(accepted: accepted, at: landing)
            } else if event.clickCount == 2 { rename?() }
            else { select?() }
        }

        private func clearPreview() {
            preview?.finish(accepted: false)
            preview = nil
            if dragging { NSCursor.pop() }
            dragging = false
            origin = nil
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            WorkspaceTabDrag.shared.end()
        }

        deinit {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            preview?.discard()
            if dragging { NSCursor.pop() }
        }
    }

    func makeNSView(context: Context) -> HitArea { HitArea() }
    func updateNSView(_ view: HitArea, context: Context) {
        view.title = title
        view.terminalCount = terminalCount
        view.select = select
        view.rename = rename
        view.detach = detach
        view.payload = payload
        view.receiveGroup = receiveGroup
        view.dropTarget = dropTarget
        view.receive = receive
    }
}

private final class WorkspaceTabDrag: ObservableObject {
    static let shared = WorkspaceTabDrag()
    let destinations = NSHashTable<WorkspaceDragDestinationView>.weakObjects()
    @Published var payload: WorkspaceDragPayload?
    @Published var target: Target?
    @Published var groupPayload: WorkspaceGroupDragPayload?
    @Published var groupTarget: UUID?
    /// The drag along a row of tabs, while the pointer is over that row.
    @Published private(set) var reorder: Reorder?
    let tabs = NSHashTable<ReorderableTabArea.Area>.weakObjects()
    /// Where in its tab the drag took hold, from the tab's left edge; nil when it
    /// started elsewhere, such as on a terminal's card.
    private var grabOffset: CGFloat?

    struct Reorder: Equatable {
        let source: Target
        /// Along a column, where offsets go down, instead of along a row.
        let vertical: Bool
        /// The tab whose place the dragged one takes; the source itself at first.
        var target: Target
        var position: Int
        var offsets: [Target: CGFloat]
    }
    /// Which part of a terminal card the pointer is over, while over one.
    @Published var cardEdge: CardEdge?

    enum Target: Hashable {
        case group(UUID, Int)
        case terminal(UUID, Int, Int)
        case page(UUID, Int, Int)
        case list(UUID, Int, Int)
        /// A terminal card on the group's page: window, group, terminal slot.
        case card(UUID, Int, Int)

        func accepts(_ payload: WorkspaceDragPayload) -> Bool {
            switch self {
            case let .group(window, group):
                return !payload.slots.isEmpty && (window != payload.sourceWindow || group != payload.sourceGroup)
            case let .terminal(window, _, slot):
                return !payload.isPage && payload.slots.count == 1 &&
                    (payload.sourceWindow != window || payload.slots.first != slot)
            case .page:
                return !payload.isPage && payload.slots.count == 1
            case .list:
                return !payload.isPage && payload.slots.count == 1
            case let .card(window, _, slot):
                return !payload.isPage && payload.slots.count == 1 &&
                    (payload.sourceWindow != window || payload.slots.first != slot)
            }
        }
    }

    func frontWindow(at point: NSPoint) -> NSWindow? {
        NSApp.orderedWindows.first(where: {
            $0.isVisible && !$0.ignoresMouseEvents && $0.frame.contains(point)
        })
    }

    func groupDestination(at point: NSPoint, payload: WorkspaceGroupDragPayload) -> WorkspaceDragDestinationView? {
        guard let frontWindow = frontWindow(at: point), frontWindow.attachedSheet == nil else { return nil }
        return destinations.allObjects.first { view in
            guard view.window === frontWindow, view.receiveGroup != nil,
                  case let .group(windowID, _) = view.dropTarget else { return false }
            return windowID != payload.sourceWindow
        }
    }

    /// The dragged item's own tab.
    private var sourceTab: ReorderableTabArea.Area? {
        tabs.allObjects.first { tab in
            guard let item = tab.item, tab.window != nil, !tab.isHiddenOrHasHiddenAncestor else { return false }
            if let groupPayload { return item == .group(groupPayload.sourceWindow, groupPayload.sourceGroup) }
            guard let payload, let slot = payload.slots.first else { return false }
            return payload.isPage ? tab.pageSlots == payload.slots && tab.belongs(to: payload)
                : item == .terminal(payload.sourceWindow, payload.sourceGroup, slot)
        }
    }

    /// Call once the payload is set, with the point where the drag started.
    func grab(_ point: NSPoint) {
        grabOffset = nil
        guard let tab = sourceTab, let frame = tab.screenFrame, frame.contains(point) else { return }
        grabOffset = tab.vertical ? frame.maxY - point.y : point.x - frame.minX
    }

    /// Turns a column on its side, top to the left, so it reorders like a row.
    private static func along(_ frame: CGRect, vertical: Bool) -> CGRect {
        vertical ? CGRect(x: -frame.maxY, y: frame.minX, width: frame.height, height: frame.width) : frame
    }

    /// Follows the pointer along the dragged tab's own row: the others make room
    /// where it would land. Off the row they return to their places.
    func updateReorder(at point: NSPoint) {
        let next = reorder(at: point)
        guard next != reorder else { return }
        withAnimation(TabMotion.reflow) { reorder = next }
    }

    private func reorder(at point: NSPoint) -> Reorder? {
        guard let tab = sourceTab, let source = tab.item, let window = tab.window, window.attachedSheet == nil,
              frontWindow(at: point) === window else { return nil }
        let vertical = tab.vertical
        let screenPoint = point
        let point = vertical ? NSPoint(x: -screenPoint.y, y: screenPoint.x) : screenPoint
        let row = tabs.allObjects.compactMap { other -> (item: Target, frame: CGRect)? in
            guard other.window === window, let item = other.item, other.sharesRow(with: tab),
                  let frame = other.screenFrame else { return nil }
            return (item, Self.along(frame, vertical: vertical))
        }.sorted { $0.frame.minX < $1.frame.minX }
        guard let origin = row.firstIndex(where: { $0.item == source }) else { return nil }
        let frames = row.map(\.frame), frame = frames[origin]
        let extent = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
        guard point.y >= extent.minY - 6, point.y <= extent.maxY + 6 else { return nil }
        // Past either end the tab stays at that end, unless something else there
        // takes the drop, such as another page's tabs.
        let visible = tab.enclosingScrollView.map {
            Self.along(window.convertToScreen($0.convert($0.bounds, to: nil)), vertical: vertical)
        } ?? extent
        guard visible.minX <= point.x, point.x <= visible.maxX else { return nil }
        // In a column another group is there instead, which takes pages too.
        if let payload, vertical || !payload.isPage, point.x < extent.minX || point.x > extent.maxX {
            guard let list = destination(at: screenPoint, payload: payload)?.dropTarget,
                  case let .list(listWindow, group, page) = list,
                  listWindow == payload.sourceWindow, group == payload.sourceGroup,
                  tab.page == nil || tab.page == page else { return nil }
        }
        let travel = point.x - (grabOffset ?? frame.width / 2) - frame.minX
        let position = TabRowReorder.target(frames, origin: origin, current: reorder?.position ?? origin, travel: travel)
        let offsets = TabRowReorder.offsets(frames, origin: origin, target: position)
        return Reorder(source: source, vertical: vertical, target: row[position].item, position: position,
                       offsets: Dictionary(zip(row.map(\.item), offsets), uniquingKeysWith: { first, _ in first }))
    }

    /// Puts the dragged tab in the place it is showing, and returns where that is
    /// on screen; nil when its place did not change.
    func commitReorder() -> NSRect? {
        guard let reorder, reorder.target != reorder.source, let tab = sourceTab, let frame = tab.screenFrame,
              let commit = tabs.allObjects.first(where: { $0.item == reorder.target && $0.window === tab.window })?.commit else { return nil }
        // Every tab already shows at its new place, so the order changes without motion.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return withTransaction(transaction) {
            end(animated: false)
            guard commit(reorder.source) else { return nil }
            let offset = reorder.offsets[reorder.source] ?? 0
            return NSRect(x: frame.minX + (reorder.vertical ? 0 : offset), y: frame.minY - (reorder.vertical ? offset : 0),
                          width: min(frame.width, BrowserTabMetrics.width), height: frame.height)
        }
    }

    func destination(at point: NSPoint, payload: WorkspaceDragPayload) -> WorkspaceDragDestinationView? {
        guard let frontWindow = frontWindow(at: point) else { return nil }
        let matches = destinations.allObjects.filter { view in
            guard let window = view.window, window === frontWindow,
                  window.attachedSheet == nil, !view.isHiddenOrHasHiddenAncestor,
                  view.dropTarget?.accepts(payload) == true else { return false }
            let local = view.convert(window.convertPoint(fromScreen: point), from: nil)
            return view.bounds.intersection(view.visibleRect).contains(local)
        }
        // A tab wins over the row it is in, and over a card under the slim tabs' floating list.
        func rank(_ view: WorkspaceDragDestinationView) -> Int {
            switch view.dropTarget {
            case .list: return 2
            case .card: return 1
            default: return 0
            }
        }
        return matches.min { rank($0) < rank($1) }
    }

    func hover(_ next: Target?, edge: CardEdge? = nil) {
        guard target != next || cardEdge != edge else { return }
        withAnimation(TabMotion.hover) { target = next; cardEdge = edge }
    }

    func hover(group window: UUID?) {
        guard groupTarget != window else { return }
        withAnimation(TabMotion.hover) { groupTarget = window }
    }

    func end(animated: Bool = true) {
        grabOffset = nil
        // Already ended by a reorder, which must not animate.
        guard payload != nil || groupPayload != nil || target != nil || groupTarget != nil || reorder != nil else { return }
        func clear() {
            target = nil; payload = nil; groupPayload = nil; groupTarget = nil; reorder = nil; cardEdge = nil
        }
        if animated { withAnimation(reorder == nil ? TabMotion.lift : TabMotion.reflow, clear) } else { clear() }
    }
}

/// Marks a tab's resting place in its row, which stays put while the tab itself shifts.
private struct ReorderableTabArea: NSViewRepresentable {
    let item: WorkspaceTabDrag.Target
    var page: Int?
    var pageSlots: [Int] = []
    var vertical = false
    let commit: (WorkspaceTabDrag.Target) -> Bool

    final class Area: NSView {
        var item: WorkspaceTabDrag.Target?
        /// The page a terminal's tab is on; tabs reorder within it. Nil when the
        /// row is one list across pages.
        var page: Int?
        var pageSlots: [Int] = []
        /// In a column of the vertical tabs.
        var vertical = false
        var commit: ((WorkspaceTabDrag.Target) -> Bool)?
        var screenFrame: NSRect? { window?.convertToScreen(convert(bounds, to: nil)) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            WorkspaceTabDrag.shared.tabs.add(self)
        }

        func belongs(to payload: WorkspaceDragPayload) -> Bool {
            guard case let .page(window, group, _) = item else { return false }
            return window == payload.sourceWindow && group == payload.sourceGroup
        }

        func sharesRow(with other: Area) -> Bool {
            switch (item, other.item) {
            case let (.group(a, _), .group(b, _)): return a == b
            case let (.page(a, group, _), .page(b, otherGroup, _)): return a == b && group == otherGroup
            case let (.terminal(a, group, _), .terminal(b, otherGroup, _)): return a == b && group == otherGroup && page == other.page
            default: return false
            }
        }
    }

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) {
        view.item = item
        view.page = page
        view.pageSlots = pageSlots
        view.vertical = vertical
        view.commit = commit
    }
}

/// A tab that can be dragged along its row. While one is, the others slide aside
/// and its own outline moves to the place where it would land.
private struct ReorderableTab: ViewModifier {
    @ObservedObject private var drag = WorkspaceTabDrag.shared
    let item: WorkspaceTabDrag.Target
    var page: Int?
    var pageSlots: [Int] = []
    var zIndex: Double = 0
    var vertical = false
    /// Moves the given tab to this one's place.
    let commit: (WorkspaceTabDrag.Target) -> Bool

    func body(content: Content) -> some View {
        let offset = drag.reorder?.offsets[item] ?? 0
        return content
            .offset(x: vertical ? 0 : offset, y: vertical ? offset : 0)
            .background(ReorderableTabArea(item: item, page: page, pageSlots: pageSlots, vertical: vertical, commit: commit))
            // The others pass over the outline.
            .zIndex(drag.reorder?.source == item ? -1 : zIndex)
    }
}

/// Opens a dragged page or terminal in a new window when it is dropped outside
/// every window. Set by the app, which owns the windows.
enum WorkspaceItemDetach {
    @MainActor static var open: ((WorkspaceDragPayload, NSPoint) -> Void)?
}

// App-owned hit regions let a drag cross the toolbar, terminal strip and windows
// without exporting session information to the system pasteboard.
private class WorkspaceDragDestinationView: NSView {
    var dropTarget: WorkspaceTabDrag.Target?
    var receive: ((WorkspaceDragPayload) -> Bool)?
    var receiveGroup: ((WorkspaceGroupDragPayload) -> Bool)?
    var screenFrame: NSRect? { window?.convertToScreen(convert(bounds, to: nil)) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        WorkspaceTabDrag.shared.destinations.add(self)
    }
}

private struct WorkspaceItemDragArea: NSViewRepresentable {
    let title: String
    let payload: WorkspaceDragPayload
    var dropTarget: WorkspaceTabDrag.Target? = nil
    var receive: ((WorkspaceDragPayload) -> Bool)? = nil
    var doubleSelect: (() -> Void)? = nil
    var commandSelect: (() -> Void)? = nil
    let select: () -> Void

    final class HitArea: WorkspaceDragDestinationView {
        var title = ""
        var payload: WorkspaceDragPayload?
        var select: (() -> Void)?
        var doubleSelect: (() -> Void)?
        var commandSelect: (() -> Void)?
        private var origin: NSPoint?
        private var preview: TabDragPreview?
        private var keyMonitor: Any?
        private var dragging = false
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            guard window?.attachedSheet == nil else { return }
            origin = event.locationInWindow
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] key in
                guard key.keyCode == 53, let self else { return key }
                self.clear()
                return nil
            }
        }
        override func mouseDragged(with event: NSEvent) {
            guard let origin, let payload, !payload.slots.isEmpty, let window else { return }
            guard dragging || hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) >= 4 else { return }
            if !dragging {
                dragging = true
                NSCursor.closedHand.push()
                preview = TabDragPreview(title: title, icon: payload.isPage ? "square.grid.2x2" : "terminal",
                                         count: payload.slots.count, source: self,
                                         grabPoint: window.convertPoint(toScreen: origin))
                WorkspaceTabDrag.shared.payload = payload
                WorkspaceTabDrag.shared.grab(window.convertPoint(toScreen: origin))
            }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            preview?.follow(point)
            WorkspaceTabDrag.shared.updateReorder(at: point)
            guard WorkspaceTabDrag.shared.reorder == nil else { WorkspaceTabDrag.shared.hover(nil); return }
            let target = WorkspaceTabDrag.shared.destination(at: point, payload: payload)
            WorkspaceTabDrag.shared.hover(target?.dropTarget, edge: (target as? CardDropArea.HitArea)?.edge(at: point))
        }
        override func mouseUp(with event: NSEvent) {
            guard origin != nil, let window else { clear(); return }
            let wasDragging = dragging
            let point = window.convertPoint(toScreen: event.locationInWindow)
            let payload = self.payload
            if wasDragging { WorkspaceTabDrag.shared.updateReorder(at: point) }
            let reordering = WorkspaceTabDrag.shared.reorder != nil
            let destination = payload.flatMap {
                WorkspaceTabDrag.shared.destination(at: point, payload: $0)
            }
            let landing: NSRect?
            if reordering { landing = WorkspaceTabDrag.shared.commitReorder() }
            else if case .list = destination?.dropTarget { landing = nil }
            else { landing = destination?.screenFrame }
            let preview = self.preview
            self.preview = nil
            clear()
            if wasDragging {
                let accepted: Bool
                if reordering { accepted = landing != nil }
                else if let payload, let destination { accepted = destination.receive?(payload) ?? false }
                else if let payload, let open = WorkspaceItemDetach.open,
                        WorkspaceTabDrag.shared.frontWindow(at: point) == nil,
                        !window.frame.insetBy(dx: -8, dy: -8).contains(point) {
                    // Outside every window: open it in a new one.
                    open(payload, point)
                    accepted = true
                } else { accepted = false }
                preview?.finish(accepted: accepted, at: landing)
            } else if event.modifierFlags.contains(.command), let commandSelect { commandSelect() }
            else if event.clickCount == 2, let doubleSelect { doubleSelect() }
            else { select?() }
        }
        private func clear() {
            preview?.finish(accepted: false)
            preview = nil
            if dragging { NSCursor.pop() }
            dragging = false
            origin = nil
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            WorkspaceTabDrag.shared.end()
        }
        deinit {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            preview?.discard()
            if dragging { NSCursor.pop() }
        }
    }

    func makeNSView(context: Context) -> HitArea { HitArea() }
    func updateNSView(_ view: HitArea, context: Context) {
        view.title = title
        view.payload = payload
        view.dropTarget = dropTarget
        view.receive = receive
        view.select = select
        view.doubleSelect = doubleSelect
        view.commandSelect = commandSelect
    }
}

/// The part of a terminal card a dragged terminal is over: an edge, or the middle.
enum CardEdge: Equatable {
    case center, left, right, top, bottom
    var zone: ActivityDropZone {
        switch self {
        case .center: return .swap
        case .left: return .left
        case .right: return .right
        case .top: return .top
        case .bottom: return .bottom
        }
    }
}

// A passive region over a whole card takes terminal drops without intercepting
// clicks or typing; where the drop lands on the card picks how the layout changes.
private struct CardDropArea: NSViewRepresentable {
    let target: WorkspaceTabDrag.Target
    let receive: (WorkspaceDragPayload, CardEdge) -> Bool
    final class HitArea: WorkspaceDragDestinationView {
        var receiveAt: ((WorkspaceDragPayload, CardEdge) -> Bool)?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        /// The nearest edge within a quarter of the card, or the middle.
        func edge(at screen: NSPoint) -> CardEdge {
            guard let window, bounds.width > 0, bounds.height > 0 else { return .center }
            let local = convert(window.convertPoint(fromScreen: screen), from: nil)
            let x = local.x / bounds.width
            let y = isFlipped ? local.y / bounds.height : 1 - local.y / bounds.height
            let distances: [(CardEdge, CGFloat)] = [(.left, x), (.right, 1 - x), (.top, y), (.bottom, 1 - y)]
            let nearest = distances.min { $0.1 < $1.1 }!
            return nearest.1 < 0.25 ? nearest.0 : .center
        }
    }
    func makeNSView(context: Context) -> HitArea { HitArea() }
    func updateNSView(_ view: HitArea, context: Context) {
        view.dropTarget = target
        view.receiveAt = receive
        view.receive = { [weak view] payload in
            guard let view, let receiveAt = view.receiveAt else { return false }
            return receiveAt(payload, view.edge(at: NSEvent.mouseLocation))
        }
    }
}

/// Shows where a dropped terminal would go: the half of the card at an edge,
/// or the whole card for a swap.
private struct CardDropPreview: View {
    let edge: CardEdge
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let rect: CGRect = {
                switch edge {
                case .center: return CGRect(origin: .zero, size: size)
                case .left: return CGRect(x: 0, y: 0, width: size.width / 2, height: size.height)
                case .right: return CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height)
                case .top: return CGRect(x: 0, y: 0, width: size.width, height: size.height / 2)
                case .bottom: return CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2)
                }
            }()
            RoundedRectangle(cornerRadius: SurfaceRadius.terminalCard, style: .continuous)
                .fill(sessionAccent.opacity(0.16))
                .overlay(RoundedRectangle(cornerRadius: SurfaceRadius.terminalCard, style: .continuous).strokeBorder(sessionAccent, lineWidth: 2))
                .overlay {
                    if edge == .center {
                        Label("Swap", systemImage: "arrow.left.arrow.right").bananaTypography(.headline, size: 13)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.black.opacity(0.55), in: Capsule())
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
        .allowsHitTesting(false)
    }
}

// A passive region behind the scroll view catches drops in the list's blank
// space without intercepting clicks, terminal selection or scrolling.
private struct WorkspaceListDropArea: NSViewRepresentable {
    let target: WorkspaceTabDrag.Target
    let receive: (WorkspaceDragPayload) -> Bool
    final class HitArea: WorkspaceDragDestinationView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> HitArea { HitArea() }
    func updateNSView(_ view: HitArea, context: Context) {
        view.dropTarget = target
        view.receive = receive
    }
}

/// A layout's shape in miniature: every terminal's tile at its size.
private struct GridLayoutIcon: Shape {
    let grid: ActivityGrid

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let frame = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        var path = Path()
        grid.root.place(in: frame, gap: grid.capacity == 1 ? 0 : 1.5, minimum: .zero, leaf: { tile in
            let corner = min(1.5, min(tile.width, tile.height) * 0.22)
            path.addRoundedRect(in: tile, cornerSize: CGSize(width: corner, height: corner))
        }, divider: { _ in })
        return path
    }
}

struct TerminalToolbar: View {
    @ObservedObject private var navigationKeys = NavigationKeys.shared
    @ObservedObject private var drag = WorkspaceTabDrag.shared
    @ObservedObject var state: WorkspaceState
    let select: (WorkspaceTab) -> Void
    let focusTerminal: (Int) -> Void
    let close: (Int) -> Void
    let move: (Int, Int) -> Void
    var receivePage: (WorkspaceDragPayload, Int, Int) -> Bool = { _, _, _ in false }
    var receiveTerminal: (WorkspaceDragPayload, Int, Int) -> Bool = { _, _, _ in false }

    var body: some View {
        if state.selected.showsTerminals {
            // Shares the exact titlebar and canvas surface with no seam.
            terminalRow.buttonStyle(HoverButtonStyle())
                .background(Color(nsColor: state.tabColor))
                .ignoresSafeArea()
                .onHover { state.hoveringTerminalBar = $0 }
                .onChange(of: drag.payload != nil || drag.groupPayload != nil) { state.draggingWorkspaceItem = $0 }
        }
    }

    private var terminalRow: some View {
        HStack(spacing: 6) {
            TerminalTabStrip(state: state, select: select, focusTerminal: focusTerminal, close: close, move: move, receivePage: receivePage, receiveTerminal: receiveTerminal)
        }.padding(.horizontal, 4).frame(height: 34)
    }
}

/// The new terminal button for the current group, shown beside its name in the
/// title bar while the pointer is on the group.
struct GroupTerminalControls: View {
    let create: () -> Void

    var body: some View {
        Button(action: create) { TabActionIcon(symbol: "plus", width: 20, glyph: 7.5) }
            .buttonStyle(.plain)
            .help("New terminal").accessibilityLabel("New terminal")
            .fixedSize()
    }
}

/// What an empty group shows, so every new one starts by picking its layout
/// or opening one of the app's own pages.
private struct GroupLayoutChooser: View {
    let open: (ActivityGrid) -> Void
    let show: (AppPage) -> Void

    var body: some View {
        // The shortest windows scroll to the second row.
        ViewThatFits(in: .vertical) {
            choices
            ScrollView(.vertical) { choices.frame(maxWidth: .infinity) }
        }
    }

    private var choices: some View {
        VStack(spacing: 14) {
            Text("Choose a layout").bananaTypography(.headline)
            HStack(spacing: 8) {
                ForEach(ActivityGrid.presets, id: \.self, content: layoutTile)
            }
            // One row, or two where the window has no room for it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ForEach(AppPage.allCases, id: \.self, content: pageButton) }
                VStack(spacing: 8) {
                    HStack(spacing: 8) { ForEach(AppPage.allCases.prefix(3), id: \.self, content: pageButton) }
                    HStack(spacing: 8) { ForEach(AppPage.allCases.dropFirst(3), id: \.self, content: pageButton) }
                }
            }
        }.padding(8)
    }

    private func layoutTile(_ grid: ActivityGrid) -> some View {
        Button { open(grid) } label: {
            VStack(spacing: 8) {
                GridLayoutIcon(grid: grid).frame(width: 34, height: 34).foregroundStyle(.secondary)
                Text(verbatim: grid.title).bananaTypography(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
            // The tiles narrow to fit the smallest window.
            .frame(minWidth: 60, maxWidth: 88).frame(height: 84)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: SurfaceRadius.tile))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: SurfaceRadius.tile))
        .help("Open " + grid.title)
        .accessibilityLabel("Open " + grid.title)
    }

    private func pageButton(_ page: AppPage) -> some View {
        Button { show(page) } label: {
            HStack(spacing: 6) {
                Image(systemName: page.icon).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary).frame(width: 16)
                Text(verbatim: page.title).bananaTypography(.caption).lineLimit(1)
            }
            // As wide as their names, the row is about as wide as the tiles above.
            .fixedSize()
            .padding(.horizontal, 10).frame(height: 36)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: SurfaceRadius.tile))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: SurfaceRadius.tile))
        .help(page.label)
        .accessibilityLabel(page.label)
    }
}

/// A group's name and the program logo shown beside it.
struct EditBoardSheet: View {
    let board: ActivityBoard
    let save: (String, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themeAccent) private var accent
    @State private var name: String
    @State private var icon: String?
    @State private var search: String
    /// Nil shows every category.
    @State private var category: String?
    @FocusState private var focus: Field?

    private enum Field { case name, search }

    init(board: ActivityBoard, search: String = "", save: @escaping (String, String?) -> Void) {
        self.board = board
        self.save = save
        _name = State(initialValue: board.title)
        _icon = State(initialValue: board.icon)
        _search = State(initialValue: search)
    }

    private static let library = Color(nsColor: .controlBackgroundColor)
    private static let field = Color.primary.opacity(0.09)
    private static let iconCount = ProgramLogos.categories.reduce(0) { $0 + $1.logos.count }
    /// Low enough for a small screen; the list takes what is left.
    private static var height: CGFloat { min(700, (NSScreen.main?.visibleFrame.height ?? 800) - 60) }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmedName.isEmpty && (trimmedName != board.title || icon != board.icon) }
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var sections: [(title: String, logos: [String])] {
        guard !query.isEmpty else { return ProgramLogos.categories.filter { category == nil || $0.title == category } }
        // The exact name first, then names that start with the search.
        func rank(_ logo: String) -> Int {
            let title = ProgramLogos.title(logo)
            if title.localizedCaseInsensitiveCompare(query) == .orderedSame { return 0 }
            return title.range(of: query, options: [.caseInsensitive, .anchored]) != nil ? 1 : 2
        }
        let found = ProgramLogos.categories.flatMap(\.logos).filter {
            $0.localizedCaseInsensitiveContains(query) || ProgramLogos.title($0).localizedCaseInsensitiveContains(query)
        }
        guard !found.isEmpty else { return [] }
        let ranked = (0...2).flatMap { step in found.filter { rank($0) == step } }
        return [(found.count == 1 ? "1 result" : "\(found.count) results", ranked)]
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            preview
            Divider()
            VStack(spacing: 10) {
                searchField
                if query.isEmpty { categoryRow }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
            .background(Self.library)
            iconList
        }
        .frame(width: 460, height: Self.height)
        // A step above the library, which some systems draw in the window's own color.
        .background(Color.primary.opacity(0.05)).background(Color(nsColor: .windowBackgroundColor))
        .onAppear { focus = .name }
    }

    private var titleBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                    .frame(width: 32, height: 32).background(Self.field, in: Circle())
            }
            .buttonStyle(HoverButtonStyle(cornerRadius: 16))
            .keyboardShortcut(.cancelAction).help("Cancel").accessibilityLabel("Cancel")
            Spacer()
            Text("Edit Group").bananaTypography(.secondary).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { save(trimmedName, icon); dismiss() } label: {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(canSave ? accent.readableInk : Color.secondary)
                    .frame(width: 32, height: 32).background(canSave ? accent : Self.field, in: Circle())
            }
            .buttonStyle(HoverButtonStyle(cornerRadius: 16))
            .keyboardShortcut(.defaultAction).disabled(!canSave).help("Save").accessibilityLabel("Save")
        }.padding([.horizontal, .top], 14)
    }

    /// The icon and name as they will be, with the name edited in place.
    private var preview: some View {
        VStack(spacing: 0) {
            let tile = RoundedRectangle(cornerRadius: 24, style: .continuous)
            if let icon {
                ProgramLogo(name: icon, size: 48).foregroundStyle(accent.readableInk)
                    .frame(width: 88, height: 88)
                    .background {
                        tile.fill(accent)
                            .overlay(tile.fill(LinearGradient(colors: [.white.opacity(0.14), .black.opacity(0.06)],
                                                              startPoint: .top, endPoint: .bottom)))
                            .overlay(tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .black.opacity(0.12)],
                                                                      startPoint: .top, endPoint: .bottom)))
                            .shadow(color: .black.opacity(0.22), radius: 10, y: 6)
                    }
            } else {
                tile.strokeBorder(Color.primary.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: 88, height: 88).accessibilityHidden(true)
            }
            // Room for the pencil beside a long name.
            nameField.padding(.top, 14).padding(.horizontal, 60)
            Group {
                if let icon {
                    Button { self.icon = nil } label: {
                        HStack(spacing: 7) {
                            Text(verbatim: ProgramLogos.title(icon)).bananaTypography(.secondary)
                            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                        }.padding(.horizontal, 11).frame(height: 26)
                    }
                    .buttonStyle(HoverButtonStyle(cornerRadius: 13))
                    .help("Remove icon").accessibilityLabel("Remove icon, " + ProgramLogos.title(icon))
                } else {
                    Text("No icon").bananaTypography(.secondary).frame(height: 26)
                }
            }.foregroundStyle(.secondary).padding(.top, 2)
        }.padding(.top, 12).padding(.bottom, 20)
    }

    private var nameField: some View {
        // The hidden copy makes the field as wide as the name. Fields draw without kerning.
        Text(verbatim: name.isEmpty ? "Group name" : name).font(.bananaRole(.pageTitle)).lineLimit(1).hidden()
            .padding(.horizontal, 16).frame(minWidth: 120).frame(height: 42)
            .overlay {
                TextField("Group name", text: $name).textFieldStyle(.plain).bananaTypography(.pageTitle)
                    .multilineTextAlignment(.center).focused($focus, equals: .name).padding(.horizontal, 8)
            }
            .background(focus == .name ? Self.field : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(focus == .name ? accent : .clear, lineWidth: 2).allowsHitTesting(false)
            }
            .overlay(alignment: .trailing) {
                if focus != .name {
                    Button { focus = .name } label: {
                        Image(systemName: "pencil").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(HoverButtonStyle()).help("Rename").accessibilityHidden(true).offset(x: 26)
                }
            }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search \(Self.iconCount) icons", text: $search).textFieldStyle(.plain).focused($focus, equals: .search)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 12)).help("Clear search").accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 36)
        .background(Self.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(focus == .search ? accent : .clear, lineWidth: 2).allowsHitTesting(false)
        }
    }

    private var categoryRow: some View {
        HStack(spacing: 0) {
            ForEach([nil] + ProgramLogos.categories.map { Optional($0.title) }, id: \.self) { item in
                let selected = category == item
                if item != nil { Spacer(minLength: 0) }
                Button { category = item } label: {
                    Text(verbatim: item ?? "All").bananaTypography(.caption).fixedSize()
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(selected ? Self.field : .clear, in: Capsule())
                }
                .buttonStyle(HoverButtonStyle(cornerRadius: 14))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var iconList: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 4, pinnedViews: .sectionHeaders) {
                ForEach(sections, id: \.title) { section in
                    Section {
                        ForEach(section.logos, id: \.self, content: iconButton)
                    } header: {
                        Text(verbatim: section.title).bananaTypography(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 4).padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading).background(Self.library)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }.padding(.horizontal, 16).padding(.bottom, 28)
            if sections.isEmpty {
                Text("No icons match “\(query)”").foregroundStyle(.secondary).padding(.top, 60)
            }
        }
        // Another category or search starts at the top.
        .id("\(category ?? "")/\(query)")
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [Self.library.opacity(0), Self.library], startPoint: .top, endPoint: .bottom)
                .frame(height: 36).allowsHitTesting(false)
        }
        .background(Self.library)
    }

    private func iconButton(_ logo: String) -> some View {
        let selected = icon == logo
        let tile = RoundedRectangle(cornerRadius: SurfaceRadius.panel, style: .continuous)
        return Button { icon = logo } label: {
            VStack(spacing: 6) {
                ProgramLogo(name: logo, size: 24)
                Text(verbatim: ProgramLogos.title(logo)).bananaTypography(.caption, size: 11).lineLimit(1)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
            .frame(maxWidth: .infinity).frame(height: 64)
            .background(selected ? accent.opacity(0.16) : .clear, in: tile)
            .overlay(tile.strokeBorder(selected ? accent : .clear, lineWidth: 1.5))
        }
        .buttonStyle(HoverButtonStyle(cornerRadius: SurfaceRadius.panel))
        .help(ProgramLogos.title(logo)).accessibilityLabel(ProgramLogos.title(logo))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct TerminalTabStrip: View {
    @ObservedObject private var drag = WorkspaceTabDrag.shared
    @ObservedObject private var held = HeldModifiers.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var navigationKeys = NavigationKeys.shared
    private enum Anchor: Hashable { case page(group: Int, slot: Int), terminal(Int) }
    @Namespace private var insertionMotion

    private struct PageItem: Identifiable {
        let index: Int
        let slots: [Int]
        var id: Int { slots.first ?? -1 }
    }

    private func pages(in board: ActivityBoard) -> [PageItem] {
        board.paginatedSlots.enumerated().map { PageItem(index: $0.offset, slots: Array($0.element)) }
    }

    private enum TabFocus: Hashable { case title(Anchor), close(Anchor) }
    @FocusState private var focus: TabFocus?
    /// Pages opened by the pointer. They stay open until it leaves the row: one that
    /// closed behind it would pull the next page from under the pointer.
    @State private var openedPages: Set<Anchor> = []
    @State private var rowUnhover: DispatchWorkItem?

    private func rowHover(inside: Bool) {
        rowUnhover?.cancel()
        rowUnhover = nil
        if inside {
            // The current page stays open too when another one is picked.
            let board = state.activityBoards.current
            openedPages.insert(.page(group: board.id, slot: board.visibleSlots.first ?? -1))
            return
        }
        let close = DispatchWorkItem {
            rowUnhover = nil
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.10)) { openedPages = [] }
        }
        rowUnhover = close
        DispatchQueue.main.asyncAfter(deadline: .now() + WorkspaceState.groupTabHoverGrace, execute: close)
    }
    @State private var hovered: Anchor?

    private func revealsClose(_ item: Anchor) -> Bool {
        hovered == item || focus == .title(item) || focus == .close(item)
    }

    private func track(_ item: Anchor, inside: Bool) {
        if inside { hovered = item } else if hovered == item { hovered = nil }
    }

    private var showsPageGroups: Bool {
        let board = state.activityBoards.current
        return !board.isAllSingle && board.pageCount > 1
    }

    private var scrollAnchor: Anchor? {
        let board = state.activityBoards.current
        if case .shell(let id) = state.selected { return .terminal(id) }
        if showsPageGroups { return .page(group: board.id, slot: board.visibleSlots.first ?? -1) }
        if board.isAllSingle, let slot = board.visibleSlots.first,
           let tab = state.tab(slot: slot) { return .terminal(tab.id) }
        return nil
    }

    @ObservedObject var state: WorkspaceState
    let select: (WorkspaceTab) -> Void
    let focusTerminal: (Int) -> Void
    let close: (Int) -> Void
    let move: (Int, Int) -> Void
    private var draggedSlots: [Int] {
        guard let payload = drag.payload, payload.sourceWindow == state.id else { return [] }
        return payload.slots
    }
    var receivePage: (WorkspaceDragPayload, Int, Int) -> Bool
    var receiveTerminal: (WorkspaceDragPayload, Int, Int) -> Bool

    private func draggedPage(in board: ActivityBoard) -> Int? {
        guard let payload = drag.payload, payload.isPage, payload.sourceWindow == state.id,
              payload.sourceGroup == board.id else { return nil }
        return board.paginatedSlots.firstIndex { $0.elementsEqual(payload.slots) }
    }

    private func receiveInList(_ payload: WorkspaceDragPayload) -> Bool {
        let board = state.activityBoards.current
        if payload.sourceWindow == state.id, payload.sourceGroup == board.id,
           let slot = payload.slots.first, board.visibleSlots.contains(slot),
           let source = state.tab(slot: slot),
           let last = board.visibleSlots.last.flatMap({ slot in state.tab(slot: slot) }) {
            guard source.id != last.id else { return false }
            move(source.id, last.id)
            return true
        }
        return receivePage(payload, board.id, board.page)
    }

    private func pageTab(_ page: Int, board: ActivityBoard, pageSlots: [Int], totalPages: Int, anchor: Int, sourcePage: Int?, expanded: Bool) -> some View {
        let active = page == board.page
        let item = Anchor.page(group: board.id, slot: anchor)
        return HStack(spacing: 0) {
            pageTitle(page, board: board, pageSlots: pageSlots, totalPages: totalPages, item: item)
            pageCloseButton(page, pageSlots: pageSlots, item: item)
        }
        .foregroundStyle(active ? Color.primary : Color.primary.opacity(0.58))
        .background(Color.primary.opacity(active ? 0.075 : 0.035), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(active ? 0.11 : 0.06), lineWidth: 1).allowsHitTesting(false))
        .animation(TabMotion.hover, value: revealsClose(item))
        .frame(height: BrowserTabMetrics.height)
        .background { BananaHoverTracker { track(item, inside: $0) } }
        .modifier(TabDragSource(lifted: drag.payload?.isPage == true && sourcePage == page))
    }

    // Separate from `pageTab`: older Swift compilers can't type-check them as one expression.
    private func pageTitle(_ page: Int, board: ActivityBoard, pageSlots: [Int], totalPages: Int, item: Anchor) -> some View {
        let active = page == board.page
        let alerts = state.unseenAlerts(in: pageSlots)
        let countLabel = "\(pageSlots.count) " + (pageSlots.count == 1 ? "terminal" : "terminals")
            + (alerts > 0 ? " · " + AlertCountBadge.label(alerts) : "")
        let shortcutHint: String = GridTabKind.page.hint(at: page)
        let help: String = "Page \(page + 1) of \(totalPages) · \(countLabel)\(shortcutHint) · Drag to reorder, move to another window, or outside to open in a new window"
        return HStack(spacing: 6) {
                Circle().fill(active ? sessionAccent : Color.primary.opacity(0.32)).frame(width: 5, height: 5)
                Text("Page \(page + 1)").tabTypography(.title(selected: active)).monospacedDigit()
                if alerts > 0 { AlertCountBadge(count: alerts) }
                if held.showsHints(for: .page), let shortcut = GridTabKind.page.shortcut(at: page) {
                    TabShortcutLabel(keys: shortcut).opacity(0.7)
                }
            }
            .fixedSize().padding(.leading, 10).padding(.trailing, 3).frame(height: 22)
            .contentShape(Capsule())
        .overlay {
            WorkspaceItemDragArea(title: "Page \(page + 1)", payload: WorkspaceDragPayload(
                sourceWindow: state.id, sourceGroup: board.id, slots: pageSlots, isPage: true),
                dropTarget: .page(state.id, board.id, page), receive: { receivePage($0, board.id, page) }) {
                if state.navigate(.page, to: .index(page)) { select(.activity) }
            }.accessibilityHidden(true)
        }
        .focused($focus, equals: .title(item))
        .accessibilityElement(children: .ignore)
        .help(help)
        .accessibilityLabel("Page \(page + 1) of \(totalPages)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if state.navigate(.page, to: .index(page)) { select(.activity) } }
        .accessibilityValue(countLabel)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func pageCloseButton(_ page: Int, pageSlots: [Int], item: Anchor) -> some View {
        Button {
            let ids = pageSlots.compactMap { state.tab(slot: $0)?.id }
            guard !ids.isEmpty else { return }
            CloseConfirmation.page.ask("Close Page \(page + 1)?",
                message: "Terminals to close: \(ids.count). Running processes in these terminals will stop.") {
                ids.forEach(close)
            }
        } label: {
            PageCloseIcon().opacity(revealsClose(item) ? 1 : 0)
        }.buttonStyle(.plain)
        .focused($focus, equals: .close(item))
        .allowsHitTesting(revealsClose(item))
        .help("Close page and its terminals")
        .accessibilityLabel("Close page \(page + 1)")
        .padding(.trailing, 4)
    }

    private func isSelected(_ tab: TabActivity, in board: ActivityBoard) -> Bool {
        let visibleSingle = board.visibleGrid == .single && board.visibleSlots.first == tab.shortcutSlot
        return state.selected == .shell(tab.id) || (state.selected == .activity && (state.activityTerminal == tab.id || visibleSingle))
    }

    /// A subtle line between two inactive tabs, hidden next to a selected or hovered one.
    private func separator(between left: TabActivity, and right: TabActivity, in board: ActivityBoard) -> some View {
        let hidden = [left, right].contains { isSelected($0, in: board) || hovered == .terminal($0.id) }
        return Rectangle().fill(Color.primary.opacity(hidden ? 0 : 0.12))
            .frame(width: 1, height: 12)
            .frame(height: BrowserTabMetrics.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func terminalTab(_ tab: TabActivity) -> some View {
        let board = state.activityBoards.current
        let item = Anchor.terminal(tab.id)
        let selected = isSelected(tab, in: board)
        let page: Int? = board.isAllSingle ? nil : board.page(containing: tab.shortcutSlot)
        return terminalFace(tab, board: board, item: item, selected: selected)
            .modifier(TabDragSource(lifted: draggedSlots.contains(tab.shortcutSlot)))
            .overlay { terminalOutlines(tab, board: board) }
            .overlay(alignment: .leading) {
                if drag.target == .terminal(state.id, board.id, tab.shortcutSlot) {
                    TabInsertionMarker().matchedGeometryEffect(id: "item-insertion", in: insertionMotion)
                }
            }
            .modifier(ReorderableTab(item: .terminal(state.id, board.id, tab.shortcutSlot), page: page,
                                     zIndex: selected ? 1 : 0) { source in
                reorderTerminal(source, onto: tab, in: board)
            })
            .transition(TabMotion.insertion)
            .id(item)
    }

    // The tab's parts are separate, like `pageTitle`: older Swift compilers can't
    // type-check them as one expression.
    private func terminalFace(_ tab: TabActivity, board: ActivityBoard, item: Anchor, selected: Bool) -> some View {
        HStack(spacing: 0) {
            terminalTitle(tab, board: board, item: item, selected: selected)
            terminalCloseButton(tab, item: item, selected: selected)
        }
        .frame(width: BrowserTabMetrics.width, height: BrowserTabMetrics.height)
        .browserTabFace(selected: selected)
        .background { BananaHoverTracker { track(item, inside: $0) } }
    }

    private func terminalTitle(_ tab: TabActivity, board: ActivityBoard, item: Anchor, selected: Bool) -> some View {
        let shortcutHint: String = state.terminalShortcutIndex(for: tab.shortcutSlot).map { ShellTabShortcuts.hint(at: $0) } ?? ""
        let usage: String = tab.resources.map { "\n" + $0.detail } ?? ""
        let help: String = tab.name + shortcutHint + usage
        return terminalLabel(tab, selected: selected)
            .focused($focus, equals: .title(item))
            .overlay { terminalDragArea(tab, board: board) }
            .accessibilityElement(children: .combine)
            .accessibilityValue(state.alertLabel(for: tab.id))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { focusTerminal(tab.id) }
            .accessibilityAction(named: Text("Toggle selection")) { state.toggleSelection(tab.id) }
            .help(help)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func terminalLabel(_ tab: TabActivity, selected: Bool) -> some View {
        HStack(spacing: 6) {
            tab.icon(fallback: "terminal.fill", size: 15)
                .font(.system(size: 11.5)) // typography: system — sizes the SF Symbol fallback of a program logo
                .foregroundStyle(selected ? sessionAccent : Color.secondary)
                .accessibilityHidden(true)
            tab.titleLabel(selected: selected)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let resources = tab.resources, resources.isHot {
                Text(verbatim: resources.cpuLabel)
                    .bananaTypography(.badge, size: 10).monospacedDigit()
                    .foregroundStyle(.orange)
                    .accessibilityLabel("CPU " + resources.cpuLabel)
            }
            // Only while the modifier is held, when the hint is useful.
            if held.showsHints(for: .terminal),
               let shortcutIndex = state.terminalShortcutIndex(for: tab.shortcutSlot),
               ShellTabShortcuts.keys.indices.contains(shortcutIndex) {
                TabShortcutLabel(keys: navigationKeys.modifier(.terminal).symbol + ShellTabShortcuts.keys[shortcutIndex])
            }
        }
        .lineLimit(1).padding(.leading, 12).padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: BrowserTabMetrics.height)
        .contentShape(Rectangle())
    }

    private func terminalDragArea(_ tab: TabActivity, board: ActivityBoard) -> some View {
        let payload = WorkspaceDragPayload(sourceWindow: state.id, sourceGroup: board.id, slots: [tab.shortcutSlot], isPage: false)
        return WorkspaceItemDragArea(title: tab.name, payload: payload,
            dropTarget: .terminal(state.id, board.id, tab.shortcutSlot), receive: { payload in
                receiveTerminal(payload, board.id, tab.shortcutSlot)
            }, commandSelect: { state.toggleSelection(tab.id) }) {
            state.clickOutsideSelection(tab.id)
            focusTerminal(tab.id)
        }.accessibilityHidden(true)
    }

    private func terminalCloseButton(_ tab: TabActivity, item: Anchor, selected: Bool) -> some View {
        let shown = selected || revealsClose(item)
        return Button { close(tab.id) } label: {
            TabActionIcon(width: 19, height: 19, glyph: 7.5).opacity(shown ? 1 : 0)
        }.buttonStyle(.plain)
            .focused($focus, equals: .close(item))
            .allowsHitTesting(shown)
            .help("Close tab").accessibilityLabel("Close tab")
            .padding(.trailing, 5)
    }

    /// Around the tab: an unseen alert or a selection, and over it the drop target.
    private func terminalOutlines(_ tab: TabActivity, board: ActivityBoard) -> some View {
        let marked: Color = state.hasUnseenAlerts(tab.id) ? AlertCountBadge.outline
            : state.selectedTerminals.contains(tab.id) ? sessionAccent : .clear
        let targeted: Color = drag.target == .terminal(state.id, board.id, tab.shortcutSlot) ? sessionAccent : .clear
        return ZStack {
            Capsule().strokeBorder(marked, lineWidth: 1.5)
            Capsule().strokeBorder(targeted, lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }

    private func reorderTerminal(_ source: WorkspaceTabDrag.Target, onto tab: TabActivity, in board: ActivityBoard) -> Bool {
        guard case let .terminal(_, _, slot) = source else { return false }
        // One terminal to a page: the order of the tabs is the order of the pages.
        if board.isAllSingle, let from = board.page(containing: slot), let to = board.page(containing: tab.shortcutSlot) {
            return state.activityBoards.reorderPage(in: board.id, from: from, to: to)
        }
        return receiveTerminal(WorkspaceDragPayload(sourceWindow: state.id, sourceGroup: board.id, slots: [slot], isPage: false),
                               board.id, tab.shortcutSlot)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .center, spacing: showsPageGroups ? 10 : 4) {
                    let board = state.activityBoards.current
                    let pageItems = pages(in: board)
                    let sourcePage = draggedPage(in: board)
                    let grouped = !board.isAllSingle && pageItems.count > 1
                    ForEach(pageItems) { item in
                        let page = item.index
                        let group = Anchor.page(group: board.id, slot: item.id)
                        let slots = item.slots
                        // A page moves as it is, open or closed; only a terminal keeps its page open.
                        let draggingFromPage = drag.payload?.isPage == false && draggedSlots.contains(where: slots.contains)
                        let expanded = !grouped || page == board.page || openedPages.contains(group) || draggingFromPage
                        HStack(spacing: 4) {
                            if grouped {
                                pageTab(page, board: board, pageSlots: slots, totalPages: pageItems.count,
                                        anchor: item.id, sourcePage: sourcePage, expanded: expanded).id(group)
                            }
                            if expanded {
                                let tabs = slots.compactMap { state.tab(slot: $0) }
                                HStack(spacing: 3) {
                                    ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                                        if index > 0 { separator(between: tabs[index - 1], and: tab, in: board) }
                                        terminalTab(tab)
                                    }
                                }
                                .transition(.offset(x: -6).combined(with: .opacity))
                            }
                        }
                        .overlay(Capsule().strokeBorder(
                            drag.target == .page(state.id, board.id, page) ? sessionAccent : .clear, lineWidth: 2)
                            .allowsHitTesting(false))
                        .contentShape(Rectangle())
                        .onHover { inside in
                            // Pages keep their widths while one is dragged past them.
                            guard inside, grouped, drag.payload?.isPage != true, !openedPages.contains(group) else { return }
                            withAnimation(reduceMotion || drag.payload != nil ? nil : .easeOut(duration: 0.14)) {
                                _ = openedPages.insert(group)
                            }
                        }
                        .modifier(ReorderableTab(item: .page(state.id, board.id, page), pageSlots: slots) { source in
                            guard case let .page(_, _, from) = source else { return false }
                            return state.activityBoards.reorderPage(in: board.id, from: from, to: page)
                        })
                        .transition(TabMotion.insertion)
                    }
                }.padding(.horizontal, 8)
                 .frame(maxHeight: .infinity, alignment: .center)
                 .animation(TabMotion.settle, value: state.activityBoards.current.slots)
                 .animation(TabMotion.settle, value: state.activityBoards.current.pageBreaks)
            }.frame(minWidth: 80)
             .background {
                 let board = state.activityBoards.current
                 WorkspaceListDropArea(target: .list(state.id, board.id, board.page), receive: receiveInList)
             }
             .overlay(Capsule().strokeBorder(
                drag.target == .list(state.id, state.activityBoards.current.id, state.activityBoards.current.page) ? sessionAccent : .clear,
                lineWidth: 1.5).allowsHitTesting(false))
             .onHover { rowHover(inside: $0) }
             .onAppear { if let anchor = scrollAnchor { proxy.scrollTo(anchor) } }
             .onChange(of: scrollAnchor) { if let anchor = $0 { proxy.scrollTo(anchor) } }
        }
    }
}

struct ActivityPanel: View {
    @ObservedObject private var drag = WorkspaceTabDrag.shared
    @ObservedObject private var navigationKeys = NavigationKeys.shared
    @ObservedObject private var themes = ThemeStore.shared
    @ObservedObject var state: WorkspaceState
    let terminalView: (Int) -> NSView?
    let close: (Int) -> Void
    /// Fills the empty group with terminals in the picked layout.
    let create: (ActivityGrid) -> Void
    /// Turns the empty group into one of the app's own pages, such as Settings.
    let showPage: (AppPage) -> Void
    let releaseFocus: () -> Void
    let expand: (Int) -> Void
    /// A terminal from another window dropped on a card: payload, group, target terminal slot, zone.
    var receiveCard: (WorkspaceDragPayload, Int, Int, ActivityDropZone) -> Bool = { _, _, _, _ in false }

    private var board: ActivityBoard { state.activityBoards.current }

    /// Each floating tile shares its group's exact terminal theme color, removing any gray bezel clash.
    private var tileSurfaceColor: NSColor {
        if let scheme = themes.scheme(for: board.colorScheme) { return scheme.backgroundColor }
        if board.colorScheme == TerminalTheme.defaultScheme {
            return PromptSetup.background(forShell: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        }
        return state.tabColor
    }

    private static func isLightColor(_ color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB) else { return false }
        return 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent > 0.62
    }

    private func blur() {
        state.activityTerminal = nil
        releaseFocus()
    }

    /// Clicking a card's title puts the keyboard in its terminal, even when the
    /// card is already the active one but typing had moved elsewhere.
    private func focus(_ tab: TabActivity) {
        state.clickOutsideSelection(tab.id)
        state.activityBoards.reveal(tab.shortcutSlot)
        state.activityTerminal = tab.id
        if let terminal = terminalView(tab.id) { terminal.window?.makeFirstResponder(terminal) }
    }

    /// Keeps the keyboard in a selected terminal, so typing reaches the selection at once.
    private func toggleSelection(_ tab: TabActivity) {
        state.toggleSelection(tab.id)
        let selection = state.selectedTerminals
        guard !selection.isEmpty else { return }
        let current = state.activityTerminal.flatMap { selection.contains($0) ? state.tab(id: $0) : nil }
        let shown = board.visibleSlots.lazy.compactMap { state.tab(slot: $0) }.first { selection.contains($0.id) }
        if let target = current ?? shown { focus(target) }
    }

    private func toggleFocus(_ tab: TabActivity) {
        if state.activityTerminal == tab.id { blur() }
        else {
            state.activityBoards.reveal(tab.shortcutSlot)
            state.activityTerminal = tab.id
        }
    }

    // The slim tabs' list floats over the cards, which would still notice the pointer.
    var body: some View { cards.allowsHitTesting(!state.pointerOnFlyout) }

    private var cards: some View {
        VStack(spacing: 8) {
            if board.slots.isEmpty {
                GroupLayoutChooser(open: create, show: showPage).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geometry in
                    let layout = ActivityTileLayout(viewport: geometry.size, grid: board.visibleGrid, count: board.visibleSlots.count)
                    ScrollView(.vertical) {
                        ZStack(alignment: .topLeading) {
                            ForEach(Array(board.visibleSlots.enumerated()), id: \.element) { index, slot in
                                if let tab = state.tab(slot: slot), layout.frames.indices.contains(index) {
                                    let frame = layout.frames[index]
                                    card(tab, size: frame.size).frame(width: frame.width, height: frame.height)
                                        .offset(x: frame.minX, y: frame.minY)
                                        .zIndex(state.activityTerminal == tab.id ? 1 : 0)
                                }
                            }
                            ForEach(Array(layout.dividerLines.enumerated()), id: \.offset) { _, line in
                                LayoutDivider(sideBySide: line.direction == .horizontal, frame: line.frame) { delta in
                                    state.activityBoards.setLayout(layout.resized(line, by: delta), on: board.page)
                                } reset: {
                                    state.activityBoards.setLayout(layout.evened(line), on: board.page)
                                }
                            }
                        }
                        .frame(width: layout.contentSize.width, height: layout.contentSize.height, alignment: .topLeading)
                    }
                }
            }
        }
        // It reaches into the title bar's empty space.
        .ignoresSafeArea()
        .onReceive(state.focusActivityTerminal) { id in
            guard state.selected == .activity, let tab = state.tab(id: id) else { return }
            toggleFocus(tab)
        }
    }

    @ViewBuilder
    private func cardTitle(_ tab: TabActivity, width: CGFloat, focused: Bool, picked: Bool, lightSurface: Bool) -> some View {
        let label = TerminalTitleLabel(state: state, tab: tab, width: width, focused: focused, picked: picked,
                                       lightSurface: lightSurface, spatialPill: true, showsShortcut: false,
                                       groupTitle: board.title)

        label.overlay {
            WorkspaceItemDragArea(title: tab.name, payload: WorkspaceDragPayload(
                sourceWindow: state.id, sourceGroup: board.id, slots: [tab.shortcutSlot], isPage: false),
                doubleSelect: board.visibleGrid == .single ? nil : { expand(tab.id) },
                commandSelect: { toggleSelection(tab) }) { focus(tab) }
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(state.alertLabel(for: tab.id))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { focus(tab) }
        .accessibilityAction(named: Text("Expand terminal")) { expand(tab.id) }
        .accessibilityAction(named: Text("Toggle selection")) { toggleSelection(tab) }
        .help(tab.details)
        .modifier(TerminalUsageButton(tab: tab, resize: .init(title: "Expand Terminal", symbol: "arrow.up.left.and.arrow.down.right") { expand(tab.id) },
                                      close: { close(tab.id) }))
        .modifier(TerminalBranchButton(tab: tab))
        .modifier(TabDragSource(lifted: drag.payload?.sourceWindow == state.id &&
            drag.payload?.isPage == false && drag.payload?.slots.contains(tab.shortcutSlot) == true))
    }

    private func cardMenu(_ tab: TabActivity, focused: Bool) -> [BananaMenuSection] {
        let groups = state.activityBoards.boards.filter { $0.id != board.id }.map { target in
            ShellMenuLine(title: target.title, logo: target.icon, symbol: target.appPage?.icon ?? "square.grid.2x2",
                          value: target.number.map(String.init)) {
                if focused { blur() }
                state.activityBoards.move(tab.shortcutSlot, to: target.id)
            }
        }
        return [
            .actions([
                .init(title: "Select All Terminals on Page", symbol: "checkmark.rectangle.stack", enabled: board.visibleSlots.count > 1) {
                    state.selectTerminals(board.visibleSlots.compactMap { state.tab(slot: $0)?.id })
                    focus(tab)
                },
                .init(title: "Clear Selection", symbol: "xmark.rectangle", enabled: !state.selectedTerminals.isEmpty) { state.clearSelection() }
            ]),
            .rows(groups.isEmpty ? [] : [.init(title: "Move to Group", symbol: "arrow.right.square",
                                               command: .open(.lines(title: "Move to Group", groups)))])
        ]
    }

    private func card(_ tab: TabActivity, size: CGSize) -> some View {
        let surface = tileSurfaceColor
        let lightSurface = Self.isLightColor(surface)
        let focused = state.activityTerminal == tab.id
        let picked = state.selectedTerminals.contains(tab.id)
        let dimInactive = board.visibleSlots.count > 1 && state.activityTerminal != nil && !focused && !picked
        return ActivityTileCard(
            surface: Color(nsColor: surface),
            lightSurface: lightSurface,
            focused: focused,
            picked: picked,
            alerted: state.hasUnseenAlerts(tab.id),
            dimInactive: dimInactive,
            shortcut: state.terminalShortcutIndex(for: tab.shortcutSlot).flatMap {
                ShellTabShortcuts.keys.indices.contains($0)
                    ? navigationKeys.modifier(.terminal).symbol + ShellTabShortcuts.keys[$0]
                    : nil
            },
            showsShortcut: size.width >= 150,
            titleView: { cardTitle(tab, width: size.width, focused: focused, picked: picked, lightSurface: lightSurface) },
            expandAction: { expand(tab.id) },
            closeAction: { close(tab.id) },
            tabName: tab.name,
            contextMenu: { cardMenu(tab, focused: focused) },
            terminalContent: {
                if state.selected == .activity, let terminal = terminalView(tab.id) {
                    ActivityTerminal(terminal: terminal, size: ActivityTileLayout.terminalSize(for: size), isVisible: {
                        state.selected == .activity && state.activityBoards.current.visibleSlots.contains(tab.shortcutSlot)
                    }, wantsFocus: {
                        state.selected == .activity && state.activityTerminal == tab.id
                    }).padding([.horizontal, .bottom], ActivityTileLayout.inset)
                } else {
                    Spacer(minLength: 0)
                }
            },
            dropOverlay: {
                let target = WorkspaceTabDrag.Target.card(state.id, board.id, tab.shortcutSlot)
                ZStack {
                    CardDropArea(target: target) { payload, edge in
                        guard let slot = payload.slots.first else { return false }
                        guard payload.sourceWindow == state.id else {
                            return receiveCard(payload, board.id, tab.shortcutSlot, edge.zone)
                        }
                        return withAnimation(TabMotion.settle) {
                            state.activityBoards.drop(slot, onto: tab.shortcutSlot, zone: edge.zone)
                        }
                    }
                    if drag.target == target, let edge = drag.cardEdge { CardDropPreview(edge: edge) }
                }
                .allowsHitTesting(false)
            }
        )
    }
}

/// Floating spatial terminal tile: theme-matched background, translucent top pill header,
/// hover-revealed window controls, specular top highlight, and soft accent focus halo.
private struct ActivityTileCard<Title: View, TerminalContent: View, DropOverlay: View>: View {
    let surface: Color
    let lightSurface: Bool
    let focused: Bool
    let picked: Bool
    /// It has alerts the user has not looked at.
    let alerted: Bool
    let dimInactive: Bool
    let shortcut: String?
    let showsShortcut: Bool
    @ViewBuilder let titleView: () -> Title
    let expandAction: () -> Void
    let closeAction: () -> Void
    let tabName: String
    let contextMenu: () -> [BananaMenuSection]
    @ViewBuilder let terminalContent: () -> TerminalContent
    @ViewBuilder let dropOverlay: () -> DropOverlay

    @State private var isHovered = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private var ink: Color { lightSurface ? Color.black : Color.white }
    private var showsActions: Bool { isHovered || voiceOverEnabled }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SurfaceRadius.terminalCard, style: .continuous)
        // Alerts come first: the outline is their only mark on the terminal.
        let borderColor: Color = alerted ? AlertCountBadge.outline
            : picked ? sessionAccent
            : focused ? sessionAccent.opacity(0.86)
            : ink.opacity(isHovered ? 0.18 : 0.10)
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                titleView()
                if showsActions {
                    HStack(spacing: 2) {
                        Button(action: expandAction) {
                            TabActionIcon(symbol: "arrow.up.left.and.arrow.down.right", width: 20, height: 22, font: .caption)
                                .foregroundStyle(ink.opacity(0.68))
                        }
                        .buttonStyle(.plain)
                        .help("Expand terminal")
                        .accessibilityLabel("Expand " + tabName)
                        Button(action: closeAction) {
                            TabActionIcon(width: 20, height: 22, font: .caption)
                                .foregroundStyle(ink.opacity(0.68))
                        }
                        .buttonStyle(.plain)
                        .help("Close terminal")
                        .accessibilityLabel("Close " + tabName)
                    }
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else if showsShortcut, let shortcut {
                    Text(verbatim: shortcut)
                        .tabTypography(.shortcut)
                        .foregroundStyle(focused ? sessionAccent : ink.opacity(0.48))
                        .fixedSize()
                        .transition(.opacity)
                }
            }
            .animation(TabMotion.hover, value: showsActions)
            .padding(.horizontal, 10)
            .frame(height: ActivityTileLayout.header)
            .background {
                LinearGradient(
                    colors: [
                        picked ? sessionAccent.opacity(0.24)
                            : ink.opacity(lightSurface ? (focused ? 0.04 : 0.025) : (focused ? 0.05 : 0.025)),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .shellContextMenu(contextMenu)

            terminalContent()
        }
        .background(surface)
        .overlay {
            if dimInactive {
                Color.black.opacity(lightSurface ? 0.03 : 0.09)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(shape)
        // Subtle specular top rim gives the floating tile spatial depth.
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        ink.opacity(lightSurface ? 0.06 : (focused ? 0.16 : 0.07)),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .center
                ),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        }
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: picked ? 2 : (focused || alerted ? 1.5 : 1))
                .allowsHitTesting(false)
        }
        .overlay { dropOverlay() }
        .shadow(color: focused || picked ? sessionAccent.opacity(lightSurface ? 0.20 : 0.30) : .black.opacity(lightSurface ? 0.08 : 0.22),
                radius: focused || picked ? 7 : 4, y: 1)
        .onHover { isHovered = $0 }
        .animation(TabMotion.hover, value: focused)
        .animation(TabMotion.hover, value: alerted)
        .animation(TabMotion.hover, value: isHovered)
    }
}

/// The gap between two lines of a page: drag it to resize them, double-click to even them out.
private struct LayoutDivider: View {
    /// True between terminals side by side, so the gap runs top to bottom.
    let sideBySide: Bool
    let frame: CGRect
    let move: (CGFloat) -> Void
    let reset: () -> Void
    @State private var applied: CGFloat = 0
    @State private var hovered = false

    var body: some View {
        let columns = sideBySide
        // A wider grip than the gap itself, centered on it.
        let grip = frame.insetBy(dx: columns ? -3 : 0, dy: columns ? 0 : -3)
        Rectangle().fill(sessionAccent.opacity(hovered ? 0.55 : 0))
            .frame(width: columns ? 2 : nil, height: columns ? nil : 2)
            .frame(width: grip.width, height: grip.height)
            .contentShape(Rectangle())
            .offset(x: grip.minX, y: grip.minY)
            .onHover { inside in
                hovered = inside
                if inside { (columns ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let total = columns ? value.translation.width : value.translation.height
                    move(total - applied)
                    applied = total
                }
                .onEnded { _ in applied = 0 })
            .onTapGesture(count: 2, perform: reset)
            .help("Drag to resize; double-click to even out")
            .accessibilityHidden(true)
    }
}

/// Plan limits and CPU as small bars, with memory as a number: it has no limit to measure against.
/// A limit's bar shows what is left, so it empties like a battery; the CPU bar fills up to one full core.
struct TerminalUsageMeters: View {
    let limits: [ClaudeLimits.Remaining]
    let resources: ProcessResources?
    let ink: Color
    /// Limits side by side in larger type, for the title bar.
    var inline = false

    /// Two short lines, limits beside CPU and memory, to leave room for the title.
    var body: some View {
        HStack(spacing: inline ? 12 : 10) {
            if inline {
                ForEach(limits, id: \.period) { limit in
                    HStack(spacing: 5) {
                        meter(limit.period, value: limit.label, fraction: limit.percent.map { $0 / 100 }, tint: Self.tint(left: limit.percent))
                    }
                }
            } else if !limits.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 1) {
                    ForEach(limits, id: \.period) { limit in
                        meter(limit.period, value: limit.label, fraction: limit.percent.map { $0 / 100 }, tint: Self.tint(left: limit.percent))
                    }
                }
            }
            if let resources {
                Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 1) {
                    meter("CPU", value: resources.cpuLabel, fraction: resources.cpuPercent / 100, tint: resources.isHot ? .orange : nil)
                    GridRow {
                        Text(verbatim: "MEM").foregroundStyle(ink.opacity(0.42))
                        Text(verbatim: resources.memoryLabel).foregroundStyle(ink.opacity(0.62))
                            .gridCellColumns(2).gridColumnAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
        }
        .tabTypography(inline ? .detail : .meter).monospacedDigit().lineLimit(1).fixedSize()
    }

    /// Orange when a limit runs low, red when it is nearly used up.
    static func tint(left percent: Double?) -> Color? {
        guard let percent, percent <= 25 else { return nil }
        return percent <= 10 ? .red : .orange
    }

    private func meter(_ name: String, value: String, fraction: Double?, tint: Color?) -> some View {
        GridRow {
            Text(verbatim: name).foregroundStyle(ink.opacity(0.42))
            Capsule().fill(ink.opacity(0.14)).frame(width: 24, height: 3)
                .overlay(alignment: .leading) {
                    if let fraction, fraction > 0 {
                        // At least a dot, so a small value still shows.
                        Capsule().fill(tint ?? ink.opacity(0.62)).frame(width: max(3, 24 * min(1, fraction)), height: 3)
                    }
                }
            // Room for three digits, so the title beside it stays still as the numbers change.
            Text(verbatim: value).foregroundStyle(tint ?? ink.opacity(0.62)).frame(minWidth: 25, alignment: .trailing)
        }
    }
}

/// Where a title shows the terminal's usage, for `TerminalUsageButton`.
private struct UsageAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Where a title shows the terminal's branch, for `TerminalBranchButton`.
private struct BranchAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Makes a part of a `TerminalTitleLabel` a button that opens a menu under it. It lies over
/// the title's own click and drag areas, so it goes on after them.
private struct TitleMenuButton<Key: PreferenceKey>: ViewModifier where Key.Value == Anchor<CGRect>? {
    var outset = CGSize.zero
    let radius: CGFloat
    let help: String
    let label: String
    let open: (NSView) -> Void
    @State private var anchor = MenuAnchor()
    @State private var hovered = false

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(Key.self) { part in
            GeometryReader { proxy in
                if let part {
                    let frame = proxy[part].insetBy(dx: -outset.width, dy: -outset.height)
                    Button { if let view = anchor.view { open(view) } } label: {
                        RoundedRectangle(cornerRadius: radius)
                            .fill(Color.primary.opacity(hovered ? 0.08 : 0))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(MenuAnchorView(anchor: anchor))
                    .onHover { hovered = $0 }
                    .help(help)
                    .accessibilityLabel(label)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
    }

}

/// The branch a terminal's folder is on.
private struct BranchLabel: View {
    let branch: String
    let ink: Color
    let strength: Double
    let fill: Double

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 8.5, weight: .semibold))
                .accessibilityHidden(true)
            Text(verbatim: branch)
                .font(TabTypography.path(size: 10.5))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(ink.opacity(strength))
        .padding(.horizontal, 6)
        .frame(height: 19)
        .background(ink.opacity(fill), in: Capsule(style: .continuous))
        .anchorPreference(key: BranchAnchorKey.self, value: .bounds) { $0 }
    }
}

/// Makes the branch in a `TerminalTitleLabel` open a menu to switch to another one.
private struct TerminalBranchButton: ViewModifier {
    let tab: TabActivity

    func body(content: Content) -> some View {
        content.modifier(TitleMenuButton<BranchAnchorKey>(radius: 9.5, help: "Switch branch",
                                                          label: "Switch branch, now " + (tab.branch ?? "")) { view in
            let directory = (tab.path as NSString).expandingTildeInPath
            Self.run({ try GitBranches.list(in: directory) }, failure: "Could not list the branches", over: view) { [weak view] branches in
                guard let view else { return }
                ContextMenuPanel.open(branches.map { branch in
                    ShellMenuLine(title: branch.name, symbol: branch.isRemote ? "cloud" : "arrow.triangle.branch",
                                  value: branch.isElsewhere ? "In a worktree" : branch.age,
                                  isSelected: branch.isCurrent, enabled: !branch.isElsewhere) { [weak view] in
                        guard !branch.isCurrent else { return }
                        // The title follows with the next status reading.
                        Self.run({ try GitBranches.change(to: branch, in: directory) }, failure: "Could not switch to “\(branch.name)”", over: view) { _ in }
                    }
                }, below: view, width: 340)
            }
        })
    }

    /// Git runs in the background: a large repository takes a while to switch.
    private static func run<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value, failure: String, over view: NSView?,
                                             then: @escaping @MainActor (Value) -> Void) {
        let window = view?.window
        Task { @MainActor [weak window] in
            do {
                let value = try await Task.detached(priority: .userInitiated, operation: work).value
                then(value)
            } catch {
                let alert = NSAlert()
                alert.messageText = failure
                alert.informativeText = error.localizedDescription
                if let window, window.attachedSheet == nil { alert.beginSheetModal(for: window) { _ in } } else { alert.runModal() }
            }
        }
    }
}

/// Makes the usage in a `TerminalTitleLabel` open a menu with the details.
private struct TerminalUsageButton: ViewModifier {
    let tab: TabActivity
    let resize: BananaMenuAction
    let close: () -> Void

    func body(content: Content) -> some View {
        content.modifier(TitleMenuButton<UsageAnchorKey>(outset: CGSize(width: 5, height: 2), radius: SurfaceRadius.control, help: tab.details,
                                                         label: "Usage details for " + tab.name) { view in
            ContextMenuPanel.open(sections, below: view, alignment: .trailing, width: 276)
        })
    }

    private var sections: [BananaMenuSection] {
        let meters = ClaudeLimits.remaining(tab.limits).map { limit in
            BananaMenuMeter(title: limit.name, detail: limit.reset, value: limit.percent == nil ? limit.label : limit.label + " left",
                            progress: (limit.percent ?? 0) / 100, tint: TerminalUsageMeters.tint(left: limit.percent))
        }
        let processes = tab.pid.map { ProcessResourceSampler.shared.processes(from: $0) } ?? []
        let total = tab.resources?.compact ?? ProcessResources.memoryLabel(processes.reduce(0) { $0 + $1.memory })
        let path = tab.path
        return [
            .header(.init(title: tab.label, subtitle: path, symbol: "terminal", badge: tab.working ? "Working" : tab.busy ? "Running" : nil,
                          badgeColor: tab.working ? .yellow : .green, monospacedSubtitle: true)),
            .meters(meters),
            .rows(processes.isEmpty ? [] : [.init(title: "Processes", symbol: "cpu", value: total, command: .open(.details(
                title: "Processes (\(processes.count))", processes.map { process in
                    let cpu = process.cpu.map { ProcessResources.cpuLabel($0) + " · " } ?? ""
                    return .init(id: String(process.pid), title: process.name, value: cpu + ProcessResources.memoryLabel(process.memory), monospacedTitle: true)
                })))]),
            .actions([
                .init(title: "Copy Path", symbol: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString((path as NSString).expandingTildeInPath, forType: .string)
                },
                resize
            ]),
            .actions([.init(title: "Close Terminal", symbol: "xmark", destructive: true, action: close)])
        ]
    }
}

/// A terminal's icon, title, branch, directory, usage and shortcut, as its card and
/// the maximized terminal show them.
struct TerminalTitleLabel: View {
    @ObservedObject private var navigationKeys = NavigationKeys.shared
    /// The title bar then shows what the terminals have in common, once for all of them.
    @AppStorage(VerticalTabs.key) private var verticalTabs = false
    @ObservedObject var state: WorkspaceState
    let tab: TabActivity
    let width: CGFloat
    var focused: Bool = true
    var picked: Bool = false
    var lightSurface: Bool = false
    var spatialPill: Bool = false
    var showsShortcut: Bool = true
    var groupTitle: String? = nil

    private var ink: Color { lightSurface ? Color.black : Color.white }

    private var iconTint: Color {
        if tab.programIcon == "claude" {
            return Color(nsColor: CompletionOrigin.claudeTint).opacity(focused ? 1 : 0.78)
        }
        if tab.programIcon == "openai" || tab.programIcon == "grok" {
            return ink.opacity(focused ? 0.92 : 0.62)
        }
        return focused || tab.busy ? sessionAccent : ink.opacity(0.55)
    }

    var body: some View {
        let shortcutIndex = state.terminalShortcutIndex(for: tab.shortcutSlot)
        let limits = verticalTabs && state.sharesLimits ? [] : tab.limits
        let compactUsage = ([ClaudeLimits.compactSummary(limits)] + [tab.resourceSummary].compactMap { $0 })
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let fullUsage = ([ClaudeLimits.summary(limits)] + [tab.resourceSummary].compactMap { $0 })
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let folder = tab.distinctFolder(inGroup: groupTitle)
        HStack(spacing: 6) {
            if spatialPill {
                HStack(spacing: 5) {
                    if width >= 170 {
                        tab.icon(fallback: "terminal", size: 12)
                            .foregroundStyle(iconTint)
                    }
                    tab.fittingTitle(selected: focused)
                        .foregroundStyle(focused ? ink.opacity(0.95) : ink.opacity(0.60))
                        .lineLimit(1)
                    if tab.busy && tab.programIcon == nil {
                        Circle()
                            .fill(Color(red: 0.188, green: 0.820, blue: 0.345))
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 21)
                .background {
                    Capsule(style: .continuous)
                        .fill(picked ? sessionAccent.opacity(0.28)
                              : focused ? sessionAccent.opacity(lightSurface ? 0.15 : 0.22)
                              : ink.opacity(lightSurface ? 0.055 : 0.065))
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(focused || picked ? sessionAccent.opacity(0.45) : ink.opacity(0.10), lineWidth: 0.5)
                        }
                }
                .layoutPriority(0.6)
            } else {
                if width >= 170 {
                    tab.icon(fallback: "terminal", size: 14)
                        .foregroundStyle(tab.busy ? sessionAccent : .secondary)
                }
                tab.fittingTitle(selected: true).lineLimit(1).layoutPriority(0.5)
            }

            if state.selectedTerminals.count > 1, state.selectedTerminals.contains(tab.id) {
                Label("\(state.selectedTerminals.count)", systemImage: "keyboard")
                    .bananaTypography(.badge).monospacedDigit().foregroundStyle(sessionAccent)
                    .fixedSize().layoutPriority(1)
                    .accessibilityLabel("Typing in \(state.selectedTerminals.count) terminals")
            }

            if width >= 270, let branch = tab.branch, !branch.isEmpty, !(verticalTabs && state.sharesBranch) {
                BranchLabel(branch: branch, ink: ink, strength: focused ? 0.68 : 0.48, fill: lightSurface ? 0.055 : 0.065)
                    .layoutPriority(0.4)
            }

            if width >= 340, let folder {
                HStack(spacing: 3.5) {
                    Image(systemName: "folder")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(ink.opacity(focused ? 0.48 : 0.38))
                        .accessibilityHidden(true)
                    Text(verbatim: folder)
                        .font(TabTypography.path(size: 11))
                        .foregroundStyle(ink.opacity(focused ? 0.62 : 0.50))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 4)

            if width >= 300 && !compactUsage.isEmpty {
                TerminalUsageMeters(limits: ClaudeLimits.remaining(limits),
                                    resources: tab.resourceSummary == nil ? nil : tab.resources, ink: ink)
                    .anchorPreference(key: UsageAnchorKey.self, value: .bounds) { $0 }
                    .layoutPriority(0.8).help(fullUsage)
                    .accessibilityElement(children: .ignore).accessibilityLabel(fullUsage)
            } else if width >= 180 && !compactUsage.isEmpty {
                Text(verbatim: compactUsage)
                    .tabTypography(.detail)
                    .foregroundStyle(ink.opacity(0.54)).lineLimit(1)
                    .anchorPreference(key: UsageAnchorKey.self, value: .bounds) { $0 }
                    .layoutPriority(0.8).help(fullUsage)
            } else if width >= 400 && !tab.status.isEmpty {
                Text(verbatim: tab.status).tabTypography(.detail).foregroundStyle(ink.opacity(0.5)).lineLimit(1)
            }

            if showsShortcut, width >= 150, let shortcutIndex, ShellTabShortcuts.keys.indices.contains(shortcutIndex) {
                Text(verbatim: navigationKeys.modifier(.terminal).symbol + ShellTabShortcuts.keys[shortcutIndex])
                    .tabTypography(.shortcut)
                    .foregroundStyle(focused ? sessionAccent : ink.opacity(0.48))
                    .fixedSize()
            }
        }.frame(height: ActivityTileLayout.header).contentShape(Rectangle())
    }
}

/// The title bar above a maximized terminal, with buttons to return it to its
/// grid or close it.
struct MaximizedTerminalHeader: View {
    @ObservedObject var state: WorkspaceState
    var focus: (Int) -> Void = { _ in }
    let restore: (Int) -> Void
    let close: (Int) -> Void

    private var lightSurface: Bool {
        guard let rgb = state.tabColor.usingColorSpace(.sRGB) else { return false }
        return 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent > 0.62
    }

    var body: some View {
        if case .shell(let id) = state.selected, let tab = state.tab(id: id) {
            let ink: Color = lightSurface ? .black : .white
            GeometryReader { geometry in
                HStack(spacing: 4) {
                    TerminalTitleLabel(state: state, tab: tab, width: geometry.size.width, focused: true,
                                       lightSurface: lightSurface, spatialPill: true,
                                       groupTitle: state.activityBoards.current.title)
                        .onTapGesture(count: 2) { restore(id) }
                        // Alongside the double-click, so a single click focuses without waiting for it.
                        .simultaneousGesture(TapGesture().onEnded { focus(id) })
                        .help(tab.details)
                        .accessibilityElement(children: .combine)
                        .accessibilityAction { focus(id) }
                        .accessibilityAction(named: Text("Restore terminal")) { restore(id) }
                        .modifier(TerminalUsageButton(tab: tab, resize: .init(title: "Restore to Grid", symbol: "arrow.down.right.and.arrow.up.left") { restore(id) },
                                                      close: { close(id) }))
                        .modifier(TerminalBranchButton(tab: tab))
                    Button { restore(id) } label: {
                        TabActionIcon(symbol: "arrow.down.right.and.arrow.up.left", width: 20, height: 22, font: .caption)
                            .foregroundStyle(ink.opacity(0.65))
                    }.buttonStyle(.plain).help("Restore to grid").accessibilityLabel("Restore " + tab.name)
                    Button { close(id) } label: {
                        TabActionIcon(width: 20, height: 22, font: .caption)
                            .foregroundStyle(ink.opacity(0.65))
                    }.buttonStyle(.plain).help("Close terminal").accessibilityLabel("Close " + tab.name)
                }.padding(.horizontal, 10).frame(height: ActivityTileLayout.header)
                 .background(ink.opacity(lightSurface ? 0.03 : 0.04))
                 .overlay(alignment: .bottom) {
                     Rectangle().fill(ink.opacity(0.08)).frame(height: 0.5).allowsHitTesting(false)
                 }
            }
        }
    }
}

/// Borrow the existing terminal view so input, scrollback and the PTY stay in the same session.
struct ActivityTerminal: NSViewRepresentable {
    weak var terminal: NSView?
    let size: CGSize
    let isVisible: () -> Bool
    let wantsFocus: () -> Bool

    final class Container: NSView {
        // The session and view hierarchy own this borrowed view. A detached,
        // cached SwiftUI host must not retain a closed terminal's scrollback.
        private weak var terminal: NSView?
        private var requestedFocus = false
        private var pendingFocus: (() -> Bool)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusWhenAttached()
        }

        func attach(_ view: NSView, size: CGSize, isVisible: @escaping () -> Bool, wantsFocus: @escaping () -> Bool) {
            guard isVisible() else { detach(); return }
            let attaching = view.superview !== self
            if attaching {
                detach()
                terminal = view
                view.removeFromSuperview()
                view.autoresizingMask = []
                addSubview(view)
            }
            // SwiftUI may first mount this container with empty bounds. Only
            // resize the borrowed terminal to the measured tile, never a probe size.
            let frame = CGRect(origin: .zero, size: size)
            if view.frame != frame { view.frame = frame }
            guard wantsFocus() else {
                requestedFocus = false
                pendingFocus = nil
                return
            }
            guard attaching || !requestedFocus else { return }
            requestedFocus = true
            pendingFocus = wantsFocus
            focusWhenAttached()
        }

        private func focusWhenAttached() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let requested = self.pendingFocus else { return }
                guard requested(), let terminal = self.terminal, terminal.superview === self else {
                    self.pendingFocus = nil
                    return
                }
                guard let window = self.window else { return }
                if window.makeFirstResponder(terminal) { self.pendingFocus = nil }
            }
        }

        func detach() {
            // Tab navigation may already have moved the view to the main content area.
            if let terminal, terminal.superview === self {
                if let responder = window?.firstResponder as? NSView,
                   responder === terminal || responder.isDescendant(of: terminal) {
                    window?.makeFirstResponder(nil)
                }
                terminal.removeFromSuperview()
            }
            terminal = nil
            requestedFocus = false
            pendingFocus = nil
        }
    }

    func makeNSView(context: Context) -> Container {
        let container = Container()
        if let terminal { container.attach(terminal, size: size, isVisible: isVisible, wantsFocus: wantsFocus) }
        return container
    }
    func updateNSView(_ view: Container, context: Context) {
        if let terminal { view.attach(terminal, size: size, isVisible: isVisible, wantsFocus: wantsFocus) }
        else { view.detach() }
    }
    static func dismantleNSView(_ view: Container, coordinator: ()) { view.detach() }
}

struct TabActionIcon: View {
    var symbol = "xmark"
    var width: CGFloat = 22
    var height: CGFloat = WorkspaceTabMetrics.height
    var font: Font = .caption2
    /// Draws the symbol into a square of this side instead of at the font's
    /// size, so different symbols beside each other look the same size.
    var glyph: CGFloat?

    var body: some View {
        TabActionBox(width: width, height: height) {
            if let glyph {
                Image(systemName: symbol).resizable().scaledToFit().fontWeight(.semibold).frame(width: glyph, height: glyph)
            } else {
                Image(systemName: symbol).font(font)
            }
        }
    }
}

/// The small circular hover box of a tab's close button, shared by the other
/// controls inside a capsule tab so they all highlight at the same size.
private struct TabActionBox<Content: View>: View {
    var selected = false
    var width: CGFloat = 20
    var height: CGFloat = WorkspaceTabMetrics.height
    @ViewBuilder let content: () -> Content
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    var body: some View {
        content()
            .frame(width: 17, height: 17)
            .background {
                Circle()
                    .fill(selected ? sessionAccent : Color.primary.opacity(hovered && isEnabled ? 0.14 : 0))
            }
            .frame(width: width, height: height)
            .contentShape(Circle())
            .onHover { hovered = $0 }
    }
}

private struct ControlHover: ViewModifier {
    var cornerRadius: CGFloat = SurfaceRadius.control
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(hovered && isEnabled ? 0.13 : 0))
                    .allowsHitTesting(false)
            }
            .onHover { hovered = $0 }
    }
}

struct HoverButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = SurfaceRadius.control

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(ControlHover(cornerRadius: cornerRadius))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// One selection target across the row, with a separate trailing action above it.
struct LibraryRow<Label: View, Action: View>: View {
    let selected: Bool
    let select: () -> Void
    @ViewBuilder let label: () -> Label
    @ViewBuilder let action: () -> Action

    var body: some View {
        Button(action: select) {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8).padding(.trailing, 44).padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .overlay(alignment: .trailing) { action().padding(.trailing, 8) }
        .modifier(LibraryRowSurface(selected: selected))
    }
}

struct LibraryRowSurface: ViewModifier {
    let selected: Bool
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: SurfaceRadius.tile, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(hovered ? 0.25 : 0.18)
                                   : Color.primary.opacity(hovered ? 0.075 : 0))
            }
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

struct PanelActionButton: View {
    let symbol: String
    let title: String
    var highlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(highlighted ? Color.accentColor : .secondary)
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: SurfaceRadius.control))
        }
        .buttonStyle(HoverButtonStyle())
        .accessibilityLabel(title)
        .help(title)
    }
}

#if DEBUG
/// Debug renders only: shows a terminal drag hovering over a card's edge.
@MainActor enum DebugCardDrag {
    static func hover(window: UUID, group: Int, from slot: Int, over target: Int, edge: CardEdge) {
        WorkspaceTabDrag.shared.payload = WorkspaceDragPayload(sourceWindow: window, sourceGroup: group, slots: [slot], isPage: false)
        WorkspaceTabDrag.shared.target = .card(window, group, target)
        WorkspaceTabDrag.shared.cardEdge = edge
    }
}
#endif
