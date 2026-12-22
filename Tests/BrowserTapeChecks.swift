// Compile with Sources/BrowserAutomation.swift. No windows, jobs, or network.
import Foundation

@main enum BrowserTapeChecks {
    static func main() throws {
        let button = ElementSnapshot(tag: "button", id: "save", testId: "save-button", testAttribute: "data-testid",
                                     nameAttr: "save", role: "button", accessibleName: "Save",
                                     cssPath: "form > button:nth-of-type(1)", idUnique: true, framePath: [0])
        let ranked = ElementTarget.ranked(from: button)
        precondition(ranked.selectors == ["[data-testid=\"save-button\"]", "#save", "form > button:nth-of-type(1)"],
                     "selector order: \(ranked.selectors)")
        precondition(ranked.role == "button" && ranked.name == "Save" && ranked.framePath == [0], "role and frame")

        var field = ElementSnapshot()
        field.tag = "input"
        field.nameAttr = "q"
        field.role = "textbox"
        field.accessibleName = "Search"
        field.cssPath = "input:nth-of-type(2)"
        field.testAttribute = "data-test"
        field.testId = "query"
        let fieldTarget = ElementTarget.ranked(from: field)
        precondition(fieldTarget.selectors == ["[data-test=\"query\"]", "[name=\"q\"]", "input:nth-of-type(2)"],
                     "form selectors: \(fieldTarget.selectors)")
        precondition(BrowserCSS.escape("a b") == "a\\ b", BrowserCSS.escape("a b"))
        precondition(BrowserCSS.escape("1ab") == "\\31 ab", BrowserCSS.escape("1ab"))

        var builder = BrowserTapeBuilder()
        let start = URL(string: "https://example.com/login")!
        builder.receive(.address(start))
        var password = ElementSnapshot()
        password.tag = "input"
        password.inputType = "password"
        password.value = "secret-value"
        password.nameAttr = "password"
        password.cssPath = "input:nth-of-type(1)"
        builder.receive(.input(password))
        builder.receive(.blur(password))
        var token = ElementSnapshot()
        token.tag = "input"
        token.inputType = "text"
        token.autocomplete = "current-password"
        token.value = "other-secret"
        token.nameAttr = "token"
        builder.receive(.input(token))
        builder.receive(.blur(token))
        var query = ElementSnapshot()
        query.tag = "input"
        query.inputType = "text"
        query.value = "hello"
        query.nameAttr = "q"
        query.accessibleName = "Search"
        builder.receive(.input(query))
        builder.receive(.blur(query))
        builder.receive(.click(button))
        builder.receive(.address(URL(string: "https://example.com/next")!))
        builder.receive(.finish)
        guard let tape = builder.tape else { preconditionFailure("tape") }
        precondition(builder.finished && builder.error == nil, builder.error ?? "not finished")
        precondition(tape.startURL == start, "start url")
        precondition(tape.steps.count == 3, "steps \(tape.steps)")
        guard case .fill(_, "hello") = tape.steps[0], case .click = tape.steps[1], case .navigate(let next) = tape.steps[2] else {
            preconditionFailure("unexpected steps \(tape.steps)")
        }
        precondition(next.absoluteString == "https://example.com/next")
        let json = String(decoding: try tape.encoded(), as: UTF8.self)
        precondition(!json.contains("secret-value") && !json.contains("other-secret"), json)
        precondition(json.contains("hello"), json)
        let decoded = try BrowserTape.decode(try tape.encoded())
        precondition(decoded == tape, "round trip")
        precondition(decoded.watches.isEmpty && decoded.fullScreen == false, "defaults")

        let legacy = Data(#"{"startURL":"https://example.com/login","steps":[]}"#.utf8)
        let old = try BrowserTape.decode(legacy)
        precondition(old.watches.isEmpty && !old.fullScreen && old.steps.isEmpty, "legacy tape")

        var watched = tape
        let watch = BrowserWatch.make(from: query)
        precondition(watch != nil, "watch")
        precondition(BrowserWatch.make(from: password) == nil, "password watch")
        let baseline = BrowserSnapshot.normalized(text: "  19:00  Open ", tables: 0)
        let same = BrowserSnapshot.normalized(text: "19:00 Open", tables: 0)
        let table = BrowserSnapshot.normalized(text: "19:00 Open", tables: 1)
        let later = BrowserSnapshot.normalized(text: "19:30 Open", tables: 1)
        precondition(BrowserMonitorChange.compare(previous: nil, current: baseline) == .baseline, "baseline")
        precondition(BrowserMonitorChange.compare(previous: baseline, current: same) == .unchanged, "unchanged")
        precondition(BrowserMonitorChange.compare(previous: baseline, current: table) == .tableAppeared, "table")
        precondition(BrowserMonitorChange.compare(previous: table, current: later) == .changed, "changed")
        precondition(BrowserTape.watchInterval == 5, "watch interval")
        var lastDelay: Int?
        for _ in 0..<1000 {
            let delay = BrowserTape.clickDelay(after: lastDelay)
            precondition(BrowserTape.clickDelays.contains(delay), "click delay \(delay)")
            if let lastDelay { precondition(abs(delay - lastDelay) >= 150, "click delays \(lastDelay), \(delay)") }
            lastDelay = delay
        }
        watched.watches = [watch!]
        watched.fullScreen = true
        let watchedRound = try BrowserTape.decode(try watched.encoded())
        precondition(watchedRound == watched && watchedRound.isMonitor && watchedRound.watchSeconds == 5, "watch round trip")
        watched.watchSeconds = 12
        let intervalRound = try BrowserTape.decode(try watched.encoded())
        precondition(intervalRound.watchSeconds == 12, "watch seconds")
        watched.setWatchInterval(3, 8)
        let rangeRound = try BrowserTape.decode(try watched.encoded())
        precondition(rangeRound == watched && rangeRound.watchIntervalTitle == "3–8 seconds", rangeRound.watchIntervalTitle)
        let waits = (0..<500).map { _ in rangeRound.randomWatchInterval() }
        precondition(waits.allSatisfy { (3...8).contains($0) } && Set(waits).count > 400, "random waits")
        watched.setWatchInterval(20, 4)
        precondition(watched.watchSecondsMax == 20 && watched.watchIntervalTitle == "20 seconds", "reversed range")
        let single = try BrowserTape.decode(Data(#"{"startURL":"https://example.com","watchSeconds":30,"watch":{"selectors":["slot"],"framePath":[],"contains":""}}"#.utf8))
        precondition(single.watchSeconds == 30 && single.watchSecondsMax == 60, "monitor saved without a range")
        let watchedJSON = String(decoding: try watched.encoded(), as: UTF8.self)
        precondition(watchedJSON.contains("watches") && watchedJSON.contains("fullScreen") && !watchedJSON.contains("Hello World"), watchedJSON)
        let oldWatch = Data("{\"startURL\":\"https://example.com/login\",\"steps\":[],\"watch\":{\"selectors\":[\"#slot\"],\"framePath\":[],\"contains\":\"19:00\"}}".utf8)
        let legacyWatch = try BrowserTape.decode(oldWatch)
        precondition(legacyWatch.watches.first?.selectors == ["#slot"] && legacyWatch.isMonitor, "legacy watch")
        let oldSnapshot = try JSONDecoder().decode(BrowserSnapshot.self, from: Data(#"{"text":"19:00","tables":1}"#.utf8))
        precondition(!oldSnapshot.missing && oldSnapshot.tables == 1, "legacy snapshot")
        precondition(BrowserAutomation.notice(label: "Seats", previous: table, current: later) == "Seats changed.", "change notice")
        precondition(BrowserAutomation.notice(label: "Seats", previous: baseline, current: .absent) == "Seats disappeared.", "missing notice")

        var limited = BrowserTapeBuilder()
        limited.receive(.address(start))
        for _ in 0..<BrowserTape.stepLimit { limited.receive(.click(button)) }
        precondition(limited.tape?.steps.count == BrowserTape.stepLimit, "limit count")
        limited.receive(.click(button))
        precondition(limited.finished && limited.error == "Recording limit reached.", limited.error ?? "no limit")
        precondition(limited.tape?.steps.count == BrowserTape.stepLimit, "limit kept")

        var huge = BrowserTapeBuilder()
        huge.receive(.address(start))
        var novel = ElementSnapshot()
        novel.tag = "textarea"
        novel.value = String(repeating: "x", count: BrowserTape.byteLimit + 1000)
        novel.nameAttr = "body"
        huge.receive(.input(novel))
        huge.receive(.blur(novel))
        precondition(huge.error == "Recording limit reached." && huge.tape?.steps.isEmpty == true, huge.error ?? "huge kept")

        precondition(BrowserAutomation.acceptedURL("https://example.com/a")?.host == "example.com")
        precondition(BrowserAutomation.acceptedURL(" http://127.0.0.1:8080/x ") != nil)
        precondition(BrowserAutomation.acceptedURL("javascript:alert(1)") == nil)
        precondition(BrowserAutomation.acceptedURL("file:///etc/passwd") == nil)
        precondition(BrowserAutomation.acceptedURL("https://") == nil)

        precondition(BrowserAutomation.isBrowser(["bananaShellKind": "browser"]))
        precondition(!BrowserAutomation.isBrowser(["bananaShellKind": "shell"]))
        precondition(!BrowserAutomation.isBrowser([:]))
        precondition(BrowserAutomation.command(in: ["bananaShellCommand": "https://example.com"]) == "https://example.com")
        let label = "local.bananaShell.job.4B6E8A10-7C32-4F1A-9D55-2A0C8E6B11D4"
        let command = BrowserAutomation.launchCommand(label: label)
        precondition(command == ["/bin/sh", "-c", BrowserAutomation.launchScript, "bananaShell-browser", label], "\(command)")
        precondition(BrowserAutomation.launchScript.contains("$label.run"), BrowserAutomation.launchScript)
        precondition(BrowserAutomation.launchScript.contains("app-path"), BrowserAutomation.launchScript)
        precondition(!BrowserAutomation.launchScript.contains("--browser-run"), BrowserAutomation.launchScript)
        let home = URL(fileURLWithPath: "/Users/test")
        precondition(BrowserAutomation.tapeURL(home: home, label: label).lastPathComponent == label + ".browser.json")
        precondition(BrowserAutomation.presentURL(home: home, label: label).lastPathComponent == label + ".present")
        precondition(BrowserAutomation.pendingURL(home: home, label: label).lastPathComponent == label + ".exp.pending")
        precondition(BrowserAutomation.replyURL(home: home, label: label, nonce: "12-34").lastPathComponent == label + ".exp.12-34.reply")
        precondition(BrowserAutomation.jobID(label: label)?.uuidString == "4B6E8A10-7C32-4F1A-9D55-2A0C8E6B11D4")
        precondition(BrowserAutomation.jobID(label: "other") == nil)
    }
}

private extension ElementSnapshot {
    init(tag: String, id: String = "", testId: String = "", testAttribute: String = "", nameAttr: String = "",
         role: String = "", accessibleName: String = "", cssPath: String = "", idUnique: Bool = false, framePath: [Int] = []) {
        self.tag = tag
        self.id = id
        self.testId = testId
        self.testAttribute = testAttribute
        self.nameAttr = nameAttr
        self.role = role
        self.accessibleName = accessibleName
        self.cssPath = cssPath
        self.idUnique = idUnique
        self.framePath = framePath
    }
}
