import AppKit
import SwiftUI

// MARK: - Items

/// What an extension is for. The sidebar and the page list these in order.
enum ExtensionCategory: String, CaseIterable {
    case monitoring = "Usage", typing = "Typing", colors = "Command Colors", history = "History and Folders",
         vim = "Vim", help = "Command Help", building = "Building", other = "More"

    var icon: String {
        switch self {
        case .monitoring: return "gauge.with.dots.needle.33percent"
        case .typing: return "text.cursor"
        case .colors: return "paintpalette"
        case .history: return "clock.arrow.circlepath"
        case .vim: return "keyboard"
        case .help: return "lightbulb"
        case .building: return "hammer"
        case .other: return "puzzlepiece.extension"
        }
    }

    var subtitle: String {
        switch self {
        case .monitoring: return "AI plans · CPU · Memory"
        case .typing: return "Suggestions · Brackets"
        case .colors: return "Syntax highlighting"
        case .history: return "Search · Quick lists"
        case .vim: return "Keys · Clipboard"
        case .help: return "Fixes · Aliases"
        case .building: return "Xcode projects"
        case .other: return "From Homebrew"
        }
    }
}

/// One row in the marketplace: a zsh extension or a built-in terminal feature.
enum ExtensionItem: Hashable, Identifiable {
    case plugin(ShellPlugin)
    case usage
    case resources
    case groupResources

    static let builtIns: [ExtensionItem] = [.usage, .resources, .groupResources]

    /// The setting a built-in feature's switch turns on and off.
    var builtInKey: String? {
        switch self {
        case .usage: return TerminalReadouts.usageKey
        case .resources: return TerminalReadouts.resourcesKey
        case .groupResources: return TerminalReadouts.groupResourcesKey
        case .plugin: return nil
        }
    }

    var id: String {
        switch self {
        case .usage: return "builtin-ai-usage"
        case .resources: return "builtin-resources"
        case .groupResources: return "builtin-group-resources"
        case .plugin(let plugin): return "plugin-" + plugin.id
        }
    }

    /// Named for what it does. An extension without a name here uses its package's:
    /// “zsh-some-plugin” → “Some Plugin”.
    var name: String {
        switch self {
        case .usage: return "AI Usage"
        case .resources: return "Terminal Usage"
        case .groupResources: return "Group Usage"
        case .plugin(let plugin):
            switch plugin.id {
            case ShellPlugin.suggestions.id: return "Suggestions"
            case ShellPlugin.highlighting.id: return "Syntax Colors"
            case ShellPlugin.corrections.id: return "Command Fixes"
            case ShellPlugin.xcodeBuild.id: return "Xcode Quick Build"
            case ShellPlugin.completionMenu.id: return "Tab Menu"
            case ShellPlugin.folderJump.id: return "Folder Jump"
            case "zsh-autopair": return "Auto Pair"
            case "zsh-fast-syntax-highlighting": return "Detailed Syntax Colors"
            case "zsh-history-substring-search": return "History Search"
            case "zsh-navigation-tools": return "Quick Lists"
            case "zsh-system-clipboard": return "Vim Clipboard"
            case "zsh-vi-mode": return "Vim Keys"
            case "zsh-you-should-use": return "Alias Reminders"
            default: break
            }
            let base = plugin.id.hasPrefix("zsh-") ? String(plugin.id.dropFirst(4)) : plugin.id
            return base.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
    }

    var category: ExtensionCategory {
        switch self {
        case .usage, .resources, .groupResources: return .monitoring
        case .plugin(let plugin):
            switch plugin.id {
            case ShellPlugin.suggestions.id, ShellPlugin.completionMenu.id, "zsh-autopair": return .typing
            case ShellPlugin.highlighting.id, "zsh-fast-syntax-highlighting": return .colors
            case ShellPlugin.folderJump.id, "zsh-history-substring-search", "zsh-navigation-tools": return .history
            case "zsh-vi-mode", "zsh-system-clipboard": return .vim
            case ShellPlugin.corrections.id, "zsh-you-should-use": return .help
            case ShellPlugin.xcodeBuild.id: return .building
            default: return .other
            }
        }
    }

    /// Extensions that build on another in their category come after it.
    var isAddition: Bool {
        guard case .plugin(let plugin) = self else { return false }
        return ["zsh-autopair", "zsh-fast-syntax-highlighting", "zsh-system-clipboard"].contains(plugin.id)
    }

    var identifier: String {
        switch self {
        case .usage: return "ai-usage"
        case .resources: return "resource-usage"
        case .groupResources: return "group-resource-usage"
        case .plugin(let plugin): return plugin.id
        }
    }

    var symbol: String {
        switch self {
        case .usage: return "gauge.with.dots.needle.33percent"
        case .resources: return "cpu"
        case .groupResources: return "square.stack.3d.up"
        case .plugin(let plugin):
            switch plugin.id {
            case ShellPlugin.suggestions.id: return "text.line.last.and.arrowtriangle.forward"
            case ShellPlugin.highlighting.id: return "highlighter"
            case ShellPlugin.corrections.id: return "arrow.uturn.backward.circle"
            case ShellPlugin.xcodeBuild.id: return "hammer"
            case ShellPlugin.completionMenu.id: return "filemenu.and.selection"
            case ShellPlugin.folderJump.id: return "arrow.turn.down.right"
            case "zsh-autopair": return "parentheses"
            case "zsh-vi-mode": return "keyboard"
            case "zsh-history-substring-search": return "clock.arrow.circlepath"
            case "zsh-you-should-use": return "lightbulb"
            case "zsh-fast-syntax-highlighting": return "paintpalette"
            case "zsh-navigation-tools": return "folder"
            case "zsh-system-clipboard": return "doc.on.clipboard"
            default: return "puzzlepiece.extension"
            }
        }
    }

    /// What it does, in one short line. Homebrew's own descriptions vary too much in
    /// style and length to scan, so known extensions have one written here.
    var tagline: String? {
        switch self {
        case .usage: return "Plan limits of Claude, Cursor and Grok"
        case .resources: return "CPU and memory of each terminal"
        case .groupResources: return "Total CPU and memory of each group"
        case .plugin(let plugin):
            switch plugin.id {
            case ShellPlugin.suggestions.id: return "Suggests commands from your history"
            case ShellPlugin.highlighting.id: return "Colors commands as you type"
            case ShellPlugin.corrections.id: return "Type f after a failed command to see fixes"
            case ShellPlugin.xcodeBuild.id: return "Type xb to run an open Xcode project"
            case ShellPlugin.completionMenu.id: return "Filters Tab completions as you type"
            case ShellPlugin.folderJump.id: return "Type z and part of a name to go to a folder"
            case "zsh-autopair": return "Closes brackets and quotes for you"
            case "zsh-fast-syntax-highlighting": return "Colors commands in more detail"
            case "zsh-history-substring-search": return "Finds past commands by any part"
            case "zsh-navigation-tools": return "Browses history, folders and processes"
            case "zsh-system-clipboard": return "Connects Vim keys to the Mac clipboard"
            case "zsh-vi-mode": return "Edits the command line with Vim keys"
            case "zsh-you-should-use": return "Reminds you when a command has an alias"
            default: return nil
            }
        }
    }

    /// The setting that turns it on, and its value before anyone changes it.
    var enabledSetting: (key: String, initial: Bool) {
        if case .plugin(let plugin) = self { return ("plugin." + plugin.id, false) }
        return (builtInKey ?? "", true)
    }

}

// MARK: - Marketplace

struct ExtensionMarketplaceView: View {
    @ObservedObject private var catalog = PluginCatalog.shared

    @State private var query = ""
    /// The category picked in the sidebar; nil shows them all.
    @State private var category: ExtensionCategory?
    @State private var selection: ExtensionItem?
    @State private var removal: ShellPlugin?

    private let initialSelection: String?

    /// `initialSelection` opens a category by name, or the inspector on an extension ID.
    init(initialSelection: String? = nil) { self.initialSelection = initialSelection }

    // MARK: State

    private func isInstalled(_ item: ExtensionItem) -> Bool {
        switch item {
        case .plugin(let plugin): return catalog.installed.contains(plugin)
        case .usage, .resources, .groupResources: return true
        }
    }

    private func formula(for item: ExtensionItem) -> HomebrewFormula? {
        if case .plugin(let plugin) = item { return catalog.formulae[plugin] }
        return nil
    }

    private func hasUpdate(_ plugin: ShellPlugin) -> Bool {
        guard catalog.installed.contains(plugin) else { return false }
        let folder = catalog.pluginsDirectory.appendingPathComponent(plugin.id)
        if let package = PinnedPackage.package(for: plugin) { return !package.isInstalled(in: folder) }
        guard let formula = catalog.formulae[plugin] else { return false }
        return !formula.isInstalled(in: folder)
    }

    /// Each category with what matches the search, by the names shown here as well as the package's.
    private var groups: [Group] {
        let found = Set(catalog.results(matching: query))
        let plugins = catalog.results(matching: "").filter { plugin in
            let item = ExtensionItem.plugin(plugin)
            return found.contains(plugin)
                || ExtensionIndex.matches(query, in: [item.name, item.identifier, item.tagline ?? "", item.category.rawValue])
        }.map(ExtensionItem.plugin)
        let builtIns = ExtensionItem.builtIns.filter {
            ExtensionIndex.matches(query, in: [$0.name, $0.identifier, summary($0), $0.category.rawValue])
        }
        let items = Dictionary(grouping: builtIns + plugins, by: \.category)
        return ExtensionCategory.allCases.compactMap { category in
            items[category].map { (category, $0.filter { !$0.isAddition } + $0.filter(\.isAddition)) }
        }
    }

    // MARK: Body

    var body: some View {
        HStack(spacing: 0) {
            GeometryReader { geometry in
                page(narrow: geometry.size.width < 660)
            }
            if let item = selection {
                Divider()
                inspector(for: item)
                    .frame(width: MarketplaceMetrics.inspectorWidth)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: selection)
        // A search looks in every category; one can be picked again to narrow it.
        .onChange(of: query) { if !$0.isEmpty { category = nil } }
        .onAppear {
            if let id = initialSelection.flatMap(ExtensionCategory.init(rawValue:)) {
                category = id
            } else if let id = initialSelection {
                selection = ExtensionItem.builtIns.first { $0.identifier == id } ?? .plugin(ShellPlugin(id: id))
            }
        }
        .task { await catalog.refresh(ifOlderThan: 86_400) }
        .alert("Remove " + (removal.map { ExtensionItem.plugin($0).name } ?? "extension") + "?",
               isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
               presenting: removal) { plugin in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { Task { await catalog.uninstall(plugin) } }
        } message: { _ in
            Text("This deletes the installed copy from bananaShell. The change takes effect in new zsh tabs.")
        }
    }

    private func page(narrow: Bool) -> some View {
        let groups = groups
        // A category that no longer has anything to show gives way to all of them.
        let current = category.flatMap { picked in groups.contains { $0.category == picked } ? picked : nil }
        return VStack(alignment: .leading, spacing: MarketplaceMetrics.headerSpacing) {
            header
            if narrow {
                HStack(spacing: 10) {
                    categoryMenu(groups, current: current)
                    Spacer(minLength: 0)
                    MarketplaceSearchField(prompt: "Search extensions", text: $query)
                }
            }
            HStack(alignment: .top, spacing: 16) {
                if !narrow {
                    sidebar(groups, current: current).frame(width: 252)
                    Divider()
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: MarketplaceMetrics.contentSpacing) {
                        notices
                        content(groups.filter { current == nil || $0.category == current })
                    }
                    .padding(.bottom, MarketplaceMetrics.bottomPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(current)
            }
        }
        .padding(.horizontal, MarketplaceMetrics.horizontalPadding).padding(.top, MarketplaceMetrics.topPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func sidebar(_ groups: [Group], current: ExtensionCategory?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MarketplaceSearchField(prompt: "Search extensions", text: $query, width: nil)
            ScrollView {
                VStack(spacing: 4) {
                    sidebarRow("All", subtitle: "Every extension", icon: "square.grid.2x2",
                               count: groups.reduce(0) { $0 + $1.items.count }, selected: current == nil) { category = nil }
                    ForEach(groups, id: \.category) { group in
                        sidebarRow(group.category.rawValue, subtitle: group.category.subtitle, icon: group.category.icon,
                                   count: group.items.count, selected: current == group.category) { category = group.category }
                    }
                }
                .padding(.bottom, MarketplaceMetrics.bottomPadding)
            }
        }
    }

    /// Looks like a row of the Settings sidebar.
    private func sidebarRow(_ title: String, subtitle: String, icon: String, count: Int, selected: Bool,
                            pick: @escaping () -> Void) -> some View {
        LibraryRow(selected: selected, select: pick) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: SurfaceRadius.tile))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).lineLimit(1)
                    Text(subtitle).bananaTypography(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(count == 1 ? "1 extension" : "\(count) extensions")
        } action: {
            Text("\(count)").bananaTypography(.caption).monospacedDigit().foregroundStyle(.secondary)
                .padding(.trailing, 4).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// The sidebar's categories where there is no room for it.
    private func categoryMenu(_ groups: [Group], current: ExtensionCategory?) -> some View {
        ShellMenuPicker(title: "Category", showsTitle: false, selection: Binding(get: { current }, set: { category = $0 }),
                        options: [(value: nil, title: "All")] + groups.map { (value: $0.category, title: $0.category.rawValue) })
            .fixedSize()
    }

    private var header: some View {
        MarketplaceHeader(title: "Extensions", subtitle: "Usage switches apply right away, the rest in new zsh tabs.") {
            Button { Task { await catalog.refresh() } } label: {
                if catalog.refreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
            }
            .buttonStyle(MarketIconButtonStyle()).disabled(catalog.refreshing)
            .help("Refresh the Homebrew catalog").accessibilityLabel("Refresh Homebrew catalog")
        }
    }

    @ViewBuilder private var notices: some View {
        if let failure = catalog.failure {
            banner(failure, symbol: "exclamationmark.triangle.fill", tint: .orange)
        }
        if let note = catalog.catalogNote {
            banner(note, symbol: "wifi.exclamationmark", tint: .secondary)
        }
    }

    private func banner(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).bananaTypography(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.07)))
    }

    /// Readouts apply at the next status update, within a second.
    private struct ReadoutSwitch: View {
        let item: ExtensionItem
        @AppStorage var enabled: Bool
        init(_ item: ExtensionItem) {
            self.item = item
            _enabled = AppStorage(wrappedValue: true, item.builtInKey ?? "")
        }
        var body: some View {
            Toggle("Enabled", isOn: $enabled).toggleStyle(.switch).labelsHidden().controlSize(.small)
                .accessibilityLabel("Show " + item.name)
        }
    }

    private typealias Group = (category: ExtensionCategory, items: [ExtensionItem])

    /// Two columns of categories, read down and then across; a narrow page has one.
    @ViewBuilder private func content(_ groups: [Group]) -> some View {
        if groups.isEmpty {
            emptyState
        } else {
            let split = Self.split(groups)
            ViewThatFits(in: .horizontal) {
                if split < groups.count {
                    HStack(alignment: .top, spacing: MarketplaceMetrics.shelfSpacing) {
                        column(groups[..<split]).frame(minWidth: 400, idealWidth: 400)
                        column(groups[split...]).frame(minWidth: 400, idealWidth: 400)
                    }
                }
                column(groups[...])
            }
        }
    }

    /// How many categories go in the first column to make the two closest in height.
    private static func split(_ groups: [Group]) -> Int {
        // A title takes about as much room as a row.
        let heights = groups.map { $0.items.count + 1 }
        let total = heights.reduce(0, +)
        return (1...groups.count).min { a, b in
            abs(total - 2 * heights.prefix(a).reduce(0, +)) < abs(total - 2 * heights.prefix(b).reduce(0, +))
        } ?? groups.count
    }

    private func column(_ groups: ArraySlice<Group>) -> some View {
        VStack(alignment: .leading, spacing: MarketplaceMetrics.shelfSpacing) {
            ForEach(Array(groups), id: \.category) { list($0.category.rawValue, $0.items) }
        }
    }

    private var emptyState: some View {
        MarketplaceEmptyState(symbol: catalog.refreshing ? "hourglass" : "magnifyingglass",
                              message: catalog.refreshing ? "Searching the catalog…" : "No matching extensions.")
    }

    private func list(_ title: String, _ items: [ExtensionItem]) -> some View {
        VStack(alignment: .leading, spacing: MarketplaceMetrics.shelfHeaderSpacing) {
            MarketplaceShelfHeader(title: title, subtitle: nil) { EmptyView() }
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item != items.first { Divider().padding(.leading, ExtensionRowMetrics.textInset) }
                    row(item)
                }
            }
            .background(Color.white.opacity(0.035))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.08)).allowsHitTesting(false))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Rows

    private func row(_ item: ExtensionItem) -> some View {
        ExtensionRow(item: item, summary: item.tagline ?? summary(item), installed: isInstalled(item),
                     selected: selection == item) {
            selection = selection == item ? nil : item
        } accessory: {
            accessory(for: item, compact: true)
        }
    }

    private func summary(_ item: ExtensionItem) -> String {
        switch item {
        case .plugin(let plugin): return catalog.formulae[plugin]?.desc ?? plugin.detail
        case .usage: return "Show the plan limits Claude, Cursor and Grok report on each terminal's card."
        case .resources: return "Show CPU and memory for each terminal's processes on its tab and card."
        case .groupResources: return "Show the total CPU and memory of a group's terminals under its name."
        }
    }

    /// Install, update or enable controls. Rows show the compact form; the inspector shows the large one.
    @ViewBuilder private func accessory(for item: ExtensionItem, compact: Bool) -> some View {
        switch item {
        case .usage, .resources, .groupResources:
            ReadoutSwitch(item)
        case .plugin(let plugin):
            if catalog.installed.contains(plugin) {
                HStack(spacing: 8) {
                    if hasUpdate(plugin) { installButton(plugin, updating: true, compact: compact) }
                    PluginSwitch(plugin: plugin).disabled(catalog.removing == plugin)
                }
            } else {
                installButton(plugin, updating: false, compact: compact)
            }
        }
    }

    /// Only an update stands out in the list; a column of filled Install buttons would drown the names.
    @ViewBuilder private func installButton(_ plugin: ShellPlugin, updating: Bool, compact: Bool) -> some View {
        if compact && !updating {
            installAction(plugin, updating: updating, compact: compact).buttonStyle(.bordered)
        } else {
            installAction(plugin, updating: updating, compact: compact).buttonStyle(.borderedProminent)
        }
    }

    private func installAction(_ plugin: ShellPlugin, updating: Bool, compact: Bool) -> some View {
        let busy = catalog.installing == plugin.id
        return Button {
            Task { await catalog.install(plugin) }
        } label: {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.mini) }
                Text(updating ? (busy ? "Updating…" : "Update") : (busy ? "Installing…" : "Install"))
            }
            .frame(maxWidth: compact ? nil : .infinity)
        }
        .controlSize(compact ? .small : .large)
        .disabled(catalog.changingInstallation)
        .accessibilityLabel((updating ? "Update " : "Install ") + plugin.id)
    }

    // MARK: Inspector

    private func inspector(for item: ExtensionItem) -> some View {
        let installed = isInstalled(item)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    MarketplaceEyebrow(item.category.rawValue)
                    Spacer()
                    Button { selection = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).keyboardShortcut(.cancelAction).help("Close")
                }
                HStack(spacing: 12) {
                    ExtensionIcon(symbol: item.symbol, installed: installed, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).bananaTypography(.sectionTitle).lineLimit(2)
                        Text(item.identifier).font(TabTypography.path(size: 11.5)).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                Text(summary(item)).bananaTypography(.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                inspectorActions(item)
                ExtensionPreview(item: item, formula: formula(for: item)).id(item)
                VStack(alignment: .leading, spacing: 8) { details(item) }
                links(item)
            }
            .padding(MarketplaceMetrics.inspectorPadding)
        }
        .background(Color.white.opacity(0.025))
    }

    private func enabledRow<Control: View>(_ detail: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Enabled").bananaTypography(.body, size: 13)
                Text(detail).bananaTypography(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            control()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func inspectorActions(_ item: ExtensionItem) -> some View {
        switch item {
        case .usage, .resources, .groupResources:
            enabledRow("Applies to open terminals.") { ReadoutSwitch(item) }
        case .plugin(let plugin) where catalog.installed.contains(plugin):
            VStack(alignment: .leading, spacing: 10) {
                enabledRow("Loads in new zsh tabs.") {
                    PluginSwitch(plugin: plugin).disabled(catalog.removing == plugin)
                }
                if hasUpdate(plugin) { installButton(plugin, updating: true, compact: false) }
            }
        case .plugin(let plugin):
            installButton(plugin, updating: false, compact: false)
        }
    }

    @ViewBuilder private func details(_ item: ExtensionItem) -> some View {
        switch item {
        case .usage:
            info("Source", "bananaShell")
            info("Shows", "Session and weekly limits from coding agents")
        case .resources:
            info("Source", "bananaShell")
            info("Shows", "CPU and memory on cards; a CPU badge on busy tabs")
        case .groupResources:
            info("Source", "bananaShell")
            info("Shows", "Total CPU and memory under each group's name")
            info("CPU", "100% is one full core")
        case .plugin(let plugin):
            let formula = catalog.formulae[plugin]
            let package = PinnedPackage.package(for: plugin)
            info("Source", package != nil ? "GitHub" : formula == nil ? (ShellPlugin.localExtensions.contains(plugin) ? "bananaShell" : "Installed copy") : "Homebrew")
            if let package {
                info("Version", package.version)
                info("License", package.license)
                if let includes = package.includes { info("Includes", includes) }
            } else if let formula {
                info("Version", formula.versions.stable)
                info("License", formula.license)
                if let dependencies = formula.dependencies, !dependencies.isEmpty {
                    info("Requires", dependencies.joined(separator: ", "))
                }
            }
            if catalog.installed.contains(plugin) {
                info("Location", catalog.pluginsDirectory.appendingPathComponent(plugin.id).path)
            }
        }
    }

    @ViewBuilder private func links(_ item: ExtensionItem) -> some View {
        if case .plugin(let plugin) = item {
            let homepage = PinnedPackage.package(for: plugin)?.homepage ?? catalog.formulae[plugin]?.homepage
            let removable = catalog.installed.contains(plugin)
            if homepage != nil || removable {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    if let homepage { Button("View Project") { NSWorkspace.shared.open(homepage) } }
                    if removable {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([catalog.pluginsDirectory.appendingPathComponent(plugin.id)])
                        }
                        Button("Remove", role: .destructive) { removal = plugin }
                            .foregroundStyle(.red)
                            .disabled(catalog.changingInstallation)
                            .accessibilityLabel("Remove " + plugin.id)
                    }
                }
                .buttonStyle(.borderless).bananaTypography(.secondary)
            }
        }
    }

    private func info(_ title: String, _ value: String) -> some View { MarketplaceInfoRow(title, value) }

    fileprivate struct PluginSwitch: View {
        let plugin: ShellPlugin
        @AppStorage var enabled: Bool
        init(plugin: ShellPlugin) {
            self.plugin = plugin
            _enabled = AppStorage(wrappedValue: false, "plugin." + plugin.id)
        }
        var body: some View {
            Toggle("Enabled", isOn: $enabled).toggleStyle(.switch).labelsHidden().controlSize(.small)
                .accessibilityLabel("Enable " + plugin.id)
        }
    }
}

// MARK: - Pieces

/// A rounded symbol tile; tinted with the accent while in use.
private struct ExtensionIcon: View {
    let symbol: String
    let installed: Bool
    var size: CGFloat = 40

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26)
            .fill(installed ? Color.accentColor.opacity(0.18) : Color.white.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: size * 0.26)
                .strokeBorder(installed ? Color.accentColor.opacity(0.35) : .white.opacity(0.08)))
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(installed ? Color.accentColor : .secondary))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private enum ExtensionRowMetrics {
    static let icon: CGFloat = 32
    static let spacing: CGFloat = 12
    static let padding: CGFloat = 12
    static let textInset = padding + icon + spacing
}

/// Icon, name, what it does, and its switch or Install button. Version, license and
/// the package name are in the inspector.
private struct ExtensionRow<Accessory: View>: View {
    let item: ExtensionItem
    let summary: String
    let installed: Bool
    let selected: Bool
    let open: () -> Void
    let accessory: () -> Accessory
    @AppStorage private var enabled: Bool
    @State private var hovering = false

    init(item: ExtensionItem, summary: String, installed: Bool, selected: Bool,
         open: @escaping () -> Void, @ViewBuilder accessory: @escaping () -> Accessory) {
        self.item = item; self.summary = summary; self.installed = installed; self.selected = selected
        self.open = open; self.accessory = accessory
        let setting = item.enabledSetting
        _enabled = AppStorage(wrappedValue: setting.initial, setting.key)
    }

    var body: some View {
        HStack(spacing: ExtensionRowMetrics.spacing) {
            ExtensionIcon(symbol: item.symbol, installed: installed && enabled, size: ExtensionRowMetrics.icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).bananaTypography(.headline, size: 13.5).lineLimit(1)
                Text(summary).bananaTypography(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            accessory().fixedSize()
        }
        .padding(.horizontal, ExtensionRowMetrics.padding).padding(.vertical, 9)
        .background(selected ? Color.accentColor.opacity(0.18) : Color.white.opacity(hovering ? 0.04 : 0))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(summary)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Show details", open)
    }
}
