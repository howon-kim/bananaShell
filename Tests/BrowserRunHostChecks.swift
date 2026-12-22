// Compile with Sources/BrowserAutomation.swift.
// Stops a local browser run the way deleting an automation does. Shows no window.
import AppKit
import Foundation
import Network
import WebKit

@main enum BrowserRunHostChecks {
    @MainActor static func run() async {
        let listener: NWListener
        do { listener = try serve() }
        catch { preconditionFailure("server: \(error)") }
        var port: UInt16 = 0
        for _ in 0..<50 {
            if let value = listener.port?.rawValue, value != 0 { port = value; break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        precondition(port != 0, "server port")

        let home = FileManager.default.homeDirectoryForCurrentUser
        let id = UUID()
        let label = "local.bananaShell.job." + id.uuidString
        let tapeURL = BrowserAutomation.tapeURL(home: home, label: label)
        let runURL = BrowserAutomation.runRequestURL(home: home, label: label)
        let logURL = home.appendingPathComponent("Library/Logs/bananaShell").appendingPathComponent(label + ".log")
        defer {
            try? FileManager.default.removeItem(at: tapeURL)
            try? FileManager.default.removeItem(at: runURL)
            try? FileManager.default.removeItem(at: logURL)
            listener.cancel()
        }

        do {
            try FileManager.default.createDirectory(at: tapeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try BrowserTape(startURL: URL(string: "http://127.0.0.1:\(port)/")!).encoded().write(to: tapeURL)
            try Data().write(to: runURL)
        } catch { preconditionFailure("files: \(error)") }

        BrowserRunHost.shared.poll()
        guard let view = BrowserRunHost.shared.webView(for: label) else { preconditionFailure("web view") }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        view.frame = window.contentView?.bounds ?? .zero

        for _ in 0..<50 {
            if view.url != nil && !view.isLoading { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        precondition(view.url != nil, "loaded")

        BrowserRunHost.shared.stop(label, removeStore: id)
        try? FileManager.default.removeItem(at: runURL)
        precondition(BrowserRunHost.shared.webView(for: label) == nil, "detached")

        for _ in 0..<40 {
            if !BrowserRunHost.shared.isStopping(label) { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        precondition(!BrowserRunHost.shared.isStopping(label), "still stopping")
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        window.contentView?.subviews.forEach { $0.removeFromSuperview() }

        let idle = UUID()
        let idleLabel = "local.bananaShell.job." + idle.uuidString
        BrowserRunHost.shared.stop(idleLabel, removeStore: idle)
        try? await Task.sleep(nanoseconds: 300_000_000)
        precondition(!BrowserRunHost.shared.isStopping(idleLabel), "idle stop")
    }

    static func serve() throws -> NWListener {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { _, _, _, _ in
                let text = "<html><body><h1>ok</h1></body></html>"
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data((head + text).utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .main)
        return listener
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in await run(); exit(0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { fatalError("timed out") }
        app.run()
    }
}
