import AppKit
import SwiftUI
import WebKit

/// A web page that stays open, reloads after random waits, and reports when one
/// of the chosen components changes. It lives until it is closed or the app quits.
@MainActor
final class BrowserMonitor: NSObject, ObservableObject, Identifiable {
    struct Component: Identifiable, Equatable {
        let id = UUID()
        var watch: BrowserWatch
        var label: String
        var changes = 0
    }

    struct Event: Identifiable, Equatable {
        let id = UUID()
        let date = Date()
        let text: String
        var alert = false
    }

    /// What a component showed at one check. The text keeps its capitals for the alert.
    struct Reading: Equatable {
        var text = ""
        var tables = 0
        var missing = false
    }

    nonisolated let id = UUID()
    let webView: WKWebView
    @Published var address = ""
    @Published private(set) var title = "New monitor"
    @Published private(set) var pageURL: URL?
    /// While on, every click on the page adds a component or takes it out.
    @Published var selecting = false { didSet { if selecting != oldValue { sendPicking() } } }
    @Published private(set) var components: [Component] = []
    @Published private(set) var watching = false
    @Published private(set) var checks = 0
    @Published private(set) var nextRefresh: Date?
    @Published private(set) var events: [Event] = []
    @Published private(set) var error: String?
    /// Shortest and longest wait between refreshes, in seconds.
    var interval: ClosedRange<Double> = 5...10
    var onAlert: ((BrowserMonitor, String) -> Void)?

    private var frames: [String: WKFrameInfo] = [:]
    private var loadFinish: ((String?) -> Void)?
    private var task: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var titleObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?

    /// Monitors share one cookie store of their own, so a sign-in is kept for the next one.
    private static let storeID = UUID(uuidString: "5C1E8F2A-3B7D-4E60-9A14-7D2F6B90C3E8")!

    init(store: WKWebsiteDataStore? = nil) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store ?? BrowserAutomation.dataStore(for: Self.storeID)
        // Keep checking while another page of the app is shown.
        if #available(macOS 14, *) { configuration.preferences.inactiveSchedulingPolicy = .none }
        for source in [BrowserAutomation.replayScript, Self.pickScript] {
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 640), configuration: configuration)
        super.init()
        configuration.userContentController.add(WeakHandler(self), name: "bananaShell")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.underPageBackgroundColor = .white
        // The title can arrive after the page has finished loading.
        titleObservation = webView.observe(\.title) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.updateTitle() }
        }
        // A script can change the address without a new document load.
        urlObservation = webView.observe(\.url) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.rememberPage() }
        }
    }

    private func updateTitle() {
        guard !watching, let pageURL else { return }
        title = webView.title.flatMap { $0.isEmpty ? nil : $0 } ?? pageURL.host ?? "Monitor"
    }

    /// Keeps the address and the page Start will reload on the screen now showing.
    private func rememberPage() {
        guard !watching, let url = webView.url, let accepted = BrowserAutomation.acceptedURL(url.absoluteString) else { return }
        address = accepted.absoluteString
        pageURL = accepted
        updateTitle()
    }

    // MARK: Setting up

    func go() {
        guard let url = BrowserAutomation.acceptedURL(address) ?? BrowserAutomation.acceptedURL("https://" + address) else {
            error = "Enter an http or https address."
            return
        }
        error = nil
        address = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    func remove(_ component: Component) {
        guard !watching else { return }
        components.removeAll { $0.id == component.id }
        markComponents()
    }

    func clearComponents() {
        guard !watching else { return }
        components = []
        markComponents()
    }

    var canStart: Bool { !watching && pageURL != nil && !components.isEmpty }

    func start() {
        rememberPage()
        guard canStart, let page = pageURL else { return }
        selecting = false
        error = nil
        checks = 0
        for index in components.indices { components[index].changes = 0 }
        watching = true
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Web page monitor")
        note("Started with \(components.count) component\(components.count == 1 ? "" : "s")")
        task = Task { [weak self] in await self?.watch(page) }
    }

    func stop() {
        guard watching else { return }
        note("Stopped")
        end()
    }

    func close() {
        end()
        onAlert = nil
        webView.stopLoading()
        titleObservation = nil
        urlObservation = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.removeFromSuperview()
    }

    private func end() {
        task?.cancel()
        task = nil
        finishLoad("Stopped")
        watching = false
        nextRefresh = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    // MARK: Watching

    private func watch(_ page: URL) async {
        guard var previous = await readAll(), !Task.isCancelled else { return }
        markComponents()
        while !Task.isCancelled {
            let wait = Double.random(in: interval)
            nextRefresh = Date().addingTimeInterval(wait)
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            nextRefresh = nil
            // A page that did not load says nothing about its components.
            if let problem = await refresh(page) {
                guard !Task.isCancelled else { return }
                note("Could not refresh: " + problem)
                continue
            }
            let current = await readAll()
            guard !Task.isCancelled else { return }
            markComponents()
            guard let current, !(current.contains(where: \.missing) && movedAway(from: page)) else {
                alert("The page now asks to sign in or opens another address. Open it, then start again.")
                end()
                return
            }
            checks += 1
            var changes: [String] = []
            for index in components.indices {
                guard let change = Self.change(label: components[index].label, from: previous[index], to: current[index]) else { continue }
                components[index].changes += 1
                changes.append(change)
            }
            previous = current
            if !changes.isEmpty { alert(changes.joined(separator: "\n")) }
        }
    }

    static func change(label: String, from old: Reading, to new: Reading) -> String? {
        guard old != new else { return nil }
        if new.missing { return "\(label) disappeared." }
        if old.missing { return "\(label) appeared." }
        if old.tables == 0 && new.tables > 0 { return "A table appeared in \(label)." }
        func short(_ text: String) -> String { text.isEmpty ? "empty" : text.count > 60 ? text.prefix(60) + "…" : text }
        if old.text == new.text { return "\(label) changed." }
        let change = short(old.text) + " → " + short(new.text)
        // A label is what the component said when it was picked, so it is often in the change already.
        return old.text.hasPrefix(label) || new.text.hasPrefix(label) ? change : label + ": " + change
    }

    private func movedAway(from page: URL) -> Bool {
        guard let now = webView.url else { return true }
        return now.host != page.host || now.path != page.path
    }

    /// Reloads the watched page. Returns what went wrong, if anything did.
    private func refresh(_ page: URL) async -> String? {
        let problem: String? = await withCheckedContinuation { continuation in
            finishLoad("Interrupted")
            var waiting: CheckedContinuation<String?, Never>? = continuation
            loadFinish = { waiting?.resume(returning: $0); waiting = nil }
            let finish = loadFinish
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { finish?("The page took too long.") }
            // Same path is the watched page, even when a script arrived there
            // without a document load. Reloading keeps that page's history state.
            if let now = webView.url, now.host == page.host, now.path == page.path {
                webView.reload()
            } else {
                webView.load(URLRequest(url: page))
            }
        }
        return problem
    }

    private func finishLoad(_ problem: String?) {
        let finish = loadFinish
        loadFinish = nil
        finish?(problem)
    }

    /// Reads every component once the page has stopped changing them. A component
    /// that is not there gets longer to appear. Nil means a sign-in is in the way.
    private func readAll() async -> [Reading]? {
        let deadline = Date().addingTimeInterval(15)
        var latest: [Reading] = []
        var since = Date()
        while !Task.isCancelled {
            var readings: [Reading] = []
            var password = false
            for component in components {
                let (reading, blocked) = await read(component.watch)
                readings.append(reading)
                password = password || blocked
            }
            if readings != latest { latest = readings; since = Date() }
            let quiet = Date().timeIntervalSince(since)
            if quiet >= (readings.contains(where: \.missing) ? 5 : 1) || Date() >= deadline { return password ? nil : latest }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return nil
    }

    private func read(_ watch: BrowserWatch) async -> (Reading, password: Bool) {
        let absent = Reading(missing: true)
        let frame = frames[Self.key(watch.framePath)]
        guard watch.framePath.isEmpty || frame != nil,
              let data = try? JSONSerialization.data(withJSONObject: watch.target.payload(action: "read", text: "")),
              let value = try? await webView.callAsyncJavaScript("return window.__bananaWatch.read(JSON.parse(payload));",
                  arguments: ["payload": String(decoding: data, as: UTF8.self)],
                  in: watch.framePath.isEmpty ? nil : frame, contentWorld: .page) as? String,
              let result = try? JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: Any] else { return (absent, false) }
        guard result["ok"] as? Bool == true else { return (absent, result["password"] as? Bool ?? false) }
        return (Reading(text: result["text"] as? String ?? "", tables: result["tables"] as? Int ?? 0), false)
    }

    private func note(_ text: String, alert: Bool = false) {
        events.insert(Event(text: text, alert: alert), at: 0)
        if events.count > 200 { events.removeLast() }
    }

    private func alert(_ text: String) {
        note(text, alert: true)
        onAlert?(self, text)
    }

    // MARK: Picking

    fileprivate func receive(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        let path = (body["framePath"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
        switch body["kind"] as? String {
        case "frame":
            frames[Self.key(path)] = message.frameInfo
            sendPicking()
            markComponents()
        case "pick":
            guard selecting, !watching, let selectors = body["selectors"] as? [String], !selectors.isEmpty else { return }
            if body["sensitive"] as? Bool == true {
                error = "Password fields cannot be watched."
                return
            }
            error = nil
            if let index = components.firstIndex(where: { $0.watch.selectors == selectors && $0.watch.framePath == path }) {
                components.remove(at: index)
            } else {
                let name = body["name"] as? String ?? ""
                components.append(Component(watch: BrowserWatch(selectors: selectors, role: nil, name: nil, framePath: path),
                                            label: name.isEmpty ? "Component" : name))
            }
            markComponents()
        default: break
        }
    }

    private static func key(_ path: [Int]) -> String { path.map(String.init).joined(separator: ".") }

    private func sendPicking() {
        for frame in [nil] + frames.filter({ !$0.key.isEmpty }).values.map(Optional.some) {
            webView.evaluateJavaScript("window.__bananaPick && window.__bananaPick(\(selecting))", in: frame, in: .page)
        }
    }

    private func markComponents() {
        var byFrame: [String: [[String: Any]]] = ["": []]
        for key in frames.keys { byFrame[key] = [] }
        for component in components {
            byFrame[Self.key(component.watch.framePath), default: []].append(component.watch.target.payload(action: "mark", text: ""))
        }
        for (key, specs) in byFrame {
            guard key.isEmpty || frames[key] != nil, let data = try? JSONSerialization.data(withJSONObject: specs) else { continue }
            webView.evaluateJavaScript("window.__bananaMark && window.__bananaMark(\(String(decoding: data, as: UTF8.self)))",
                                       in: key.isEmpty ? nil : frames[key], in: .page)
        }
    }

    /// While picking, the page gets no clicks: each one names the component under
    /// the pointer, which a box follows. The box sits outside the page's body.
    static let pickScript = "(function(){\n" + BrowserAutomation.domHelpers + "\n" + #"""
    if (window.__bananaPick) return;
    var picking = false;
    var box = null;
    function component(event) {
      var el = event.target;
      if (!el || !el.closest) return null;
      var svg = el.closest('svg');
      if (svg && svg.parentElement) el = svg.parentElement;
      el = el.closest('a, button, input, textarea, select, label, [role=button]') || el;
      return el === document.body || el === document.documentElement ? null : el;
    }
    function only(selector, el) {
      try {
        var found = document.querySelectorAll(selector);
        return found.length === 1 && found[0] === el;
      } catch (e) { return false; }
    }
    function selectorsFor(el) {
      var found = [];
      ['data-testid', 'data-test'].forEach(function (name) {
        var value = el.getAttribute(name);
        if (value && only('[' + name + '=' + JSON.stringify(value) + ']', el)) found.push('[' + name + '=' + JSON.stringify(value) + ']');
      });
      if (el.id && only('#' + CSS.escape(el.id), el)) found.push('#' + CSS.escape(el.id));
      // The whole path from the top or the nearest unique id, so one of many
      // alike rows or cards is told apart from the others.
      var parts = [];
      for (var node = el; node; node = node.parentElement) {
        if (node !== el && node.id && only('#' + CSS.escape(node.id), node)) { parts.unshift('#' + CSS.escape(node.id)); break; }
        var index = 1;
        for (var other = node.previousElementSibling; other; other = other.previousElementSibling) if (other.tagName === node.tagName) index++;
        parts.unshift(node === document.documentElement ? ':root' : CSS.escape(node.localName) + ':nth-of-type(' + index + ')');
      }
      var path = parts.join(' > ');
      if (only(path, el)) found.push(path);
      return found;
    }
    function show(el) {
      if (!picking || !el) { if (box) box.remove(); box = null; return; }
      if (!box) {
        box = document.createElement('div');
        box.style.cssText = 'position:fixed;pointer-events:none;z-index:2147483647;border:2px dashed #0a84ff;background:rgba(10,132,255,0.12);box-sizing:border-box;margin:0;padding:0';
        document.documentElement.appendChild(box);
      }
      var rect = el.getBoundingClientRect();
      box.style.left = rect.left + 'px'; box.style.top = rect.top + 'px';
      box.style.width = rect.width + 'px'; box.style.height = rect.height + 'px';
    }
    window.__bananaPick = function (on) { picking = !!on; if (!picking) show(null); };
    ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click', 'dblclick', 'auxclick'].forEach(function (type) {
      window.addEventListener(type, function (event) {
        if (!picking || !event.isTrusted) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        if (type !== 'click') return;
        var el = component(event);
        if (!el) return;
        try {
          webkit.messageHandlers.bananaShell.postMessage({
            kind: 'pick', selectors: selectorsFor(el), name: accessibleName(el), sensitive: sensitive(el), framePath: framePath()
          });
        } catch (e) {}
      }, true);
    });
    window.addEventListener('mousemove', function (event) { if (picking) show(component(event)); }, true);
    window.addEventListener('scroll', function () { show(null); }, true);
    document.addEventListener('mouseleave', function () { show(null); });
    """# + "\n})();\n"

    /// The page's message handler is kept by WebKit; this keeps it from keeping the monitor.
    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        weak var monitor: BrowserMonitor?
        init(_ monitor: BrowserMonitor) { self.monitor = monitor }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            monitor?.receive(message)
        }
    }
}

extension BrowserMonitor: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        let main = navigationAction.targetFrame?.isMainFrame == true
        decisionHandler(main && !["http", "https", "about"].contains(scheme) ? .cancel : .allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // An error page would read as every component disappearing.
        if navigationResponse.isForMainFrame, let status = (navigationResponse.response as? HTTPURLResponse)?.statusCode, status >= 400 {
            finishLoad("The site answered \(status).")
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { frames.removeAll() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        rememberPage()
        sendPicking()
        markComponents()
        finishLoad(nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ failure: Error) {
        // Replaced by a newer load, which reports for itself.
        if (failure as NSError).code == NSURLErrorCancelled { return }
        if !watching { error = failure.localizedDescription }
        finishLoad(failure.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if watching { finishLoad("The page stopped working.") } else { webView.reload() }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }
}

/// The open monitors. They keep running while other parts of the app are shown.
@MainActor
final class BrowserMonitorHost: ObservableObject {
    static let shared = BrowserMonitorHost()
    @Published private(set) var monitors: [BrowserMonitor] = []
    /// Shows a change to the user: the monitor and what changed.
    var onAlert: ((BrowserMonitor, String) -> Void)?
    /// Withdraws a closed or stopped monitor's alert.
    var onQuiet: ((BrowserMonitor) -> Void)?

    func add() -> BrowserMonitor {
        let monitor = BrowserMonitor()
        monitor.onAlert = { [weak self] in self?.onAlert?($0, $1) }
        monitors.append(monitor)
        return monitor
    }

    func stop(_ monitor: BrowserMonitor) {
        monitor.stop()
        onQuiet?(monitor)
    }

    func close(_ monitor: BrowserMonitor) {
        monitor.close()
        monitors.removeAll { $0 === monitor }
        onQuiet?(monitor)
    }
}
