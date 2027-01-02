// swiftc -parse-as-library Sources/FinishedTerminals.swift Sources/ClaudeCompletion.swift Sources/BananaTypography.swift Tests/FinishedTerminalsChecks.swift -o /tmp/banana-finished-checks
import Foundation

@main enum FinishedTerminalsChecks {
    static func main() throws {
        let a = UUID(), b = UUID(), open: Set = [a, b]
        func event(_ pane: UUID, _ time: TimeInterval, _ summary: String? = nil, source: ClaudeCompletion.Source = .claude, quiet: Bool = false) -> ClaudeCompletion {
            ClaudeCompletion(source: source, pane: pane, timestamp: time, summary: summary, quiet: quiet)
        }
        var finished = FinishedTerminals()
        finished.finish(event(a, 10, source: .test), seen: false)
        precondition(finished.all.isEmpty, "test alerts are not finished work")
        finished.finish(event(a, 5, quiet: true), seen: false)
        precondition(finished.all.map(\.background) == [true], "a reply counts while a server still runs")

        finished.finish(event(a, 10, "first"), seen: false)
        finished.finish(event(b, 20, source: .codex), seen: true)
        finished.finish(event(a, 30, "second"), seen: false)
        precondition(finished.all.map(\.id) == [a, b] && finished.all[0].summary == "second" && finished.all[0].background == nil, "one entry each, newest first")

        // The status from just before the reply may still say working.
        finished.update(open: open, working: [a])
        precondition(finished.all.count == 2)
        finished.update(open: open, working: [])
        precondition(finished.all.count == 2)

        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        finished.save(to: file)
        precondition(FinishedTerminals.load(from: file) == finished)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        precondition(mode == 0o600, "only the user can read replies")
        precondition(FinishedTerminals.load(from: file.appendingPathExtension("missing")).all.isEmpty)

        finished.see(a)
        precondition(finished.all[0].seen)
        finished.update(open: open, working: [a])
        precondition(finished.all.map(\.id) == [b], "working again leaves the list")
        finished.finish(event(a, 40), seen: false)
        finished.update(open: [a], working: [])
        precondition(finished.all.map(\.id) == [a], "a closed terminal leaves the list")
        finished.remove([a])
        precondition(finished.all.isEmpty)
        print("Finished terminals: order, new work, closing, removal and saving checks passed.")
    }
}
