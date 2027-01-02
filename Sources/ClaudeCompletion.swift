import AppKit

struct ClaudeCompletion {
    enum Source: String, Decodable {
        case claude, grok, codex, test
        var name: String {
            switch self {
            case .claude: return "Claude"
            case .grok: return "Grok"
            case .codex: return "Codex"
            case .test: return "bananaShell Test"
            }
        }
        var status: String { self == .test ? "Test complete" : "Response complete" }
        var announcement: String { name + " · " + status }
        /// The program logo in ProgramLogos.
        var logo: String? {
            switch self {
            case .claude: return "claude"
            case .grok: return "grok"
            case .codex: return "openai"
            case .test: return nil
            }
        }
    }
    let source: Source?
    var sender: Source { source ?? .claude }
    let pane: UUID
    let timestamp: TimeInterval
    /// Plain-text preview of the agent's final reply, already trimmed by the hook.
    let summary: String?
    /// Background work is still running: count the reply without showing an alert.
    let quiet: Bool

    /// What a hook writes: Claude and Codex name their terminal; Grok names its
    /// session, which `resolve` maps to a terminal.
    private struct Record: Decodable {
        let source: Source?
        let pane: UUID?
        let session: String?
        let timestamp: TimeInterval
        let summary: String?
        let quiet: Bool?
    }

    static func drain(_ directory: URL, now: Date = Date(),
                      resolve: (_ source: Source, _ session: String) -> UUID? = { _, _ in nil }) -> [ClaudeCompletion] {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            defer { try? manager.removeItem(at: file) }
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 4096,
                  let data = try? Data(contentsOf: file),
                  let record = try? JSONDecoder().decode(Record.self, from: data),
                  (0...60).contains(now.timeIntervalSince1970 - record.timestamp),
                  let pane = record.pane ?? record.session.flatMap({ resolve(record.source ?? .claude, $0) })
            else { return nil }
            return ClaudeCompletion(source: record.source, pane: pane, timestamp: record.timestamp, summary: record.summary,
                                    quiet: record.quiet ?? false)
        }.sorted { $0.timestamp < $1.timestamp }
    }
}

/// Which terminals' Claude is working on a reply, rather than waiting for the user.
/// Claude keeps a file for each open session with its state and tmux session. One moved
/// to Claude's background service has a file of its own, and its terminal's names the job.
enum ClaudeActivity {
    private struct Session: Decodable {
        let pid: pid_t
        let status: String?
        let tmux: String?
        let jobId: String?
        let parkedJobId: String?
    }

    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], custom.hasPrefix("/") {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
    }

    static func working(claudeHome: URL = home) -> Set<UUID> {
        let folder = claudeHome.appendingPathComponent("sessions", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let sessions = files.filter { $0.pathExtension == "json" }.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        }.filter { $0.pid > 0 && kill($0.pid, 0) == 0 } // A process that ended can leave its file behind.
        let busy = sessions.filter { $0.status == "busy" }
        let jobs = Set(busy.compactMap(\.jobId))
        return Set(sessions.filter { $0.status == "busy" || $0.parkedJobId.map(jobs.contains) == true }.compactMap { session in
            guard let tmux = session.tmux, tmux.hasPrefix("banana-") else { return nil }
            return UUID(uuidString: String(tmux.dropFirst("banana-".count).prefix { $0 != ":" }))
        })
    }
}

/// Grok Build reports finished replies through a hook file in its own folder.
/// Its hooks may run in a background service that every terminal shares, so
/// the event names the session, and Grok's list of open sessions names the
/// process that shows it.
enum GrokCompletions {
    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["GROK_HOME"], custom.hasPrefix("/") {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".grok", isDirectory: true)
    }

    /// Install the hook when Grok is installed, pointing at the stable link to
    /// the running app's scripts. The file is rewritten only when it differs.
    /// The hook does nothing for a session bananaShell cannot find in one of
    /// its terminals.
    static func install(scripts: URL, completions: URL, profile: String, grokHome: URL = home) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: grokHome.path, isDirectory: &isDirectory), isDirectory.boolValue,
              let data = try? hookFile(scripts: scripts, completions: completions) else { return }
        let hooks = grokHome.appendingPathComponent("hooks", isDirectory: true)
        let file = hooks.appendingPathComponent("bananashell" + profile + ".json")
        guard (try? Data(contentsOf: file)) != data else { return }
        try? FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    static func hookFile(scripts: URL, completions: URL) throws -> Data {
        let command = ["/bin/sh", scripts.appendingPathComponent("agent-completed.sh").path, "grok", completions.path]
            .map(shellQuoted).joined(separator: " ")
        let hook: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": command, "timeout": 5]]]]]]
        return try JSONSerialization.data(withJSONObject: hook, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    static func shellQuoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The terminal whose processes include the one showing this Grok session.
    static func pane(session: String, panes: [UUID: pid_t], grokHome: URL = home) -> UUID? {
        guard let data = try? Data(contentsOf: grokHome.appendingPathComponent("active_sessions.json")),
              let sessions = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
              let entry = sessions.first(where: { $0["session_id"] as? String == session }),
              let number = entry["pid"] as? NSNumber else { return nil }
        let owners = Dictionary(panes.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        var pid = pid_t(truncatingIfNeeded: number.int64Value)
        for _ in 0..<32 where pid > 1 {
            if let pane = owners[pid] { return pane }
            var info = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
            pid = pid_t(bitPattern: info.pbsi_ppid)
        }
        return nil
    }
}

/// The small label row of a notch card: who is speaking and what happened.
struct IslandHeader {
    let name: String
    let status: String
    /// Short label for the right notch ear badge on single-alert cards.
    let badge: String
    let icon: String
    var announcement: String { name + " · " + status }
    init(name: String, status: String, badge: String = "Done", icon: String = "bell.fill") {
        self.name = name; self.status = status; self.badge = badge; self.icon = icon
    }
    init(_ source: ClaudeCompletion.Source) {
        self.init(name: source.name, status: source.status, badge: source == .test ? "Test" : "Done")
    }
}

/// Where a completion came from, shown on its card: the program's logo, the
/// terminal's project folder, group (also its accent color) and git branch.
struct CompletionOrigin {
    /// A template image, drawn in `logoTint`.
    var logo: NSImage? = nil
    var logoTint: NSColor? = nil
    /// The project folder, when the title does not already name it.
    var project: String? = nil
    var group: String? = nil
    var branch: String? = nil
    var accent: NSColor? = nil
    /// Project folder only when it adds information beyond the group name.
    var distinctProject: String? {
        guard let project, !project.isEmpty else { return nil }
        if let group, group.caseInsensitiveCompare(project) == .orderedSame { return nil }
        return project
    }
    var hasMeta: Bool {
        !(group?.isEmpty ?? true) || distinctProject != nil || !(branch?.isEmpty ?? true)
    }
    var meta: String? {
        let parts = [group, distinctProject, branch].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Claude's brand color, for its logo.
    static let claudeTint = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)

    /// One color per group, by its position in the window.
    static let groupAccents: [NSColor] = [.systemBlue, .systemPurple, .systemPink, .systemTeal,
                                          .systemGreen, .systemYellow, .systemIndigo, .systemRed]

    /// The checked-out branch (or short commit) of the repository containing `directory`.
    static func branch(in directory: String) -> String? {
        let fm = FileManager.default
        var folder = URL(fileURLWithPath: directory)
        for _ in 0..<32 {
            let dotGit = folder.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                var gitDir = dotGit
                if !isDirectory.boolValue {
                    // Worktrees and submodules: ".git" is a file naming the real folder.
                    guard let text = try? String(contentsOf: dotGit, encoding: .utf8),
                          let line = text.split(separator: "\n").first, line.hasPrefix("gitdir: ") else { return nil }
                    let path = String(line.dropFirst(8))
                    gitDir = path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path)
                }
                guard let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
                if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst(16)) }
                return head.count >= 7 ? String(head.prefix(7)) : nil
            }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path { return nil }
            folder = parent
        }
        return nil
    }
}
