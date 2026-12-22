// Compile with Sources/BrowserAutomation.swift Sources/BrowserMonitor.swift.
// Watches a page from a local server that changes on every third load. Shows no window.
import AppKit
import Network
import WebKit

@main enum BrowserMonitorChecks {
    nonisolated(unsafe) static var loads = 0
    nonisolated(unsafe) static var spaLoads = 0
    nonisolated(unsafe) static var lateLoads = 0

    static func body() -> String {
        let count = loads
        let price = count >= 3 ? 200 : 100
        return """
        <title>Shop</title><body style="margin:0"><script>window.clicks = 0</script>
        <div class="card" style="height:50px"><b data-testid="price">Price \(price)</b></div>
        <div class="card" style="height:50px"><b data-testid="price">Other 5</b></div>
        <a id="link" href="/elsewhere" onclick="clicks++" style="display:block;height:50px">Sold out</a>
        \(count >= 5 ? "" : "<p id=\"gone\" style=\"margin:0;height:50px\">Here</p>")
        """
    }

    /// A first screen whose search button changes the address without a new load.
    /// Reloading /results must keep the result, the way a history-state search does.
    static func spaBody() -> String {
        """
        <title>Search</title><body style="margin:0">
        <div id="home"><button id="go" style="display:block;height:50px" onclick="history.pushState({search:1}, '', '/results'); show()">Search</button></div>
        <div id="results"><b data-testid="fare" style="display:block;height:50px">Fare 100</b></div>
        <script>
        function show() {
          var on = location.pathname === "/results" && history.state && history.state.search;
          document.getElementById("home").style.display = on ? "none" : "block";
          document.getElementById("results").style.display = on ? "block" : "none";
        }
        show();
        </script>
        """
    }

    /// The watched node appears after load, the way a hydrated page redraws itself.
    static func lateBody() -> String {
        """
        <title>Late</title><body style="margin:0">
        <div id="root"></div>
        <script>
        setTimeout(function () {
          document.getElementById('root').innerHTML = '<b id="price" style="display:block;height:50px">Price \(lateLoads)</b>';
        }, 400);
        </script>
        """
    }

    static func serve() throws -> NWListener {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                var status = "200 OK", text = ""
                if request.hasPrefix("GET /shop ") {
                    loads += 1
                    // One failed load, which must not count as the components disappearing.
                    if loads == 4 { status = "503 Unavailable"; text = "down" } else { text = body() }
                } else if request.hasPrefix("GET /spa ") || request.hasPrefix("GET /results ") {
                    spaLoads += 1
                    text = spaBody()
                } else if request.hasPrefix("GET /late ") {
                    lateLoads += 1
                    text = lateBody()
                } else { status = "404 Not Found" }
                let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data((head + text).utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .main)
        return listener
    }

    @MainActor static func until(_ what: String, _ limit: TimeInterval = 15, _ done: () async -> Bool) async {
        let deadline = Date().addingTimeInterval(limit)
        while !(await done()) {
            precondition(Date() < deadline, "timed out: " + what)
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    @MainActor static func run() async throws {
        let listener = try serve()
        await until("server") { listener.port.map { $0.rawValue != 0 } ?? false }
        let monitor = BrowserMonitor(store: .nonPersistent())
        monitor.interval = 0.2...0.6
        var alerts: [String] = []
        monitor.onAlert = { alerts.append($1) }
        precondition(!monitor.canStart, "nothing to watch yet")
        monitor.address = "http://127.0.0.1:\(listener.port!.rawValue)/shop"
        monitor.go()
        await until("page") { monitor.pageURL != nil && monitor.title == "Shop" }

        // One switch, then any number of clicks. The link is picked, not followed.
        monitor.selecting = true
        for (index, y) in [10.0, 60, 110, 160].enumerated() {
            click(monitor, y)
            await until("pick \(index)") { monitor.components.count == index + 1 }
        }
        precondition(monitor.components.map(\.label) == ["Price 100", "Other 5", "Sold out", "Here"], "\(monitor.components.map(\.label))")
        precondition(Set(monitor.components.map { $0.watch.selectors.first! }).count == 4, "alike cards share a selector")
        let clicks = try await monitor.webView.evaluateJavaScript("clicks") as? Int
        precondition(clicks == 0 && loads == 1, "the page got the click")
        // Clicking a chosen one again takes it out.
        click(monitor, 110)
        await until("unpick") { monitor.components.count == 3 }
        precondition(!monitor.components.contains { $0.label == "Sold out" }, "wrong one removed")

        monitor.start()
        precondition(monitor.watching && !monitor.selecting, "started")
        let view = monitor.webView
        await until("changes", 40) { alerts.count >= 2 }
        precondition(alerts == ["Price 100 → Price 200", "Here disappeared."], "\(alerts)")
        precondition(monitor.webView === view && monitor.watching, "same page keeps going")
        precondition(monitor.events.contains { $0.text.contains("503") }, "\(monitor.events.map(\.text))")
        precondition(monitor.components.map(\.changes) == [1, 0, 1], "\(monitor.components.map(\.changes))")
        monitor.stop()
        let stopped = loads
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        precondition(!monitor.watching && loads == stopped, "kept loading after Stop")
        precondition(monitor.canStart, "can start again")
        monitor.close()

        // Search that only changes the address must still be the page Start reloads.
        let spa = BrowserMonitor(store: .nonPersistent())
        spa.interval = 0.2...0.4
        var spaAlerts: [String] = []
        spa.onAlert = { spaAlerts.append($1) }
        spa.address = "http://127.0.0.1:\(listener.port!.rawValue)/spa"
        spa.go()
        await until("spa") { spa.pageURL?.path == "/spa" && spa.title == "Search" }
        _ = try await spa.webView.evaluateJavaScript("document.getElementById('go').click()")
        await until("results") { spa.pageURL?.path == "/results" && spa.address.hasSuffix("/results") }
        spa.selecting = true
        click(spa, 10)
        await until("fare") { spa.components.map(\.label) == ["Fare 100"] }
        spa.start()
        await until("spa refresh", 10) { spa.checks >= 2 }
        let path = try await spa.webView.evaluateJavaScript("location.pathname") as? String
        let fare = try await spa.webView.evaluateJavaScript("document.getElementById('results').style.display") as? String
        precondition(path == "/results" && fare == "block", "reloaded \(path ?? "nothing") fare \(fare ?? "nothing")")
        precondition(spa.watching && spaAlerts.isEmpty, "\(spaAlerts)")
        precondition(spaLoads >= 3, "results were not reloaded")
        spa.close()

        // A reload that draws the watched node after the document finishes must still outline it.
        let late = BrowserMonitor(store: .nonPersistent())
        late.interval = 0.3...0.5
        late.address = "http://127.0.0.1:\(listener.port!.rawValue)/late"
        late.go()
        await until("late page") { late.pageURL != nil && late.title == "Late" }
        await until("late node") {
            (try? await late.webView.evaluateJavaScript("!!document.getElementById('price')")) as? Bool == true
        }
        late.selecting = true
        click(late, 10)
        await until("late pick") { late.components.map(\.label) == ["Price 1"] }
        late.start()
        await until("late refresh", 10) { late.checks >= 1 }
        await until("late outline", 5) {
            let outline = (try? await late.webView.evaluateJavaScript(
                "document.getElementById('price') && document.getElementById('price').style.outline")) as? String
            return outline?.contains("solid") == true
        }
        late.close()
    }

    @MainActor static func click(_ monitor: BrowserMonitor, _ y: CGFloat) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: monitor.webView.convert(NSPoint(x: 20, y: y), to: nil), modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                                           eventNumber: 0, clickCount: 1, pressure: 1)!
            if type == .leftMouseDown { monitor.webView.mouseDown(with: event) } else { monitor.webView.mouseUp(with: event) }
        }
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do { try await run(); exit(0) } catch { fatalError("\(error)") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 70) { fatalError("timed out") }
        app.run()
    }
}
