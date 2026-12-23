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
        let modes = ["--render-marketplace", "--render-tabbar", "--render-settings", "--render-prompt-options", "--render-extensions", "--render-terminal", "--render-terminalbar", "--render-maximized", "--render-layout", "--render-group-editor", "--render-calibration", "--render-api-key", "--render-key-request"]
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
            host = NSHostingView(rootView: ThemedRoot(content: EditBoardSheet(board: ActivityBoard(id: 1, icon: "claude")) { _, _ in }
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
        RunLoop.main.run(until: Date().addingTimeInterval(2.5))
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let symbol = dlsym(handle, "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?
                .takeRetainedValue() else { exit(1) }
        let rep = NSBitmapImageRep(cgImage: image)
        do { try rep.representation(using: .png, properties: [:])?.write(to: output) } catch { exit(1) }
        exit(0)
    }
}
#endif
