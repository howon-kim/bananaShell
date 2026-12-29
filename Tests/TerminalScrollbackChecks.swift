// Link with SwiftTerm.o, Sources/TerminalComposition.swift and Sources/PersistentTerminal.swift.
// Runs its own tmux server on a private socket.
import AppKit
import SwiftTerm

/// The caret shows only in the key window, which a background check can't have.
private final class KeyWindow: NSWindow { override var isKeyWindow: Bool { true } }

@main
struct TerminalScrollbackChecks {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("banana-scrollback-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let server = try PersistentTerminal(directory: root, socketName: "banana-test-" + UUID().uuidString)
        let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        let terminal = ComposingProcessTerminalView(frame: window.contentView!.bounds)
        defer {
            terminal.terminate()
            _ = try? server.run(["kill-server"])
            let cleanup = Process()
            cleanup.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            cleanup.arguments = ["bootout", "gui/\(getuid())/" + server.serviceLabel]
            cleanup.standardOutput = FileHandle.nullDevice
            cleanup.standardError = FileHandle.nullDevice
            if (try? cleanup.run()) != nil { cleanup.waitUntilExit() }
            try? fm.removeItem(at: root)
        }
        struct Failure: Error, CustomStringConvertible { let description: String }
        func pump(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
        func wait(_ message: String, _ condition: () -> Bool) throws {
            let deadline = Date(timeIntervalSinceNow: 5)
            while !condition() {
                guard Date() < deadline else { throw Failure(description: message) }
                pump(0.05)
            }
        }

        // A program that shows enough lines to scroll and records what it is sent.
        let received = root.appendingPathComponent("received"), script = root.appendingPathComponent("program")
        try "#!/bin/sh\nstty raw -echo\ni=0; while [ $i -lt 200 ]; do printf 'line %s\\r\\n' $i; i=$((i+1)); done\nexec cat > '\(received.path)'\n"
            .write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let id = UUID()
        try server.create(id: id, slot: 0, shell: script.path, workingDirectory: root.path, columns: 80, rows: 20,
                          environment: ["PATH": "/usr/bin:/bin"])
        window.contentView!.addSubview(terminal)
        terminal.leaveScrollback = { server.leaveCopyMode(id) }
        terminal.contextActions = TerminalContextActions(wantsMouse: { false }, directory: { nil }, clearScrollback: {},
                                                         inCopyMode: { server.inCopyMode(id) })
        terminal.startProcess(executable: server.executable.path, args: server.attachment(id),
                              environment: Terminal.getEnvironmentVariables())
        window.makeFirstResponder(terminal)
        try wait("The program did not start") { fm.fileExists(atPath: received.path) }
        // The program hands over to `cat` only after its last line, so the screen is settled.
        func text() -> String { (try? String(contentsOf: received, encoding: .utf8)) ?? "" }
        func scrollBack() throws {
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 5, wheel2: 0, wheel3: 0)!
            for _ in 0..<3 { terminal.scrollWheel(with: NSEvent(cgEvent: wheel)!); pump(0.05) }
            try wait("The wheel did not open the scrollback") { server.inCopyMode(id) }
        }
        func press(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                              context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
        }

        try scrollBack()
        press("a", code: 0)
        try wait("Typing while scrolled back must reach the program, got \(text().debugDescription)") { text() == "a" }
        guard !server.inCopyMode(id) else { throw Failure(description: "Typing must return to the live screen") }

        try scrollBack()
        terminal.insertText("한", replacementRange: NSRange(location: NSNotFound, length: 0))
        try wait("Composed text must reach the program") { text() == "a한" }

        try scrollBack()
        press("\r", code: 36)
        try wait("Return must reach the program") { text() == "a한\r" }

        // A program's query is answered without moving the view the user scrolled to.
        try scrollBack()
        terminal.feed(text: "\u{1b}[6n")
        // Nothing observable follows the reply, so watch for a second that the view stays put.
        let replied = Date(timeIntervalSinceNow: 1)
        while Date() < replied, server.inCopyMode(id) { pump(0.05) }
        guard server.inCopyMode(id) else { throw Failure(description: "A reply to a query must not leave the scrollback") }

        // Escape only returns; the program never sees it.
        let before = text()
        let caret = terminal.subviews.first { String(describing: type(of: $0)) == "CaretView" }
        guard let caret, caret.isHidden else { throw Failure(description: "The caret must hide while scrolled back") }
        press("\u{1b}", code: 53)
        try wait("Escape must return to the live screen") { !server.inCopyMode(id) }
        // The program reads in order, so a marker typed afterwards arrives behind any stray Escape.
        press("z", code: 6)
        try wait("The marker did not reach the program") { text() == before + "z" }
        guard text() == before + "z" else { throw Failure(description: "Escape must not reach the program: \(text().debugDescription)") }
        try wait("The caret must come back after Escape") { !caret.isHidden }
        print("Terminal scrollback checks passed: typing returns to the live screen, Escape only returns, replies don't move the view.")
    }
}
