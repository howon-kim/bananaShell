#if DEBUG
import AppKit
import SwiftUI
import SwiftTerm

/// Debug builds only: `bananaShell --render-marketplace out.png [WIDTHxHEIGHT] [card-id]`
/// (also `--render-extensions … [extension-id]`)
/// draws the Theme Marketplace off screen into a PNG and exits, without starting
/// terminals. Run it with `BANANASHELL_PROFILE` set to keep its files separate;
/// `-key value` arguments set preferences for the render (for example `-powerline YES`).
enum DebugSnapshots {
    @MainActor static func renderIfRequested() {
        let args = CommandLine.arguments
        // `--attach-dump tmux socket config session COLSxROWS seconds`: attaches a headless
        // SwiftTerm as a tmux client for the given time, then prints its visible screen.
        if let flag = args.firstIndex(of: "--attach-dump"), args.count > flag + 6 {
            let size = args[flag + 5].split(separator: "x").compactMap { Int($0) }
            let seconds = Double(args[flag + 6]) ?? 10
            let headless = HeadlessTerminal(queue: DispatchQueue(label: "attach"),
                                            options: SwiftTerm.TerminalOptions(cols: size[0], rows: size[1]),
                                            directDelivery: true) { _ in }
            headless.process.startProcess(executable: args[flag + 1],
                                          args: ["-u", "-L", args[flag + 2], "-f", args[flag + 3], "attach", "-t", args[flag + 4]],
                                          environment: ["TERM=xterm-256color", "LANG=en_US.UTF-8", "HOME=" + NSHomeDirectory()])
            // Optional resize schedule: "100x40@4,88x32@6.5" resizes the client like the app does.
            var elapsed = 0.0
            var finalRows = size[1]
            if args.count > flag + 7 {
                for step in args[flag + 7].split(separator: ",") {
                    let parts = step.split(separator: "@")
                    let dims = parts[0].split(separator: "x").compactMap { Int($0) }
                    let at = Double(parts[1]) ?? elapsed
                    Thread.sleep(forTimeInterval: max(0, at - elapsed)); elapsed = at
                    headless.terminal.terminalLock.withLock { headless.terminal.resize(cols: dims[0], rows: dims[1]) }
                    var ws = headless.getWindowSize()
                    _ = headless.process.updateWindowSize(&ws)
                    finalRows = dims[1]
                }
            }
            Thread.sleep(forTimeInterval: max(0, seconds - elapsed))
            let terminal = headless.terminal!
            for row in 0..<finalRows {
                print(terminal.getLine(row: row)?.translateToString(trimRight: true, skipNullCellsFollowingWide: true) ?? "")
            }
            exit(0)
        }
        // `--terminal-widths file`: prints how many columns SwiftTerm advances for each line of the file.
        if let flag = args.firstIndex(of: "--terminal-widths"), args.indices.contains(flag + 1),
           let data = FileManager.default.contents(atPath: args[flag + 1]) {
            final class Sink: SwiftTerm.TerminalDelegate { func send(source: SwiftTerm.Terminal, data: ArraySlice<UInt8>) {} }
            let sink = Sink()
            let terminal = SwiftTerm.Terminal(delegate: sink, options: SwiftTerm.TerminalOptions(cols: 120, rows: 5))
            for item in String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true) {
                terminal.feed(text: "\u{1b}[H\u{1b}[2J" + item)
                print("\(terminal.getCursorLocation().x)\t\(item)")
            }
            exit(0)
        }
        let modes = ["--render-marketplace", "--render-tabbar", "--render-settings", "--render-prompt-options", "--render-extensions", "--render-terminal", "--render-terminalbar", "--render-maximized", "--render-layout", "--render-group-editor", "--render-calibration", "--render-api-key", "--render-key-request", "--render-menu", "--render-dashboard"]
        // Never fall through to the app: it would open the saved windows a second time.
        if let unknown = args.dropFirst().first(where: { $0.hasPrefix("--render-") && !modes.contains($0) }) {
            print("Unknown mode " + unknown)
            exit(64)
        }
        guard let flag = args.firstIndex(where: modes.contains), args.indices.contains(flag + 1) else { return }
        let mode = args[flag]
        let tabBar = mode == "--render-tabbar"
        let output = URL(fileURLWithPath: args[flag + 1])
        var size = NSSize(width: 1280, height: 860)
        if args.indices.contains(flag + 2) {
            let parts = args[flag + 2].split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { size = NSSize(width: parts[0], height: parts[1]) }
        }
        let selection = args.indices.contains(flag + 3) ? args[flag + 3] : nil
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let host: NSView
        if tabBar {
            // A window's group bar with three groups; the last argument picks the selected tab.
            let state = WorkspaceState()
            state.activityBoards.setIcon(1, to: "claude")
            state.activityBoards.rename(1, to: "LingoBrowser")
            state.activityBoards.add()
            state.activityBoards.setIcon(2, to: "grok")
            state.activityBoards.add()
            // Three alerts in two terminals of one group, many in another.
            state.tabs = (0..<3).map { TabActivity(id: $0 + 1, shortcutSlot: $0, programIcon: nil, name: "zsh", status: "", directory: "~", busy: false, limits: [],
                                                       groupResources: ProcessResources(cpuPercent: $0 == 2 ? 142 : 6, memoryBytes: 230_000_000, processCount: 2)) }
            state.activityBoards.receive([0, 1], in: 1, asPage: false)
            state.activityBoards.receive([2], in: 2, asPage: false)
            state.unseenAlerts = [1: 1, 2: 2, 3: 120]
            state.activityBoards.select(3)
            // A page name shows the third group as that page.
            state.activityBoards.setAppPage(selection.flatMap(AppPage.init))
            state.selected = state.activityBoards.current.appPage?.tab ?? .activity
            host = NSHostingView(rootView: ThemedRoot(content: FavoriteTabs(state: state, select: { _ in })
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: shellSurface))))
        } else if mode == "--render-terminalbar" {
            // The terminal bar over three pages: two open, one collapsed; the
            // last argument "single" shows one page only.
            let state = WorkspaceState()
            let names = ["✳ Daily schedule", "✳ Terminal startup issue", "⠂ Claude Code", "xb", "~/Github/bananaShell", "npm run dev", "htop"]
            let icons: [String?] = ["claude", "claude", "claude", nil, nil, nil, nil]
            state.tabs = names.indices.map { TabActivity(id: $0 + 1, shortcutSlot: $0, programIcon: icons[$0], name: names[$0],
                                                         status: "", directory: "~", busy: false, limits: []) }
            state.activityBoards.reconcile(with: Array(names.indices))
            if selection != "single" {
                state.activityBoards.setGrid(.quad, keeping: 0)
                state.activityBoards.receive([], in: 1, asPage: true)
                _ = state.activityBoards.transfer([4, 5, 6], from: 1, to: 1, asPage: false, on: 1)
            } else {
                state.activityBoards = ActivityBoards()
                state.activityBoards.reconcile(with: [0, 1, 2, 3])
            }
            state.selected = .activity
            state.activityTerminal = 2
            state.unseenAlerts = [3: 1, 6: 2]
            host = NSHostingView(rootView: ThemedRoot(content: VStack(spacing: 0) {
                TerminalToolbar(state: state, select: { _ in }, focusTerminal: { _ in }, close: { _ in }, move: { _, _ in })
                    .frame(height: 34)
                Color(nsColor: shellSurface)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)))
        } else if mode == "--render-maximized" {
            // The title bar of a maximized terminal running a busy build.
            let state = WorkspaceState()
            state.tabs = [TabActivity(id: 1, shortcutSlot: 0, programIcon: "claude", name: "✳ Fix the release script",
                                      status: "claude running", directory: "~/Github/bananaShell", busy: true,
                                      limits: ["5-hour: 79% left · resets in 2h", "Weekly: 8% left · resets in 3d"],
                                      resources: ProcessResources(cpuPercent: 142, memoryBytes: 1_288_490_189, processCount: 6))]
            state.activityBoards.reconcile(with: [0])
            state.selected = .shell(1)
            host = NSHostingView(rootView: ThemedRoot(content: VStack(spacing: 0) {
                MaximizedTerminalHeader(state: state, restore: { _ in }, close: { _ in }).frame(height: ActivityTileLayout.header)
                Color(nsColor: PromptSetup.background(forShell: "/bin/zsh"))
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: PromptSetup.background(forShell: "/bin/zsh")))))
        } else if mode == "--render-menu" {
            host = menuHost(selection ?? "group")
        } else if mode == "--render-layout" {
            // A custom layout: one wide terminal beside a stack of five.
            let state = WorkspaceState()
            let names = ["✳ Refactor the layout model and terminal drag and drop handling", "npm run dev", "htop", "git log", "tail -f build.log", "~/Github/bananaShell"]
            state.tabs = names.indices.map { TabActivity(id: $0 + 1, shortcutSlot: $0, programIcon: $0 == 0 ? "claude" : nil, name: names[$0],
                                                         status: "", directory: "~/Github/bananaShell", busy: $0 == 0,
                                                         limits: $0 == 0 ? ["5-hour: 79% left · resets in 2h", "Weekly: 39% left · resets in 3d"] : [],
                                                         resources: $0 == 0 ? ProcessResources(cpuPercent: 0, memoryBytes: 187_700_000, processCount: 3) : nil) }
            let grid = ActivityGrid(.columns, [1, 5], weights: [0.62, 0.38])
            state.activityBoards = ActivityBoards(board: ActivityBoard(id: 1, grid: grid, slots: Array(names.indices)))
            if selection == "closed" {
                // Three columns after the last one's terminal was closed.
                state.activityBoards = ActivityBoards(board: ActivityBoard(id: 1, grid: ActivityGrid(.columns, [2, 2, 1]), slots: [0, 1, 2, 3, 4]))
                state.activityBoards.remove(4)
            }
            // A new group, before its layout is picked.
            if selection == "empty" { state.activityBoards = ActivityBoards() }
            if selection == "alerts" { state.unseenAlerts = [1: 2, 4: 1, 6: 120]; state.activityTerminal = 2 }
            if selection == "selected" { state.selectTerminals([1, 3, 4]); state.activityTerminal = 1 }
            if selection == "split" {
                // A 2×2 grid after dropping the fourth terminal on the first one's bottom edge.
                state.activityBoards = ActivityBoards(board: ActivityBoard(id: 1, grid: .quad, slots: [0, 1, 2, 3]))
                state.activityBoards.drop(3, onto: 0, zone: .bottom)
            }
            state.selected = .activity
            let views: [Int: NSView] = Dictionary(uniqueKeysWithValues: names.indices.map { i in
                let view = NSView()
                view.wantsLayer = true
                view.layer?.backgroundColor = PromptSetup.background(forShell: "/bin/zsh").cgColor
                return (i + 1, view)
            })
            host = NSHostingView(rootView: ThemedRoot(content: ZStack(alignment: .topTrailing) {
                ActivityPanel(state: state, terminalView: { views[$0] }, close: { _ in }, create: { _ in }, showPage: { _ in }, releaseFocus: {}, expand: { _ in })
                if selection == "drag" {
                    Color.clear.onAppear { DebugCardDrag.hover(window: state.id, group: 1, from: 5, over: 0, edge: .right) }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: shellSurface))))
        } else if mode == "--render-group-editor" {
            // The last argument picks the logo, "none", or "search:" and what to search for.
            let search = selection.flatMap { $0.hasPrefix("search:") ? String($0.dropFirst(7)) : nil }
            let icon = selection == "none" ? nil : search == nil ? selection ?? "claude" : "go"
            host = NSHostingView(rootView: ThemedRoot(content: EditBoardSheet(board: ActivityBoard(id: 1, icon: icon), search: search ?? "") { _, _ in }
                .background(Color(nsColor: shellSurface))))
        } else if mode == "--render-calibration" {
            // The last argument picks the circle (0 to 4), "hint" or "done".
            let circle = selection.flatMap { Int($0) } ?? (selection == "hint" ? 1 : 0)
            host = NSHostingView(rootView: GazeCalibrationScreen(
                index: circle, progress: selection == "hint" ? 0 : 0.6,
                hint: selection == "hint" ? "Look farther, out to this circle, and hold still." : nil,
                finished: selection == "done", cancel: {}))
        } else if mode == "--render-api-key" {
            // The last argument picks "new", "edit" (a .p8 key) or "detail" (a .p8 key).
            let record = APIKeyRecord(id: UUID(), name: "App Store Connect", service: "Apple", link: nil,
                                      privateKey: .init(keyID: "ABC123DEFG", issuerID: "00000000-0000-0000-0000-000000000000"),
                                      createdAt: Date(), modifiedAt: nil)
            let view = selection == "detail"
                ? AnyView(APIKeyDetail(record: record, store: .init(), delete: {}).padding(24).frame(maxHeight: .infinity, alignment: .top))
                : AnyView(APIKeyEditor(record: selection == "edit" ? record : nil, store: .init(), saved: { _ in }))
            host = NSHostingView(rootView: ThemedRoot(content: view.background(Color(nsColor: shellSurface))))
        } else if mode == "--render-key-request" {
            // The last argument picks "add", or the command to show.
            let record = APIKeyRecord(id: UUID(), name: "OpenAI", service: "OpenAI", link: nil, createdAt: Date(), modifiedAt: nil)
            let view = selection == "add"
                ? AnyView(APIKeyEditor(draft: APIKeyDraft(name: "OpenAI", service: "OpenAI", secret: "x", source: "OPENAI_API_KEY in .env"), store: .init(), saved: { _ in }))
                : AnyView(KeyUseRequestView(key: record, variable: "OPENAI_API_KEY", command: selection ?? "/opt/homebrew/bin/npm start",
                                            directory: "~/Github/bananaShell", answer: { _ in }))
            host = NSHostingView(rootView: ThemedRoot(content: view.background(Color(nsColor: shellSurface))))
        } else if mode == "--render-settings" {
            host = NSHostingView(rootView: ThemedRoot(content: PromptSettings(initialSection: selection, didChange: {})
                .background(Color(nsColor: shellSurface))))
        } else if mode == "--render-terminal" {
            // Feeds a captured `tmux capture-pane -e` file (the last argument) into a
            // terminal configured like a zsh tab, to check how output is drawn.
            let terminal = ComposingProcessTerminalView(frame: NSRect(origin: .zero, size: size))
            terminal.font = terminalFont(size: 14)
            terminal.lineSpacing = 1.15
            terminal.nativeBackgroundColor = PromptSetup.background(forShell: "/bin/zsh")
            terminal.nativeForegroundColor = NSColor(white: 0.93, alpha: 1)
            if let path = selection, let data = FileManager.default.contents(atPath: path) {
                let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: "\r\n")
                terminal.feed(text: text)
            }
            host = terminal
        } else if mode == "--render-dashboard" {
            // `empty` shows the page without finished work.
            let model = DashboardModel(), state = WorkspaceState()
            state.selected = .dashboard
            var terminals: [UUID: NSView] = [:]
            let samples: [(ClaudeCompletion.Source, String, String, String?, TimeInterval, Bool, String?)] = [
                (.claude, "Fix checkout totals", "Storefront", "main", 20, false, "The totals now include tax before the discount. All 48 tests pass, and I added two for carts with a gift card."),
                (.codex, "Review cart tests", "Storefront", "cart-tests", 340, false, "Found one flaky test: it depends on the clock. I replaced the real time with a fixed date."),
                (.claude, "Draft setup guide", "Handbook", "main", 2900, true, "The guide is ready in docs/setup.md. Should I link it from the README?"),
                (.grok, "Compare log formats", "Servers", nil, 9000, true, nil)]
            if selection != "empty" {
                model.show(samples.map { source, title, group, branch, age, seen, summary in
                    let id = UUID()
                    let view = ComposingProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
                    view.font = terminalFont(size: 14)
                    view.nativeBackgroundColor = PromptSetup.background(forShell: "/bin/zsh")
                    view.feed(text: "> " + title + "\r\n\r\n" + (summary ?? "Done.") + "\r\n\r\n> ")
                    terminals[id] = view
                    if title == "Draft setup guide" { state.dashboardTerminal = id }
                    return DashboardCard(terminal: FinishedTerminal(id: id, source: source, summary: summary, finished: Date(timeIntervalSinceNow: -age), seen: seen,
                                                             background: branch == "cart-tests" ? true : nil),
                                  title: title, group: group, branch: branch, path: "~/Developer",
                                  window: source == .grok ? UUID() : state.id)
                }, working: 2)
            }
            host = NSHostingView(rootView: ThemedRoot(content: DashboardView(model: model, state: state, terminal: { id in
                terminals[id].map { ($0, PromptSetup.background(forShell: "/bin/zsh")) }
            }).background(Color(nsColor: shellSurface))))
        } else if mode == "--render-extensions" {
            host = NSHostingView(rootView: ThemedRoot(content: ExtensionMarketplaceView(initialSelection: selection)))
        } else if mode == "--render-prompt-options" {
            host = NSHostingView(rootView: ThemedRoot(content: PromptOptionsView(changed: {}, turnOn: {})
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Color(white: 0.17))))
        } else {
            host = NSHostingView(rootView: ThemedRoot(content: ThemeMarketplaceView(initialSelection: selection)))
        }
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        // Composited by the window server like any window, but kept below the
        // desktop picture so it never shows; only this process's window is read.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.setFrameOrigin(NSScreen.main?.visibleFrame.origin ?? .zero)
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(mode == "--render-menu" ? 0.8 : 2.5))
        if mode == "--render-menu", selection == "tabs" {
            if args.contains("--check") { checkVerticalTabs(in: window) }
            // `--command`: with the Command key held.
            if args.contains("--command"), let held = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55) {
                NSApp.postEvent(held, atStart: false)
                while let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.5), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
                window.orderFront(nil)
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            }
        } else if mode == "--render-menu" { checkMenu(selection ?? "group", in: window, output: output) }
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let symbol = dlsym(handle, "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?
                .takeRetainedValue() else { exit(1) }
        let rep = NSBitmapImageRep(cgImage: image)
        do { try rep.representation(using: .png, properties: [:])?.write(to: output) } catch { exit(1) }
        exit(0)
    }

    private static let menuState = WorkspaceState()

    /// `--render-menu out.png WxH group|colors|resources|resourcecolors|card|groups|usage|processes|branches|terminal|text|toolbar|tabs`: right-clicks a view with a real
    /// event, draws the menu over it, then checks how the menu closes and that a choice runs.
    @MainActor private static func menuHost(_ kind: String) -> NSView {
        let state = menuState
        state.tabs = (0..<3).map { TabActivity(id: $0 + 1, shortcutSlot: $0, programIcon: nil, name: "zsh", status: "", directory: "~", busy: false, limits: []) }
        state.activityBoards = ActivityBoards(board: ActivityBoard(id: 1, grid: ActivityGrid(.columns, [1, 2]), slots: [0, 1, 2]))
        state.activityBoards.add()
        state.activityBoards.select(1)
        state.selected = .activity
        if kind == "terminal" {
            let view = ComposingProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            view.contextActions = TerminalContextActions(showMenu: { ContextMenuPanel.open($0, for: $1, in: $2) },
                                                         wantsMouse: { false }, directory: { "/tmp" }, clearScrollback: { print("cleared") },
                                                         inCopyMode: { false })
            return view
        }
        if kind.hasPrefix("resource") {
            // More than the list shows at once, the busiest last, and one not measured yet.
            state.tabs = (0..<12).map { index in
                TabActivity(id: index + 1, shortcutSlot: index, programIcon: index == 11 ? "claude" : nil,
                            name: index == 11 ? "✳ Fix the release script and the notes that go with it" : "zsh \(index + 1)", status: "",
                            directory: "~", busy: index == 11, limits: [],
                            groupResources: index == 5 ? nil : ProcessResources(cpuPercent: index == 11 ? 142 : 0, memoryBytes: UInt64(index + 1) * 90_000_000, processCount: 2))
            }
            state.activityBoards = ActivityBoards(board: ActivityBoard(id: 1, grid: ActivityGrid(.columns, [3, 3, 3, 3]), slots: Array(0..<12)))
        }
        let surface = Color(nsColor: shellSurface)
        if kind == "text" {
            return NSHostingView(rootView: ThemedRoot(content: VStack(alignment: .leading, spacing: 0) {
                TextField("", text: .constant("typed text")).frame(height: 40)
                Text("text to copy").textSelection(.enabled).frame(height: 40)
                SecureField("", text: .constant("secret")).frame(height: 40)
                ShellMenuPicker(title: "Dark", selection: .constant(3), options: (0..<30).map { (value: $0, title: "Theme \($0)") }).frame(height: 40)
                Spacer()
            }.padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading).background(surface)))
        }
        if kind == "groups" {
            // The card's list of groups to move to: a logo, a missing one, a name and none.
            for (id, icon, title) in [(2, "fastapi", "Dozoo"), (3, "claude", "BananaShell"), (4, "no-such-logo", "Moomu"),
                                      (5, nil, "HabitPlate"), (6, nil, nil)] as [(Int, String?, String?)] {
                if id > 2 { state.activityBoards.add() }
                state.activityBoards.setIcon(id, to: icon)
                if let title { state.activityBoards.rename(id, to: title) }
            }
            state.activityBoards.select(1)
        }
        if kind == "usage" || kind == "processes" {
            // A busy agent, listing this process's own tree, which works between two samples.
            _ = ProcessResourceSampler.shared.sample([(UUID(), getppid())])
            let end = Date().addingTimeInterval(0.2)
            while Date() < end {}
            _ = ProcessResourceSampler.shared.sample([(UUID(), getppid())])
            state.tabs[0] = TabActivity(id: 1, shortcutSlot: 0, programIcon: "claude", name: "✳ Fix the release script", status: "claude running",
                                        directory: "~/Github/bananaShell", busy: true,
                                        limits: ["5-hour: 79% left · resets in 2h", "Weekly: 8% left · resets in 3d"],
                                        resources: ProcessResources(cpuPercent: 42, memoryBytes: 187_700_000, processCount: 3), pid: getppid())
        }
        if kind == "tabs" { return tabsHost(state) }
        if kind == "branches" {
            // The branches of the repository this was started in, which the check switches.
            let folder = FileManager.default.currentDirectoryPath
            state.tabs[0] = TabActivity(id: 1, shortcutSlot: 0, programIcon: nil, name: "zsh", status: "", directory: folder, busy: false,
                                        limits: [], branch: CompletionOrigin.branch(in: folder))
        }
        if ["card", "groups", "usage", "processes", "branches"].contains(kind) {
            return NSHostingView(rootView: ThemedRoot(content: ActivityPanel(state: state, terminalView: { _ in nil }, close: { _ in }, create: { _ in },
                                                                             showPage: { _ in }, releaseFocus: {}, expand: { _ in }).background(surface)))
        }
        return NSHostingView(rootView: ThemedRoot(content: VStack(spacing: 0) {
            FavoriteTabs(state: state, select: { _ in }, focusTerminal: { state.activityTerminal = $0 }).frame(height: 40)
            surface
        }.background(surface)))
    }

    /// Three groups, one folded and one with two pages. `-verticalTabs YES` shows the tree.
    @MainActor private static func tabsHost(_ state: WorkspaceState) -> NSView {
        // `-mixedTerminals YES`: limits and branches differ, so the cards keep theirs.
        let mixed = UserDefaults.standard.bool(forKey: "mixedTerminals")
        let names = ["✳ Fix checkout totals", "npm run dev", "✳ Review cart tests", "zsh", "~/Developer/bench", "server logs", "✳ Draft setup guide", "zsh"]
        state.tabs = names.enumerated().map { index, name in
            let resources = ProcessResources(cpuPercent: index == 1 ? 96 : 2, memoryBytes: 210_000_000, processCount: 2)
            return TabActivity(id: index + 1, shortcutSlot: index, programIcon: name.hasPrefix("✳") ? "claude" : nil, name: name, status: "",
                               directory: "~/Developer", busy: index < 3, working: index == 0,
                               limits: name.hasPrefix("✳") ? ["5-hour: \(mixed && index == 2 ? 22 : 81)% left · resets in 2 hr", "Weekly: 64% left · resets in 3 days"] : [],
                               resources: resources, groupResources: resources, branch: mixed && index == 1 ? "cart-tests" : "main")
        }
        state.activityBoards = ActivityBoards(board: ActivityBoard(id: 1, grid: .quad, slots: Array(0..<6), customTitle: "Storefront", icon: "claude"))
        state.activityBoards.receiveGroup(ActivityBoard(id: 2, slots: [6], customTitle: "Handbook"), slots: [6])
        state.activityBoards.receiveGroup(ActivityBoard(id: 3, slots: [7], customTitle: "Servers"), slots: [7])
        if let last = state.activityBoards.boards.last { state.activityBoards.setFolded(last.id, true) }
        if let first = state.activityBoards.boards.first { state.activityBoards.select(first.id) }
        state.selected = .activity
        state.activityTerminal = 1
        state.unseenAlerts = [3: 1, 8: 2]
        if UserDefaults.standard.bool(forKey: "dashboardTerminals") { state.selected = .dashboard }
        if state.slimTabs { state.showFlyout(state.activityBoards.selected) }
        let dashboard = DashboardModel()
        dashboard.show(["Fix checkout totals", "Review cart tests"].map { title in
            DashboardCard(terminal: FinishedTerminal(id: UUID(), source: .claude, summary: "All 48 tests pass.", finished: Date(), seen: false),
                          title: title, group: "Storefront", branch: "main", path: "~/Developer", window: UUID())
        }, working: 4)
        func tabs(_ placement: FavoriteTabs.Placement) -> FavoriteTabs {
            FavoriteTabs(placement: placement, state: state, select: { state.selected = $0 },
                         receiveDrop: { tabDrops.append("\($0.slots) to group \($1)"); return true },
                         openDashboard: { state.selected = .dashboard }, dashboard: dashboard,
                         focusTerminal: { state.activityTerminal = $0 },
                         receiveTerminal: { tabDrops.append("\($0.slots) to terminal \($2)"); return true })
        }
        return NSHostingView(rootView: ThemedRoot(content: VStack(spacing: 0) {
            tabs(.titleBar).frame(height: 40)
            // `-verticalTabsWidth 56`: slim, with the first group's list open.
            ZStack(alignment: .leading) {
                let width = UserDefaults.standard.verticalTabs ? state.tabsWidth : 0
                if UserDefaults.standard.bool(forKey: "dashboardTerminals") {
                    DashboardView(model: dashboard, state: state, terminal: { _ in nil }).padding(.leading, width)
                } else {
                    ActivityPanel(state: state, terminalView: { _ in nil }, close: { _ in }, create: { _ in },
                                  showPage: { _ in }, releaseFocus: {}, expand: { _ in }).padding(.leading, width)
                }
                if width > 0 {
                    tabs(.sidebar).frame(width: state.slimTabs ? 320 : width)
                        .background(alignment: .leading) { Color.primary.opacity(0.04).frame(width: width) }
                }
            }
        }.background(Color(nsColor: shellSurface))))
    }

    private static var tabDrops: [String] = []

    /// `--render-menu out.png 1100x620 tabs --check`: works the tree with real events. It changes
    /// the `verticalTabs` setting, so run it from a build with a different bundle ID.
    @MainActor private static func checkVerticalTabs(in window: NSWindow) {
        func pump(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            }
        }
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ top: CGFloat) {
            guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: window.frame.height - top), modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(event, atStart: false)
            pump(0.03)
        }
        func click(_ x: CGFloat, _ top: CGFloat) { send(.leftMouseDown, x, top); send(.leftMouseUp, x, top); pump(0.5) }
        func drag(_ x: CGFloat, from start: CGFloat, to end: CGFloat) {
            send(.leftMouseDown, x, start)
            for step in 1...8 { send(.leftMouseDragged, x, start + (end - start) * CGFloat(step) / 8) }
            pump(0.3)
            send(.leftMouseUp, x, end)
            pump(0.6)
        }
        var failed = false
        func expect(_ passed: Bool, _ what: String) { print(passed ? "ok  " : "FAIL", what); if !passed { failed = true } }
        pump(0.1)
        for _ in 0..<20 where !window.isVisible { window.orderFront(nil); pump(0.1) }
        let state = menuState
        func order() -> [String] { state.activityBoards.boards.map(\.title) }
        click(980, 20)
        expect(ContextMenuPanel.current != nil, "the title bar's limits open their menu")
        ContextMenuPanel.current?.dismiss()
        pump(0.2)
        click(58, 20)
        expect(state.selected == .dashboard, "the home button opens the Dashboard")
        click(58, 20)
        expect(state.selected == .activity, "the home button goes back")
        click(90, 145)
        expect(state.activityTerminal == 2, "click focuses a terminal")
        click(18, 62)
        expect(state.activityBoards.boards[0].isFolded == true, "chevron folds the group")
        click(18, 62)
        expect(state.activityBoards.boards[0].isFolded == nil, "chevron unfolds the group")
        click(60, 228)
        expect(state.activityBoards.current.page == 1, "page label shows the page")
        drag(90, from: 203, to: 116)
        expect(tabDrops.last == "[3] to terminal 0", "terminal reorders in its page: \(tabDrops)")
        drag(90, from: 203, to: 387)
        expect(tabDrops.last == "[3] to group \(state.activityBoards.boards[2].id)", "terminal moves to another group: \(tabDrops)")
        drag(90, from: 320, to: 45)
        expect(order() == ["Handbook", "Storefront", "Servers"], "group reorders: \(order())")
        click(15, 20)
        expect(!UserDefaults.standard.verticalTabs, "button returns the tabs to the top")
        click(window.frame.width - 15, 20)
        expect(UserDefaults.standard.verticalTabs, "button brings the sidebar back")
        expect([56, 139, 140, 200, 900].map { VerticalTabs.fitted($0) } == [56, 56, 180, 200, 420], "widths snap to slim or the list's limits")
        state.tabsWidth = VerticalTabs.slimWidth
        pump(0.5)
        click(28, 40 + 8 + 20)
        expect(state.activityBoards.current.title == "Handbook", "slim icon shows its group")
        state.showFlyout(state.activityBoards.boards[1].id)
        pump(0.5)
        // Storefront's second terminal: below its icon's top, the header, the page label and a row.
        click(150, 40 + 8 + 46 + 42 + 23 + 29 + 14)
        expect(state.activityTerminal == 2, "the floating list focuses a terminal")
        state.showFlyout(nil)
        pump(0.5)
        expect(state.flyoutGroup == nil, "the floating list closes")
        if failed { exit(1) }
    }

    @MainActor private static func checkMenu(_ kind: String, in window: NSWindow, output: URL) {
        func pump(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            }
        }
        func click(_ type: NSEvent.EventType, _ point: NSPoint, in target: NSWindow) {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: target.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(event, atStart: false)
        }
        // The first event pass finishes launching, which hides windows shown before it.
        pump(0.1)
        window.orderFront(nil)
        ContextMenuClicks.install()
        ContextMenuPanel.takesKeyboard = false
        var window = window
        var tab: NSPoint?
        let holder = ToolbarHolder()
        if kind == "toolbar", let bar = window.contentView {
            // The group tabs where the app has them: in the window's toolbar.
            let size = window.frame.size, level = window.level, origin = window.frame.origin
            window.contentView = nil
            window.orderOut(nil)
            window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbarStyle = .unified
            window.contentView = NSView()
            holder.view = bar
            bar.widthAnchor.constraint(greaterThanOrEqualToConstant: 400).isActive = true
            bar.heightAnchor.constraint(equalToConstant: 40).isActive = true
            let toolbar = NSToolbar(identifier: "check")
            toolbar.delegate = holder
            toolbar.displayMode = .iconOnly
            window.toolbar = toolbar
            window.level = level
            window.setFrameOrigin(origin)
            window.orderFront(nil)
            pump(0.5)
            let frame = bar.convert(bar.bounds, to: nil)
            print("tabs at", frame, "in window", window.frame.size)
            tab = NSPoint(x: frame.minX + 60, y: frame.maxY - 20)
        }
        let height = window.frame.height
        let usage = kind == "usage" || kind == "processes", branches = kind == "branches"
        let spot = tab ?? (usage ? NSPoint(x: window.frame.width / 2 - 90, y: height - 18) : branches ? NSPoint(x: 105, y: height - 27) : nil) ?? NSPoint(x: kind == "terminal" ? 200 : 60, y: height - (kind == "terminal" ? 120 : kind == "card" || kind == "groups" ? 26 : 20))
        func open() {
            // Launching can hide windows at any point early on.
            for _ in 0..<20 where !window.isVisible { window.orderFront(nil); pump(0.1) }
            if !window.isVisible { print("the test window stays hidden", NSApp.isHidden) }
            click(usage || branches ? .leftMouseDown : .rightMouseDown, spot, in: window)
            click(usage || branches ? .leftMouseUp : .rightMouseUp, spot, in: window)
            for _ in 0..<50 where ContextMenuPanel.current == nil { pump(0.02) }
            ContextMenuPanel.current?.level = window.level
            ContextMenuPanel.current?.order(.above, relativeTo: window.windowNumber)
            pump(0.5)
        }
        /// Clicks the middle of a line, counted from the top of the menu.
        func choose(_ line: CGFloat) {
            guard let menu = ContextMenuPanel.current else { return }
            let point = NSPoint(x: menu.frame.width / 2, y: menu.frame.height - 24 - 10 - 30 * (line + 0.5))
            click(.leftMouseDown, point, in: menu)
            click(.leftMouseUp, point, in: menu)
            pump(0.4)
        }
        open()
        guard let menu = ContextMenuPanel.current else { print("FAIL the menu did not open"); exit(1) }
        if kind == "colors" { choose(1) }
        if kind == "resourcecolors" { choose(12.67) }
        if kind == "groups" { choose(2.6) }
        // Below the header (46) and two meters.
        if kind == "processes" { choose(5.13) }
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        if let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
           let symbol = dlsym(handle, "CGWindowListCreateImageFromArray") {
            var ids = [menu, window].map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
            if let list = CFArrayCreate(nil, &ids, ids.count, nil),
               let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 0)?.takeRetainedValue() {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: output)
            }
        }
        var failed = false
        func check(_ name: String, _ passed: Bool) { print(passed ? "PASS" : "FAIL", name); if !passed { failed = true } }
        click(.leftMouseDown, NSPoint(x: window.frame.width - 10, y: 10), in: window)
        click(.leftMouseUp, NSPoint(x: window.frame.width - 10, y: 10), in: window)
        pump(0.4)
        check("a click outside closes it", ContextMenuPanel.current == nil)
        open()
        check("it opens again", ContextMenuPanel.current != nil)
        if let menu = ContextMenuPanel.current,
           let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: menu.windowNumber,
                                         context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
            NSApp.postEvent(escape, atStart: false)
            pump(0.4)
            check("Escape closes it", ContextMenuPanel.current == nil)
        }
        if kind == "card" {
            open(); choose(0)
            check("a choice runs", menuState.selectedTerminals.count == 3 && ContextMenuPanel.current == nil)
        }
        if kind == "resources" {
            // Below the header (46) and its divider (17).
            open(); choose(2.1)
            check("a click on the busiest terminal shows it", menuState.activityTerminal == 12 && ContextMenuPanel.current == nil)
        }
        if kind == "resourcecolors" {
            // The colors still unfold from their row, now below the nine lines and another divider.
            open(); choose(12.67); choose(15.27)
            check("a color is set from under the list", menuState.activityBoards.boards[0].colorScheme == TerminalTheme.defaultScheme && ContextMenuPanel.current == nil)
        }
        if kind == "branches" {
            open(); choose(0); pump(1)
            print("now on", CompletionOrigin.branch(in: FileManager.default.currentDirectoryPath) ?? "no branch")
        }
        if kind == "groups" {
            // The page unfolds from its row: a title line and a divider, then its lines.
            open(); choose(2.6); choose(4.1)
            check("a click on a line moves the terminal", menuState.activityBoards.boards[1].slots.count == 1 && ContextMenuPanel.current == nil)
        }
        if kind == "colors" {
            open(); choose(1); choose(3.6)
            check("a color is set", menuState.activityBoards.boards[0].colorScheme == TerminalTheme.defaultScheme && ContextMenuPanel.current == nil)
        }
        if kind == "toolbar" {
            click(.rightMouseDown, NSPoint(x: window.frame.width - 20, y: spot.y), in: window)
            click(.rightMouseUp, NSPoint(x: window.frame.width - 20, y: spot.y), in: window)
            pump(0.4)
            check("empty toolbar space opens nothing", ContextMenuPanel.current == nil)
        }
        if kind == "text" {
            for (name, row, type) in [("selectable text", 60.0, NSEvent.EventType.rightMouseDown), ("a password field", 100, .rightMouseDown),
                                      ("a picker", 140, .leftMouseDown)] {
                let point = NSPoint(x: name == "a picker" ? 70 : 40, y: height - row)
                click(type, point, in: window)
                click(type == .leftMouseDown ? .leftMouseUp : .rightMouseUp, point, in: window)
                pump(0.4)
                check(name + " opens the menu", ContextMenuPanel.current != nil)
                ContextMenuPanel.current?.dismiss()
                pump(0.2)
            }
        }
        exit(failed ? 1 : 0)
    }

    private final class ToolbarHolder: NSObject, NSToolbarDelegate {
        var view: NSView?
        private let id = NSToolbarItem.Identifier("tabs")
        func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [id] }
        func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [id] }
        func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.view = view
            return item
        }
    }
}
#endif
