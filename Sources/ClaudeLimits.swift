import Foundation

/// Claude, Cursor and Grok plan usage, from the snapshots their collectors write.
enum ClaudeLimits {
    static func summary(_ rows: [String]) -> String {
        rows.compactMap { row in
            guard let separator = row.range(of: ": ") else { return nil }
            let label = String(row[..<separator.lowerBound])
            let period = label == "5-hour" ? "5h" : label == "Weekly" ? "7d" : label
            let detail = row[separator.upperBound...]
            let parts = detail.components(separatedBy: " · ")
            let remaining = parts.first { $0.hasSuffix("% left") }
            let reset = parts.first { $0.hasPrefix("resets in ") }
            return period + " " + (remaining ?? "—") + (reset.map { " (" + $0 + ")" } ?? "")
        }.joined(separator: " · ")
    }

    /// How much of one limit is left. `percent` is nil when only its reset time is known.
    struct Remaining: Equatable {
        /// Short name of the window: "5h" or "7d".
        let period: String
        let label: String
        let percent: Double?
        /// Name of the window in full: "5-hour" or "Weekly".
        var name = ""
        /// Such as "resets in 2h", when known.
        var reset: String? = nil
    }

    static func remaining(_ rows: [String]) -> [Remaining] {
        rows.compactMap { row in
            guard let separator = row.range(of: ": ") else { return nil }
            let name = String(row[..<separator.lowerBound])
            let period = name == "5-hour" ? "5h" : name == "Weekly" ? "7d" : name
            let parts = row[separator.upperBound...].components(separatedBy: " · ")
            let reset = parts.first { $0.hasPrefix("resets in ") }
            guard let left = parts.first(where: { $0.hasSuffix("% left") }) else {
                return Remaining(period: period, label: "—", percent: nil, name: name, reset: reset)
            }
            let label = String(left.dropLast(" left".count))
            // Some regions write the decimals after a comma.
            return Remaining(period: period, label: label, percent: Double(label.dropLast().replacingOccurrences(of: ",", with: ".")),
                             name: name, reset: reset)
        }
    }

    /// Compact single-line usage for tight terminal pane headers ("5h 89% · 7d 69%");
    /// full reset times stay in tooltips via `summary(_:)`.
    static func compactSummary(_ rows: [String]) -> String {
        remaining(rows).map { $0.period + " " + $0.label }.joined(separator: " · ")
    }

    /// A snapshot file's usage windows by name.
    typealias Snapshot = [String: Any]

    static func snapshot(at file: URL) -> Snapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? Snapshot
    }

    private static func number(_ snapshot: Snapshot, _ window: String, _ field: String) -> Double? {
        guard let value = (snapshot[window] as? [String: Any])?[field] as? NSNumber,
              CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite else { return nil }
        return value.doubleValue
    }

    /// Plan usage counts for the whole account, but an idle Claude keeps the
    /// numbers of its last reply. Takes the latest numbers any terminal of the
    /// same account has. The moment the week resets identifies the account.
    /// File dates say nothing here: an idle Claude rewrites its old numbers, so the
    /// collector notes when they last changed in `updated_at`.
    static func latest(_ own: Snapshot, among all: [Snapshot], now: Date = Date()) -> Snapshot {
        func week(_ snapshot: Snapshot) -> Double? { number(snapshot, "seven_day", "resets_at") }
        func updated(_ snapshot: Snapshot) -> Double { (snapshot["updated_at"] as? NSNumber)?.doubleValue ?? 0 }
        // Without a weekly limit, such as with an API key, nothing is shared.
        guard var account = week(own) else { return own }
        if account <= now.timeIntervalSince1970 {
            // This one's week is over: follow the others if they share one account.
            let weeks = all.compactMap(week).filter { $0 > now.timeIntervalSince1970 }
            guard let first = weeks.min(), let last = weeks.max(), last - first < 120 else { return own }
            account = first
        }
        let peers = all.filter { snapshot in week(snapshot).map { abs($0 - account) < 120 } ?? false }
        var result = own
        for window in ["five_hour", "seven_day"] {
            let candidates = peers.filter { number($0, window, "resets_at") != nil && number($0, window, "used_percentage") != nil }
            // The latest window, then the newest numbers: a usage reset lowers them while the
            // window stays the same. Undated numbers are older; among them, the highest use.
            let best = candidates.max { a, b in
                let (first, second) = (number(a, window, "resets_at")!, number(b, window, "resets_at")!)
                if abs(first - second) >= 120 { return first < second }
                let (firstDate, secondDate) = (updated(a), updated(b))
                if firstDate != secondDate { return firstDate < secondDate }
                return number(a, window, "used_percentage")! < number(b, window, "used_percentage")!
            }
            if let best { result[window] = best[window] }
        }
        return result
    }

    static func rows(_ windows: Snapshot, now: Date = Date()) -> [String] {
        return [("five_hour", "5-hour"), ("seven_day", "Weekly")].compactMap { key, label in
            var parts: [String] = []
            if let reset = number(windows, key, "resets_at"), reset > 0 {
                let remaining = reset - now.timeIntervalSince1970
                guard remaining > 0 else { return nil } // The snapshot describes an expired window.
                let formatter = DateComponentsFormatter()
                var calendar = Calendar(identifier: .gregorian)
                calendar.locale = Locale(identifier: "en_US_POSIX")
                formatter.calendar = calendar
                formatter.allowedUnits = remaining >= 86400 ? [.day, .hour] : [.hour, .minute]
                formatter.unitsStyle = .abbreviated
                if let duration = formatter.string(from: ceil(remaining / 60) * 60) {
                    parts.append("resets in " + duration)
                }
            }
            if let used = number(windows, key, "used_percentage"), (0...100).contains(used) {
                parts.insert((100 - used).formatted(.number.precision(.fractionLength(0...1))) + "% left", at: 0)
            }
            return parts.isEmpty ? nil : label + ": " + parts.joined(separator: " · ")
        }
    }
}
