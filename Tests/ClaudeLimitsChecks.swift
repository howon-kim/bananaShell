// Run with Scripts/run-checks.sh ClaudeLimitsChecks
import Foundation

@main enum ClaudeLimitsChecks {
    static func main() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func snapshot(_ five: (Double, Double)?, _ week: (Double, Double)?) -> ClaudeLimits.Snapshot {
            func window(_ value: (Double, Double)?) -> [String: Any] {
                value.map { ["used_percentage": $0.0, "resets_at": $0.1] } ?? ["used_percentage": NSNull(), "resets_at": NSNull()]
            }
            return ["five_hour": window(five), "seven_day": window(week)]
        }
        func rows(_ own: ClaudeLimits.Snapshot, _ others: ClaudeLimits.Snapshot...) -> String {
            ClaudeLimits.summary(ClaudeLimits.rows(ClaudeLimits.latest(own, among: [own] + others, now: now), now: now))
        }
        let live = snapshot((95, 1_003_600), (72, 1_090_000))
        let fresh = "5h 5% left (resets in 1h) · 7d 28% left (resets in 1d 1h)"
        precondition(rows(live) == fresh)
        precondition(ClaudeLimits.compactSummary(ClaudeLimits.rows(live, now: now)) == "5h 5% · 7d 28%")
        precondition(ClaudeLimits.remaining(["5-hour: 5.5% left · resets in 1h", "Weekly: resets in 2d"])
            == [.init(period: "5h", label: "5.5%", percent: 5.5, name: "5-hour", reset: "resets in 1h"),
                .init(period: "7d", label: "—", percent: nil, name: "Weekly", reset: "resets in 2d")])
        precondition(ClaudeLimits.remaining(["Weekly: 7,5% left"]).first?.percent == 7.5)
        // An idle terminal, with an expired or missing 5-hour window, catches up.
        precondition(rows(snapshot(nil, (36, 1_090_000)), live) == fresh)
        precondition(rows(snapshot((99, 990_000), (40, 1_090_030)), live) == fresh)
        precondition(rows(live, snapshot((10, 1_003_600), (36, 1_090_000))) == fresh)
        // After a usage reset the week is the same but the newest numbers are lower.
        func dated(_ snapshot: ClaudeLimits.Snapshot, _ time: Double) -> ClaudeLimits.Snapshot {
            snapshot.merging(["updated_at": time]) { $1 }
        }
        let reset = dated(snapshot((61, 1_003_600), (8, 1_090_000)), 999_000)
        let afterReset = "5h 39% left (resets in 1h) · 7d 92% left (resets in 1d 1h)"
        precondition(rows(snapshot(nil, (84, 1_090_000)), reset) == afterReset)
        precondition(rows(dated(live, 998_000), reset) == afterReset)
        precondition(rows(reset, dated(live, 998_000), snapshot(nil, (84, 1_090_000))) == afterReset)
        // Another account's numbers never leak in.
        precondition(rows(snapshot(nil, (36, 1_050_000)), live) == "7d 64% left (resets in 13h 54m)")
        // After the week ends, follow the others only when they agree on an account.
        let old = snapshot(nil, (80, 990_000))
        precondition(rows(old, live) == fresh)
        precondition(rows(old, live, snapshot(nil, (1, 1_050_000))) == "")
        // No weekly limit: an API key, or no reply yet.
        precondition(rows(snapshot(nil, nil), live) == "")
        print("Plan usage checks passed: idle terminals, expired windows, separate accounts, usage resets, missing limits.")
    }
}
