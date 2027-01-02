// Link with SwiftTerm.o and Sources/TerminalComposition.swift.
import AppKit
import SwiftTerm

private final class SelectionWindow: NSWindow, TerminalSelectionWindow {
    var selected: [ComposingProcessTerminalView] = []
    override var canBecomeKey: Bool { true }
    func selectionPeers(of terminal: ComposingProcessTerminalView) -> [ComposingProcessTerminalView] {
        selected.contains { $0 === terminal } ? selected.filter { $0 !== terminal } : []
    }
    func terminalClicked(_ terminal: ComposingProcessTerminalView) {}
    func clearTerminalSelection() { selected = [] }
}

@main
struct TerminalSelectionChecks {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("selection-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let window = SelectionWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        let files = (0..<3).map { folder.appendingPathComponent("\($0)") }
        let terminals = files.enumerated().map { index, file in
            let view = ComposingProcessTerminalView(frame: NSRect(x: index * 300, y: 0, width: 300, height: 200))
            window.contentView!.addSubview(view)
            view.startProcess(executable: "/bin/sh", args: ["-c", "stty raw -echo; exec cat > '\(file.path)'"])
            return view
        }
        func pause(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
        /// Waits up to five seconds for a condition; a slow machine only makes the check slower.
        func wait(_ message: @autoclosure () -> String, until condition: () -> Bool) {
            let deadline = Date(timeIntervalSinceNow: 5)
            while !condition() {
                precondition(Date() < deadline, message())
                pause(0.02)
            }
        }
        func contents() -> [String] { files.map { (try? String(contentsOf: $0, encoding: .utf8)) ?? "" } }
        wait("The shells did not start") { contents() == ["", "", ""] && terminals.allSatisfy { $0.process.running } }
        // The first two are selected; the third is not.
        window.selected = Array(terminals.prefix(2))
        let none = NSRange(location: NSNotFound, length: 0)

        terminals[0].insertText("한a", replacementRange: none)
        wait("Typing must reach every selected terminal: \(contents())") { contents() == ["한a", "한a", ""] }

        // Keys go through the window, as real ones do.
        func press(_ terminal: ComposingProcessTerminalView, _ characters: String, plain: String? = nil, code: UInt16, _ flags: NSEvent.ModifierFlags = [], held: Bool = false) {
            window.makeFirstResponder(terminal)
            window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                              context: nil, characters: characters, charactersIgnoringModifiers: plain ?? characters, isARepeat: held, keyCode: code)!)
        }
        var expected = "한a"
        /// Keys and pastes arrive in order, so once the typed-in terminal shows the result, the others have it too.
        func check(_ added: String, _ what: String) {
            expected += added
            wait("\(what) must reach every selected terminal once: \(contents())") { contents() == [expected, expected, ""] }
        }
        press(terminals[1], "b", code: 11); check("b", "A letter")
        press(terminals[1], "\r", code: 36); check("\r", "Return")
        press(terminals[0], "\u{7f}", code: 51); check("\u{7f}", "Delete")
        press(terminals[0], "\t", code: 48); check("\t", "Tab")
        press(terminals[0], "\u{3}", plain: "c", code: 8, .control); check("\u{3}", "Control-C")
        press(terminals[0], "\u{f700}", code: 126, [.function, .numericPad]); check("\u{1b}[A", "Up")

        // Composition shows only where it is typed; the finished syllable goes to all.
        terminals[0].setMarkedText("ㅎ", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        pause(0.2); check("", "Composition")
        terminals[0].insertText("하", replacementRange: none)
        check("하", "Composed text")

        // Paste reads the real clipboard, so put back everything that was on it.
        let board = NSPasteboard.general
        let saved = (board.pasteboardItems ?? []).map { item -> NSPasteboardItem in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        board.clearContents()
        board.setString("pasted", forType: .string)
        terminals[0].paste(window)

        // tmux reports a copy of nothing after a slightly moved click; an image must survive it.
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        board.clearContents()
        board.setData(image.tiffRepresentation!, forType: .tiff)
        let canPasteImage = ComposingProcessTerminalView.canPaste(from: board)
        terminals[2].feed(text: "\u{1b}]52;;\u{7}")
        // Nothing observable follows an empty copy, so give it time to arrive.
        pause(0.5)
        let imageKept = board.data(forType: .tiff) != nil
        terminals[2].feed(text: "\u{1b}]52;;Y29waWVk\u{7}")
        wait("Copying text from a program still works: \(board.string(forType: .string) ?? "nil")") { board.string(forType: .string) == "copied" }
        let copied = board.string(forType: .string)
        board.clearContents()
        if !saved.isEmpty { board.writeObjects(saved) }
        check("pasted", "Pasting")
        precondition(canPasteImage, "An image alone can be pasted")
        precondition(imageKept, "Copying nothing must not erase the clipboard")
        precondition(copied == "copied", "Copying text from a program still works: \(copied ?? "nil")")

        // A reply to a program's query belongs to that terminal only.
        terminals[0].feed(text: "\u{1b}[6n")
        wait("The terminal did not answer the query: \(contents())") { contents()[0].hasSuffix("R") }
        pause(0.2)
        precondition(contents()[0].hasSuffix("R") && contents()[1] == expected, "Replies must not spread: \(contents())")

        terminals[2].insertText("x", replacementRange: none)
        wait("Typing outside the selection stays there: \(contents())") { contents()[2] == "x" }
        precondition(contents()[1] == expected, "Typing outside the selection stays there: \(contents())")

        // Escape ends the selection without reaching any program, even when held.
        let before = contents()
        press(terminals[0], "\u{1b}", code: 53)
        precondition(window.selected.isEmpty, "Escape must end the selection")
        press(terminals[0], "\u{1b}", code: 53, held: true)
        precondition(contents() == before, "The Escape that ends the selection must not be typed: \(contents())")
        press(terminals[0], "\u{1b}", code: 53)
        wait("The next Escape goes to its own terminal: \(contents())") { contents() == [before[0] + "\u{1b}", before[1], before[2]] }

        // Return sends what was typed or pasted; an empty one, a new line and an unfinished composition do not.
        var sent = 0
        let typing = terminals[2]
        typing.sentMessage = { sent += 1 }
        func sends(_ count: Int, _ what: String) { precondition(sent == count, "\(what): \(sent) instead of \(count)") }
        press(typing, "\r", code: 36); sends(1, "The x typed before")
        press(typing, "\r", code: 36); sends(1, "Return alone")
        typing.insertText("한글", replacementRange: none); sends(1, "Typing alone")
        press(typing, "\r", code: 36, .shift); sends(1, "Shift-Return")
        press(typing, "\r", code: 36, .option); sends(1, "Option-Return")
        press(typing, "\r", code: 36); sends(2, "Return after lines")
        typing.insertText("\\", replacementRange: none)
        press(typing, "\r", code: 36); sends(2, "Return after a backslash")
        typing.insertText("done", replacementRange: none)
        press(typing, "\r", code: 76, .numericPad); sends(3, "Keypad Enter")
        typing.insertText("dropped", replacementRange: none)
        press(typing, "\u{3}", plain: "c", code: 8, .control)
        press(typing, "\r", code: 36); sends(3, "Return after Control-C")
        terminals.forEach { $0.terminate() }
        print("Terminal selection checks passed: text, keys and paste reach the selection; Escape ends it; replies and other terminals stay apart.")
    }
}
