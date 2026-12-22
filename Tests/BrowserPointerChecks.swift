// Compile with Sources/BrowserAutomation.swift. Clicks in a local page that is never shown.
import AppKit
import WebKit

@main enum BrowserPointerChecks {
    static let page = """
    <body style="margin:0;height:3000px"><style>#item{display:none} #menu:hover #item{display:block}</style>
    <button id="plain" style="position:absolute;left:300px;top:100px;width:200px;height:40px">Plain</button>
    <div id="menu" style="position:absolute;left:100px;top:300px;width:150px">Menu<button id="item" style="width:150px;height:30px">Item</button></div>
    <button id="far" style="position:absolute;left:300px;top:2500px">Far</button>
    <button id="covered" style="position:absolute;left:600px;top:300px;width:100px;height:40px">Covered</button>
    <div style="position:absolute;left:580px;top:280px;width:200px;height:100px;background:#ccc"></div>
    <select id="select" style="position:absolute;left:600px;top:100px"><option>One</option></select>
    <script>window.log = []; ['mousemove', 'mousedown', 'mouseup', 'click'].forEach(function (type) {
      document.addEventListener(type, function (e) { log.push([type, e.target.id, e.isTrusted, e.clientX, e.clientY]); }, true); });</script>
    """

    @MainActor static func run() async {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: BrowserAutomation.replayScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 640), configuration: configuration)
        view.loadHTMLString(page, baseURL: nil)
        while (try? await view.evaluateJavaScript("!!(window.log && window.__bananaReplay)")) as? Bool != true {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let pointer = BrowserPointer(webView: view)
        func target(_ id: String) -> ElementTarget {
            var snapshot = ElementSnapshot()
            snapshot.tag = "button"
            snapshot.id = id
            snapshot.idUnique = true
            return ElementTarget.ranked(from: snapshot)
        }
        func log() async -> [[Any]] {
            try? await Task.sleep(nanoseconds: 100_000_000)
            return (try? await view.evaluateJavaScript("log.splice(0)")) as? [[Any]] ?? []
        }
        func events(_ log: [[Any]], _ type: String) -> [[Any]] { log.filter { $0[0] as? String == type } }

        var points: Set<String> = []
        for id in ["plain", "plain", "plain", "item", "far"] {
            let result = await pointer.click(target(id))
            precondition(result == .clicked, "\(id): \(result)")
            let log = await log()
            for type in ["mousedown", "mouseup", "click"] {
                let found = events(log, type)
                precondition(found.count == 1 && found[0][1] as? String == id && found[0][2] as? Bool == true, "\(id) \(type): \(found)")
            }
            precondition(events(log, "mousemove").count >= 3, "\(id) moves: \(log)")
            if id == "plain" { points.insert("\(events(log, "click")[0][3]),\(events(log, "click")[0][4])") }
        }
        precondition(points.count > 1, "same point every time: \(points)")

        let covered = await pointer.click(target("covered"), reachWait: 1)
        precondition(covered == .unreachable, "covered: \(covered)")
        let select = await pointer.click(target("select"))
        precondition(select == .unreachable, "select: \(select)")
        let missing = await pointer.click(target("nowhere"), wait: 1)
        precondition(missing == .missing, "missing: \(missing)")
        let quiet = await log()
        precondition(events(quiet, "click").isEmpty, "stray click: \(quiet)")

        // A page shown in a window that is not key still gets the click, and the keyboard stays put.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 700), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let field = NSTextView(frame: NSRect(x: 0, y: 650, width: 100, height: 40))
        window.contentView?.addSubview(field)
        window.contentView?.addSubview(view)
        window.makeFirstResponder(field)
        let shown = await pointer.click(target("plain"))
        let last = await log()
        precondition(shown == .clicked && events(last, "click").count == 1, "shown: \(shown) \(last)")
        precondition(view.window === window && window.firstResponder === field, "took the keyboard")
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in await run(); exit(0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 50) { fatalError("timed out") }
        app.run()
    }
}
