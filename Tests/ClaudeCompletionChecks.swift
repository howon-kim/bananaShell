// swiftc -parse-as-library Sources/ClaudeCompletion.swift Tests/ClaudeCompletionChecks.swift -o /tmp/banana-completion-checks
import Foundation

@main enum ClaudeCompletionChecks {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID(), now = Date(timeIntervalSince1970: 1000)
        func write(_ name: String, _ text: String) throws {
            try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try write("valid.json", "{\"pane\":\"\(id)\",\"timestamp\":999}")
        try write("stale.json", "{\"pane\":\"\(id)\",\"timestamp\":900}")
        try write("future.json", "{\"pane\":\"\(id)\",\"timestamp\":1001}")
        try write("invalid.json", "{invalid}")
        try write(".pending", "in progress")
        let events = ClaudeCompletion.drain(directory, now: now)
        precondition(events.count == 1 && events.first?.pane == id && events.first?.sender == .claude)
        try write("test.json", "{\"pane\":\"\(id)\",\"timestamp\":999,\"source\":\"test\"}")
        let test = ClaudeCompletion.drain(directory, now: now)[0]
        precondition(test.sender == .test && test.sender.name == "bananaShell Test")
        precondition(test.summary == nil && test.sender.logo == nil)
        try write("preview.json", "{\"pane\":\"\(id)\",\"timestamp\":999,\"summary\":\"완료\"}")
        precondition(ClaudeCompletion.drain(directory, now: now)[0].summary == "완료")
        try write("quiet.json", "{\"pane\":\"\(id)\",\"timestamp\":999,\"quiet\":true}")
        precondition(ClaudeCompletion.drain(directory, now: now)[0].quiet)

        // Grok names its session; the app maps it to a terminal, or drops it.
        try write("grok.json", "{\"session\":\"s-1\",\"timestamp\":999,\"source\":\"grok\"}")
        try write("lost.json", "{\"session\":\"s-2\",\"timestamp\":999,\"source\":\"grok\"}")
        let grok = ClaudeCompletion.drain(directory, now: now) { source, session in
            source == .grok && session == "s-1" ? id : nil
        }
        precondition(grok.count == 1 && grok[0].pane == id && grok[0].sender.name == "Grok" && grok[0].sender.logo == "grok")
        try write("codex.json", "{\"pane\":\"\(id)\",\"timestamp\":999,\"source\":\"codex\"}")
        precondition(ClaudeCompletion.drain(directory, now: now)[0].sender.announcement == "Codex · Response complete")

        // A session belongs to the terminal whose shell is its process or an ancestor.
        let grokHome = directory.appendingPathComponent("grok")
        try FileManager.default.createDirectory(at: grokHome, withIntermediateDirectories: true)
        try Data("[{\"session_id\":\"mine\",\"pid\":\(getpid())}]".utf8).write(to: grokHome.appendingPathComponent("active_sessions.json"))
        let shell = UUID(), other = UUID()
        precondition(GrokCompletions.pane(session: "mine", panes: [shell: getppid(), other: 999_999], grokHome: grokHome) == shell)
        precondition(GrokCompletions.pane(session: "mine", panes: [other: 999_999], grokHome: grokHome) == nil)
        precondition(GrokCompletions.pane(session: "gone", panes: [shell: getppid()], grokHome: grokHome) == nil)

        // The hook is installed only where Grok is, and quotes paths with spaces.
        let scripts = URL(fileURLWithPath: "/Users/x/Library/Application Support/bananaShell/PromptSupport")
        let completions = URL(fileURLWithPath: "/Users/x/Library/Application Support/bananaShell/TerminalSessions/completions")
        let hook = try JSONSerialization.jsonObject(with: GrokCompletions.hookFile(scripts: scripts, completions: completions)) as! [String: Any]
        let stop = (((hook["hooks"] as! [String: Any])["Stop"] as! [[String: Any]])[0]["hooks"] as! [[String: Any]])[0]
        precondition(stop["command"] as? String == "'/bin/sh' '/Users/x/Library/Application Support/bananaShell/PromptSupport/agent-completed.sh' 'grok' '/Users/x/Library/Application Support/bananaShell/TerminalSessions/completions'")
        precondition(GrokCompletions.shellQuoted("it's") == "'it'\\''s'")
        GrokCompletions.install(scripts: scripts, completions: completions, profile: "-x", grokHome: directory.appendingPathComponent("missing"))
        precondition(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("missing").path))
        GrokCompletions.install(scripts: scripts, completions: completions, profile: "-x", grokHome: grokHome)
        precondition(FileManager.default.fileExists(atPath: grokHome.appendingPathComponent("hooks/bananashell-x.json").path))
        precondition(ClaudeCompletion.drain(directory, now: now).isEmpty)
        precondition(FileManager.default.fileExists(atPath: directory.appendingPathComponent(".pending").path))

        // Case-insensitive duplicate project/group names are collapsed in origin metadata.
        let dupOrigin = CompletionOrigin(project: "bananaCal", group: "BananaCal", branch: "main")
        precondition(dupOrigin.distinctProject == nil && dupOrigin.hasMeta && dupOrigin.meta == "BananaCal · main")
        let diffOrigin = CompletionOrigin(project: "bananaShell", group: "Core", branch: "feat/island")
        precondition(diffOrigin.distinctProject == "bananaShell" && diffOrigin.meta == "Core · bananaShell · feat/island")
        precondition(!CompletionOrigin().hasMeta && CompletionOrigin().meta == nil)
        precondition(IslandHeader(.claude).badge == "Done" && IslandHeader.automation.badge == "Input")

        print("Completion checks passed: routing, Grok sessions, the Grok hook file, stale/future/malformed filtering, exactly-once consumption, atomic writes.")
    }
}
