import Foundation

/// A terminal whose coding agent finished its work and waits for the user.
struct FinishedTerminal: Codable, Equatable, Identifiable {
    /// The terminal's persistent ID.
    let id: UUID
    let source: ClaudeCompletion.Source
    /// The start of the agent's last reply.
    let summary: String?
    let finished: Date
    /// The user has looked at the terminal since.
    var seen: Bool
    /// The agent was seen waiting after it finished. The status read just before
    /// may still say it works, so only work after this counts as new.
    var settled = false
    /// Something the agent started, such as a server or a monitor, was still running.
    /// Optional, so lists saved without it still load.
    var background: Bool? = nil
}

/// The last finished work of each terminal, for the Dashboard. A terminal leaves when
/// its agent works again, when it closes, or when the user removes it.
struct FinishedTerminals: Equatable {
    /// Newest first.
    private(set) var all: [FinishedTerminal] = []

    mutating func finish(_ event: ClaudeCompletion, seen: Bool) {
        // Background work may never end, like a server, so such a reply counts too. If the
        // work wakes the agent, `update` takes the terminal off the list again.
        guard event.sender != .test else { return }
        all.removeAll { $0.id == event.pane }
        all.append(FinishedTerminal(id: event.pane, source: event.sender, summary: event.summary,
                                    finished: Date(timeIntervalSince1970: event.timestamp), seen: seen,
                                    background: event.quiet ? true : nil))
        all.sort { $0.finished > $1.finished }
    }

    mutating func update(open: Set<UUID>, working: Set<UUID>) {
        all = all.compactMap { terminal in
            guard open.contains(terminal.id) else { return nil }
            var terminal = terminal
            if !working.contains(terminal.id) { terminal.settled = true }
            else if terminal.settled { return nil }
            return terminal
        }
    }

    mutating func see(_ id: UUID) {
        if let index = all.firstIndex(where: { $0.id == id }) { all[index].seen = true }
    }
    mutating func remove(_ ids: Set<UUID>) { all.removeAll { ids.contains($0.id) } }

    // Kept across launches. Replies may be private, so only the user can read the file.
    static func load(from file: URL) -> Self {
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([FinishedTerminal].self, from: $0) }
        return Self(all: saved ?? [])
    }
    func save(to file: URL) {
        guard let data = try? JSONEncoder().encode(all), (try? data.write(to: file, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
