import AppKit
import Combine
import Foundation
import WebKit

enum BrowserCSS {
    /// CSS.escape, so a recorded id can be used as a selector.
    static func escape(_ value: String) -> String {
        let units = Array(value.utf16)
        var result = ""
        for index in units.indices {
            let code = units[index]
            if code == 0 {
                result.append("\u{FFFD}")
            } else if (1...0x1F).contains(code) || code == 0x7F
                        || (index == 0 && (0x30...0x39).contains(code))
                        || (index == 1 && (0x30...0x39).contains(code) && units[0] == 0x2D) {
                result += String(format: "\\%x ", code)
            } else if index == 0 && units.count == 1 && code == 0x2D {
                result += "\\-"
            } else if code >= 0x80 || code == 0x2D || code == 0x5F
                        || (0x30...0x39).contains(code) || (0x41...0x5A).contains(code) || (0x61...0x7A).contains(code) {
                if let scalar = UnicodeScalar(code) { result.append(Character(scalar)) }
                else { result += String(format: "\\%x ", code) }
            } else if let scalar = UnicodeScalar(code) {
                result.append("\\")
                result.append(Character(scalar))
            } else {
                result += String(format: "\\%x ", code)
            }
        }
        return result
    }

    static func quote(_ value: String) -> String {
        var escaped = ""
        for scalar in value.unicodeScalars {
            if scalar == "\\" || scalar == "\"" { escaped.append("\\") }
            escaped.unicodeScalars.append(scalar)
        }
        return "\"\(escaped)\""
    }
}

enum BrowserField {
    static func isSensitive(inputType: String, autocomplete: String) -> Bool {
        inputType.caseInsensitiveCompare("password") == .orderedSame
            || autocomplete.range(of: "password", options: .caseInsensitive) != nil
    }
}

struct ElementSnapshot: Equatable {
    var tag = ""
    var id = ""
    var testId = ""
    var testAttribute = ""
    var nameAttr = ""
    var role = ""
    var accessibleName = ""
    var cssPath = ""
    var inputType = ""
    var autocomplete = ""
    var value = ""
    var idUnique = false
    var framePath: [Int] = []

    var key: String {
        [framePath.map(String.init).joined(separator: "."), tag, id, testId, nameAttr, cssPath].joined(separator: "|")
    }

    var sensitive: Bool { BrowserField.isSensitive(inputType: inputType, autocomplete: autocomplete) }

    init() {}

    init?(_ body: [String: Any]) {
        guard let tag = body["tag"] as? String else { return nil }
        func string(_ key: String) -> String { body[key] as? String ?? "" }
        func flag(_ key: String) -> Bool {
            if let value = body[key] as? Bool { return value }
            if let value = body[key] as? NSNumber { return value.boolValue }
            return false
        }
        self.tag = tag
        id = string("id")
        testId = string("testId")
        testAttribute = string("testAttribute")
        nameAttr = string("nameAttr")
        role = string("role")
        accessibleName = string("accessibleName")
        cssPath = string("cssPath")
        inputType = string("inputType")
        autocomplete = string("autocomplete")
        value = string("value")
        idUnique = flag("idUnique")
        framePath = (body["framePath"] as? [Any])?.compactMap { item in
            (item as? NSNumber)?.intValue ?? (item as? Int)
        } ?? []
    }
}

struct ElementTarget: Codable, Equatable {
    var selectors: [String]
    var role: String?
    var name: String?
    var framePath: [Int]

    var label: String {
        if let name, !name.isEmpty { return name }
        return selectors.first ?? "element"
    }

    static func ranked(from snapshot: ElementSnapshot) -> ElementTarget {
        var selectors: [String] = []
        if !snapshot.testId.isEmpty {
            let attribute = snapshot.testAttribute.isEmpty ? "data-testid" : snapshot.testAttribute
            selectors.append("[\(attribute)=\(BrowserCSS.quote(snapshot.testId))]")
        }
        if snapshot.idUnique, !snapshot.id.isEmpty {
            selectors.append("#\(BrowserCSS.escape(snapshot.id))")
        }
        if !snapshot.nameAttr.isEmpty, ["input", "textarea", "select"].contains(snapshot.tag.lowercased()) {
            selectors.append("[name=\(BrowserCSS.quote(snapshot.nameAttr))]")
        }
        if !snapshot.cssPath.isEmpty { selectors.append(snapshot.cssPath) }
        return ElementTarget(selectors: selectors,
                             role: snapshot.role.isEmpty ? nil : snapshot.role,
                             name: snapshot.accessibleName.isEmpty ? nil : snapshot.accessibleName,
                             framePath: snapshot.framePath)
    }

    func payload(action: String, text: String) -> [String: Any] {
        ["action": action, "selectors": selectors, "role": role ?? "", "name": name ?? "", "text": text]
    }
}

enum BrowserStep: Equatable {
    case navigate(URL)
    case click(ElementTarget)
    case fill(ElementTarget, String)
    case select(ElementTarget, String)
    case press(ElementTarget, String)

    var target: ElementTarget? {
        switch self {
        case .navigate: return nil
        case .click(let target), .fill(let target, _), .select(let target, _), .press(let target, _): return target
        }
    }

    var summary: String {
        switch self {
        case .navigate(let url): return "Open " + url.absoluteString
        case .click(let target): return "Click " + target.label
        case .fill(let target, let text): return "Type " + Self.preview(text) + " in " + target.label
        case .select(let target, let value): return "Choose " + Self.preview(value) + " in " + target.label
        case .press(_, let key): return "Press " + key
        }
    }

    fileprivate var logLine: String {
        switch self {
        case .navigate(let url): return "Opened " + url.absoluteString
        case .click(let target): return "Clicked " + target.label
        case .fill(let target, _): return "Filled " + target.label
        case .select(let target, _): return "Selected " + target.label
        case .press(_, let key): return "Pressed " + key
        }
    }

    private static func preview(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return flat.count <= 40 ? flat : String(flat.prefix(40)) + "…"
    }
}

extension BrowserStep: Codable {
    private enum Kind: String, Codable { case navigate, click, fill, select, press }
    private enum Key: String, CodingKey { case type, url, target, text, value, key }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .navigate(let url):
            try container.encode(Kind.navigate, forKey: .type)
            try container.encode(url, forKey: .url)
        case .click(let target):
            try container.encode(Kind.click, forKey: .type)
            try container.encode(target, forKey: .target)
        case .fill(let target, let text):
            try container.encode(Kind.fill, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(text, forKey: .text)
        case .select(let target, let value):
            try container.encode(Kind.select, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(value, forKey: .value)
        case .press(let target, let key):
            try container.encode(Kind.press, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(key, forKey: .key)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .navigate: self = .navigate(try container.decode(URL.self, forKey: .url))
        case .click: self = .click(try container.decode(ElementTarget.self, forKey: .target))
        case .fill: self = .fill(try container.decode(ElementTarget.self, forKey: .target), try container.decode(String.self, forKey: .text))
        case .select: self = .select(try container.decode(ElementTarget.self, forKey: .target), try container.decode(String.self, forKey: .value))
        case .press: self = .press(try container.decode(ElementTarget.self, forKey: .target), try container.decode(String.self, forKey: .key))
        }
    }
}

struct BrowserWatch: Codable, Equatable {
    var selectors: [String]
    var role: String?
    var name: String?
    var framePath: [Int]

    var target: ElementTarget {
        ElementTarget(selectors: selectors, role: role, name: name, framePath: framePath)
    }

    var label: String { target.label }

    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    static func make(from snapshot: ElementSnapshot) -> BrowserWatch? {
        guard !snapshot.sensitive else { return nil }
        let target = ElementTarget.ranked(from: snapshot)
        return BrowserWatch(selectors: target.selectors, role: target.role, name: target.name, framePath: target.framePath)
    }
}

struct BrowserSnapshot: Codable, Equatable {
    var text: String
    var tables: Int
    var missing = false

    static func normalized(text: String, tables: Int) -> BrowserSnapshot {
        BrowserSnapshot(text: BrowserWatch.normalized(text), tables: max(0, tables))
    }

    static let absent = BrowserSnapshot(text: "", tables: 0, missing: true)

    private enum Key: String, CodingKey { case text, tables, missing }

    init(text: String, tables: Int, missing: Bool = false) {
        self.text = text
        self.tables = tables
        self.missing = missing
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        text = try container.decode(String.self, forKey: .text)
        tables = try container.decode(Int.self, forKey: .tables)
        missing = try container.decodeIfPresent(Bool.self, forKey: .missing) ?? false
    }
}

enum BrowserMonitorChange: Equatable {
    case baseline
    case unchanged
    case changed
    case tableAppeared

    static func compare(previous: BrowserSnapshot?, current: BrowserSnapshot) -> BrowserMonitorChange {
        guard let previous else { return .baseline }
        if previous == current { return .unchanged }
        if previous.tables == 0 && current.tables > 0 { return .tableAppeared }
        return .changed
    }
}

struct BrowserTape: Equatable {
    var startURL: URL
    var steps: [BrowserStep] = []
    var watches: [BrowserWatch] = []
    var fullScreen = false
    /// Shortest and longest wait between refreshes; each wait is random between them.
    var watchSeconds = 5
    var watchSecondsMax = 10

    static let stepLimit = 300
    static let byteLimit = 256 * 1024
    static let watchInterval: TimeInterval = 5

    var isMonitor: Bool { !watches.isEmpty }
    var watch: BrowserWatch? { watches.first }
    var suggestedName: String { String((startURL.host ?? "Browser").prefix(60)) }

    init(startURL: URL, steps: [BrowserStep] = [], watches: [BrowserWatch] = [], fullScreen: Bool = false, watchSeconds: Int = 5, watchSecondsMax: Int? = nil) {
        self.startURL = startURL
        self.steps = steps
        self.watches = watches
        self.fullScreen = fullScreen
        setWatchInterval(watchSeconds, watchSecondsMax)
    }

    /// Without a longest wait, as in monitors saved before there was one, it is twice the shortest.
    mutating func setWatchInterval(_ shortest: Int, _ longest: Int?) {
        watchSeconds = Self.clampedInterval(shortest)
        watchSecondsMax = max(watchSeconds, Self.clampedInterval(longest ?? watchSeconds * 2))
    }

    var watchIntervalTitle: String {
        (watchSeconds == watchSecondsMax ? "\(watchSeconds)" : "\(watchSeconds)–\(watchSecondsMax)") + " seconds"
    }

    func randomWatchInterval() -> TimeInterval { .random(in: TimeInterval(watchSeconds)...TimeInterval(watchSecondsMax)) }

    static let clickDelays = 500...2000
    /// Milliseconds to wait before a click: random, and never close to the wait before the last one.
    static func clickDelay(after previous: Int?) -> Int {
        var delay = Int.random(in: clickDelays)
        while let previous, abs(delay - previous) < 150 { delay = Int.random(in: clickDelays) }
        return delay
    }

    static func clampedInterval(_ seconds: Int) -> Int { min(3600, max(1, seconds)) }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> BrowserTape { try JSONDecoder().decode(BrowserTape.self, from: data) }
}

extension BrowserTape: Codable {
    private enum Key: String, CodingKey { case startURL, steps, watch, watches, fullScreen, watchSeconds, watchSecondsMax }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        startURL = try container.decode(URL.self, forKey: .startURL)
        steps = try container.decodeIfPresent([BrowserStep].self, forKey: .steps) ?? []
        if let watches = try container.decodeIfPresent([BrowserWatch].self, forKey: .watches) {
            self.watches = watches
        } else if let watch = try container.decodeIfPresent(BrowserWatch.self, forKey: .watch) {
            watches = [watch]
        }
        fullScreen = try container.decodeIfPresent(Bool.self, forKey: .fullScreen) ?? false
        setWatchInterval(try container.decodeIfPresent(Int.self, forKey: .watchSeconds) ?? 5,
                         try container.decodeIfPresent(Int.self, forKey: .watchSecondsMax))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(startURL, forKey: .startURL)
        try container.encode(steps, forKey: .steps)
        if !watches.isEmpty { try container.encode(watches, forKey: .watches) }
        if fullScreen { try container.encode(true, forKey: .fullScreen) }
        if !watches.isEmpty {
            try container.encode(watchSeconds, forKey: .watchSeconds)
            try container.encode(watchSecondsMax, forKey: .watchSecondsMax)
        }
    }
}

enum BrowserRecordEvent {
    case address(URL)
    case click(ElementSnapshot)
    case input(ElementSnapshot)
    case blur(ElementSnapshot)
    case change(ElementSnapshot)
    case press(ElementSnapshot, key: String)
    case finish
}

struct BrowserTapeBuilder {
    private(set) var tape: BrowserTape?
    private(set) var error: String?
    private(set) var finished = false
    private var pendingKey: String?
    private var pendingTarget: ElementTarget?
    private var pendingText: String?

    mutating func receive(_ event: BrowserRecordEvent) {
        guard error == nil, !finished else { return }
        switch event {
        case .address(let url):
            guard BrowserAutomation.acceptedURL(url.absoluteString) != nil else {
                error = "Enter an http or https address."
                return
            }
            commitFill()
            if tape == nil { tape = BrowserTape(startURL: url) }
            else { append(.navigate(url)) }
        case .click(let snapshot):
            commitFill()
            guard tape != nil else { return }
            append(.click(ElementTarget.ranked(from: snapshot)))
        case .input(let snapshot):
            guard tape != nil else { return }
            if snapshot.sensitive {
                if pendingKey == snapshot.key { clearPending() }
                return
            }
            if pendingKey != nil, pendingKey != snapshot.key { commitFill() }
            pendingKey = snapshot.key
            pendingTarget = ElementTarget.ranked(from: snapshot)
            pendingText = snapshot.value
        case .blur(let snapshot):
            if pendingKey == snapshot.key { commitFill() }
        case .change(let snapshot):
            guard tape != nil, !snapshot.sensitive else { return }
            commitFill()
            append(.select(ElementTarget.ranked(from: snapshot), snapshot.value))
        case .press(let snapshot, let key):
            guard ["Enter", "Tab", "Escape"].contains(key), tape != nil else { return }
            commitFill()
            append(.press(ElementTarget.ranked(from: snapshot), key))
        case .finish:
            commitFill()
            if tape == nil { error = "Open an http or https page before finishing." }
            else { finished = true }
        }
    }

    private mutating func clearPending() {
        pendingKey = nil
        pendingTarget = nil
        pendingText = nil
    }

    private mutating func commitFill() {
        let target = pendingTarget
        let text = pendingText
        clearPending()
        guard let target, let text, !text.isEmpty else { return }
        append(.fill(target, text))
    }

    private mutating func append(_ step: BrowserStep) {
        guard var tape else { return }
        if tape.steps.count >= BrowserTape.stepLimit {
            error = "Recording limit reached."
            finished = true
            return
        }
        tape.steps.append(step)
        if (try? tape.encoded().count) ?? Int.max > BrowserTape.byteLimit {
            tape.steps.removeLast()
            self.tape = tape
            error = "Recording limit reached."
            finished = true
            return
        }
        self.tape = tape
    }
}

enum BrowserAutomation {
    static let kindValue = "browser"
    static let launcherName = "bananaShell-browser"
    static let launchScript = #"""
    label=$1
    support="$HOME/Library/Application Support/bananaShell"
    app=$(/usr/bin/tr -d '\n' < "$support/app-path") || exit 1
    if [ ! -d "$app" ]; then
      echo "bananaShell: browser automation could not find the app. Open bananaShell once, then run this again."
      exit 1
    fi
    request="$support/Recordings/$label.run"
    /bin/mkdir -p "$support/Recordings"
    : > "$request"
    /usr/bin/open -g -a "$app" --args --automation-notification
    while [ -f "$request" ]; do /bin/sleep 1; done
    """#

    static func runRequestURL(home: URL, label: String) -> URL {
        recordingsDirectory(home: home).appendingPathComponent(label + ".run")
    }

    static func launchCommand(label: String) -> [String] {
        ["/bin/sh", "-c", launchScript, launcherName, label]
    }

    static func isBrowser(_ plist: [String: Any]) -> Bool { plist["bananaShellKind"] as? String == kindValue }

    static func command(in plist: [String: Any]) -> String? { plist["bananaShellCommand"] as? String }

    static func acceptedURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func recordingsDirectory(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/bananaShell/Recordings")
    }

    static func tapeURL(home: URL, label: String) -> URL {
        recordingsDirectory(home: home).appendingPathComponent(label + ".browser.json")
    }

    static func snapshotURL(home: URL, label: String) -> URL {
        recordingsDirectory(home: home).appendingPathComponent(label + ".browser.watch")
    }

    static func loadSnapshots(home: URL, label: String) -> [BrowserSnapshot]? {
        guard let data = try? Data(contentsOf: snapshotURL(home: home, label: label)) else { return nil }
        if let many = try? JSONDecoder().decode([BrowserSnapshot].self, from: data) { return many }
        if let one = try? JSONDecoder().decode(BrowserSnapshot.self, from: data) { return [one] }
        return nil
    }

    static func saveSnapshots(_ snapshots: [BrowserSnapshot], home: URL, label: String) throws {
        let url = snapshotURL(home: home, label: label)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshots).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func notice(label: String, previous: BrowserSnapshot?, current: BrowserSnapshot) -> String? {
        if current.missing { return previous?.missing == true ? nil : label + " disappeared." }
        if previous?.missing == true { return label + " appeared." }
        switch BrowserMonitorChange.compare(previous: previous, current: current) {
        case .baseline, .unchanged: return nil
        case .changed: return label + " changed."
        case .tableAppeared: return "A table appeared in " + label + "."
        }
    }

    static func removeSnapshot(home: URL, label: String) {
        try? FileManager.default.removeItem(at: snapshotURL(home: home, label: label))
    }

    static func presentURL(home: URL, label: String) -> URL {
        recordingsDirectory(home: home).appendingPathComponent(label + ".present")
    }

    static func shellReplayURL(home: URL, label: String) -> URL {
        recordingsDirectory(home: home).appendingPathComponent(label + ".exp")
    }

    static func pendingURL(home: URL, label: String) -> URL {
        shellReplayURL(home: home, label: label).appendingPathExtension("pending")
    }

    static func replyURL(home: URL, label: String, nonce: String) -> URL {
        shellReplayURL(home: home, label: label).appendingPathExtension(nonce + ".reply")
    }

    static func jobID(label: String) -> UUID? {
        let prefix = "local.bananaShell.job."
        guard label.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(label.dropFirst(prefix.count)))
    }

    static func jobName(home: URL, label: String) -> String {
        let url = home.appendingPathComponent("Library/LaunchAgents").appendingPathComponent(label + ".plist")
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let name = plist["Comment"] as? String, !name.isEmpty else { return "Browser automation" }
        return name
    }

    static func loadTape(home: URL, label: String) throws -> BrowserTape {
        try BrowserTape.decode(Data(contentsOf: tapeURL(home: home, label: label)))
    }

    static func dataStore(for id: UUID) -> WKWebsiteDataStore {
        if #available(macOS 14, *) { return WKWebsiteDataStore(forIdentifier: id) }
        return .default()
    }

    static func removeDataStore(for id: UUID) {
        removeDataStore(for: id, attempt: 0)
    }

    /// WebKit refuses to drop a store that a web view still holds, so retry briefly after teardown.
    private static func removeDataStore(for id: UUID, attempt: Int) {
        if #available(macOS 14, *) {
            WKWebsiteDataStore.remove(forIdentifier: id) { error in
                guard error != nil, attempt < 20 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    removeDataStore(for: id, attempt: attempt + 1)
                }
            }
        }
    }

    static let domHelpers = #"""
    function framePath() {
      var path = [];
      var current = window;
      try {
        while (current !== current.top) {
          var parent = current.parent;
          var found = -1;
          var frames = parent.frames;
          for (var i = 0; i < frames.length; i++) {
            try { if (frames[i] === current) { found = i; break; } } catch (e) {}
          }
          if (found < 0) break;
          path.unshift(found);
          current = parent;
        }
      } catch (e) {}
      return path;
    }
    function roleOf(el) {
      if (!el || !el.getAttribute) return '';
      var explicit = el.getAttribute('role');
      if (explicit) return explicit.trim();
      var tag = el.tagName.toLowerCase();
      if (tag === 'a' && el.hasAttribute('href')) return 'link';
      if (tag === 'button') return 'button';
      if (tag === 'textarea') return 'textbox';
      if (tag === 'select') return 'combobox';
      if (tag === 'input') {
        var type = (el.getAttribute('type') || 'text').toLowerCase();
        if (type === 'checkbox') return 'checkbox';
        if (type === 'radio') return 'radio';
        if (type === 'button' || type === 'submit' || type === 'reset') return 'button';
        return 'textbox';
      }
      return '';
    }
    function accessibleName(el) {
      if (!el || !el.getAttribute) return '';
      var aria = (el.getAttribute('aria-label') || '').trim();
      if (aria) return aria.slice(0, 80);
      var labelled = el.getAttribute('aria-labelledby');
      if (labelled) {
        var text = labelled.split(/\s+/).map(function (id) {
          var node = document.getElementById(id);
          return node ? (node.textContent || '') : '';
        }).join(' ').replace(/\s+/g, ' ').trim();
        if (text) return text.slice(0, 80);
      }
      var alt = (el.getAttribute('alt') || '').trim();
      if (alt) return alt.slice(0, 80);
      return (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 80);
    }
    function cssPath(el) {
      var parts = [];
      var node = el;
      var depth = 0;
      while (node && node.nodeType === 1 && depth < 6) {
        if (node === document.body || node === document.documentElement) break;
        var part = node.tagName.toLowerCase();
        if (node.id) {
          try {
            if (document.querySelectorAll('#' + CSS.escape(node.id)).length === 1) {
              parts.unshift('#' + CSS.escape(node.id));
              break;
            }
          } catch (e) {}
        }
        var parent = node.parentElement;
        if (parent) {
          var count = 0;
          var index = 0;
          for (var i = 0; i < parent.children.length; i++) {
            if (parent.children[i].tagName === node.tagName) {
              count++;
              if (parent.children[i] === node) index = count;
            }
          }
          if (count > 1) part += ':nth-of-type(' + index + ')';
        }
        parts.unshift(part);
        node = node.parentElement;
        depth++;
      }
      return parts.join(' > ');
    }
    function sensitive(el) {
      if (!el || !el.getAttribute) return false;
      var type = (el.getAttribute('type') || '').toLowerCase();
      var auto = (el.getAttribute('autocomplete') || '').toLowerCase();
      return type === 'password' || auto.indexOf('password') !== -1;
    }
    """#

    static let recorderScript = "(function(){\n" + domHelpers + "\n" + #"""
    if (window.__bananaShellRecorder) return;
    window.__bananaShellRecorder = true;
    function snapshot(el, includeValue) {
      var tag = el.tagName ? el.tagName.toLowerCase() : '';
      var testId = el.getAttribute('data-testid') || '';
      var testAlt = el.getAttribute('data-test') || '';
      var id = el.id || '';
      var idUnique = false;
      if (id) { try { idUnique = document.querySelectorAll('#' + CSS.escape(id)).length === 1; } catch (e) {} }
      var inputType = (el.getAttribute('type') || '').toLowerCase();
      var autocomplete = (el.getAttribute('autocomplete') || '').toLowerCase();
      var secret = inputType === 'password' || autocomplete.indexOf('password') !== -1;
      return {
        tag: tag, id: id, testId: testId || testAlt,
        testAttribute: testId ? 'data-testid' : (testAlt ? 'data-test' : ''),
        nameAttr: el.getAttribute('name') || '', role: roleOf(el), accessibleName: accessibleName(el),
        cssPath: cssPath(el), inputType: inputType, autocomplete: autocomplete,
        value: (includeValue && !secret && 'value' in el) ? String(el.value || '') : '',
        idUnique: idUnique, framePath: framePath()
      };
    }
    function targetOf(event) {
      var path = event.composedPath ? event.composedPath() : [event.target];
      var fallback = null;
      for (var i = 0; i < path.length; i++) {
        var node = path[i];
        if (!node || !node.tagName) continue;
        var tag = node.tagName.toLowerCase();
        if (tag === 'html' || tag === 'body') continue;
        if (!fallback) fallback = node;
        if (node.matches && node.matches('a, button, input, textarea, select, label, [role]')) return node;
      }
      return fallback;
    }
    function post(kind, el, includeValue, key) {
      if (!el || !el.tagName) return;
      var body = snapshot(el, includeValue);
      body.kind = kind;
      if (key) body.key = key;
      try { webkit.messageHandlers.bananaShell.postMessage(body); } catch (e) {}
    }
    window.__bananaMark = function (specs) {
      window.__bananaMarked = specs || [];
      function paint() {
        var previous = document.querySelectorAll('[data-banana-watch]');
        for (var i = 0; i < previous.length; i++) {
          previous[i].style.outline = previous[i].getAttribute('data-banana-outline') || '';
          previous[i].style.outlineOffset = previous[i].getAttribute('data-banana-offset') || '';
          previous[i].removeAttribute('data-banana-watch');
          previous[i].removeAttribute('data-banana-outline');
          previous[i].removeAttribute('data-banana-offset');
        }
        var colors = ['#0a84ff', '#30d158', '#ff9f0a', '#ff375f', '#bf5af2', '#64d2ff'];
        (window.__bananaMarked || []).forEach(function (spec, index) {
          var el = null;
          (spec.selectors || []).some(function (selector) {
            try { el = document.querySelector(selector); } catch (e) { el = null; }
            return !!el;
          });
          if (!el || !el.style) return;
          var color = colors[index % colors.length];
          el.setAttribute('data-banana-watch', String(index + 1));
          el.setAttribute('data-banana-outline', el.style.outline || '');
          el.setAttribute('data-banana-offset', el.style.outlineOffset || '');
          el.style.outline = '3px solid ' + color;
          el.style.outlineOffset = '2px';
        });
      }
      paint();
      if (!window.__bananaMarkWatch) {
        window.__bananaMarkWatch = new MutationObserver(function () {
          if (window.__bananaMarkPending) return;
          window.__bananaMarkPending = true;
          requestAnimationFrame(function () {
            window.__bananaMarkPending = false;
            paint();
          });
        });
        window.__bananaMarkWatch.observe(document.documentElement || document, { childList: true, subtree: true });
      }
    };
    document.addEventListener('click', function (event) {
      if (!event.isTrusted) return;
      post('click', targetOf(event), false);
    }, true);
    document.addEventListener('input', function (event) {
      if (!event.isTrusted) return;
      var el = event.target;
      if (!(el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement)) return;
      post('input', el, true);
    }, true);
    document.addEventListener('change', function (event) {
      if (!event.isTrusted) return;
      if (!(event.target instanceof HTMLSelectElement)) return;
      post('change', event.target, true);
    }, true);
    document.addEventListener('focusout', function (event) {
      if (!event.isTrusted) return;
      var el = event.target;
      if (!(el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement)) return;
      post('blur', el, true);
    }, true);
    document.addEventListener('keydown', function (event) {
      if (!event.isTrusted || ['Enter', 'Tab', 'Escape'].indexOf(event.key) < 0) return;
      var el = event.target && event.target.tagName ? event.target : document.body;
      post('press', el, false, event.key);
    }, true);
    """# + "\n})();\n"

    static let replayScript = "(function(){\n" + domHelpers + "\n" + #"""
    if (window.__bananaReplay) return;
    function visiblePassword() {
      var nodes = document.querySelectorAll('input');
      for (var i = 0; i < nodes.length; i++) {
        var el = nodes[i];
        if (!sensitive(el)) continue;
        var style = getComputedStyle(el);
        if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') continue;
        if (el.getClientRects().length) return true;
      }
      return false;
    }
    function find(spec) {
      var selectors = spec.selectors || [];
      for (var i = 0; i < selectors.length; i++) {
        try {
          var found = document.querySelector(selectors[i]);
          if (found) return found;
        } catch (e) {}
      }
      if (spec.role && spec.name) {
        var nodes = document.querySelectorAll('a, button, input, textarea, select, [role]');
        for (var j = 0; j < nodes.length; j++) {
          if (roleOf(nodes[j]) === spec.role && accessibleName(nodes[j]) === spec.name) return nodes[j];
        }
      }
      return null;
    }
    function setValue(el, text) {
      var prototype = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      var descriptor = Object.getOwnPropertyDescriptor(prototype, 'value');
      if (descriptor && descriptor.set) descriptor.set.call(el, text);
      else el.value = text;
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
    }
    function done(ok, reason, password) {
      return JSON.stringify({ ok: ok, reason: reason || '', password: !!password });
    }
    // The controls that open a native menu or panel, which would hold up the run.
    function opensPanel(el) {
      if (el.tagName === 'SELECT') return !el.multiple && !(el.size > 1);
      if (el.tagName !== 'INPUT') return false;
      return ['file', 'color', 'date', 'time', 'month', 'week', 'datetime-local'].indexOf((el.type || '').toLowerCase()) >= 0;
    }
    // The point in an element, near the given fractions, that the mouse would really hit.
    function pointIn(el, fx, fy) {
      var tries = [[fx, fy], [0.5, 0.5], [0.2, 0.5], [0.8, 0.5]];
      var root = el.getRootNode && el.getRootNode();
      if (!root || !root.elementFromPoint) root = document;
      var rects = el.getClientRects();
      for (var i = 0; i < rects.length; i++) {
        var left = Math.max(0, rects[i].left), right = Math.min(innerWidth, rects[i].right);
        var top = Math.max(0, rects[i].top), bottom = Math.min(innerHeight, rects[i].bottom);
        if (right - left < 1 || bottom - top < 1) continue;
        for (var j = 0; j < tries.length; j++) {
          var x = left + (right - left) * tries[j][0], y = top + (bottom - top) * tries[j][1];
          var hit = root.elementFromPoint(x, y);
          if (!hit) continue;
          var label = hit.closest && hit.closest('label');
          if (hit === el || el.contains(hit) || (label && label.control === el)) return { x: x, y: y };
        }
      }
      return null;
    }
    function reach(el, fx, fy) {
      var point = pointIn(el, fx, fy);
      if (point) return point;
      try { el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' }); } catch (e) {}
      return pointIn(el, fx, fy);
    }
    window.__bananaReplay = {
      // Where to click: "ok" with a point, "hover" with the part to hover first,
      // "script" for a control the mouse should not open, or why there is nothing yet.
      locate: function (spec) {
        var el = find(spec || {});
        if (!el) return JSON.stringify({ reason: visiblePassword() ? 'password' : 'missing' });
        if (opensPanel(el)) return JSON.stringify({ reason: 'script' });
        if (el.disabled) return JSON.stringify({ reason: 'blocked' });
        var point = reach(el, spec.fx, spec.fy);
        if (point) return JSON.stringify({ reason: 'ok', x: point.x, y: point.y });
        // A menu item stays hidden until the part of the page holding it is hovered.
        for (var node = el.parentElement; node && node !== document.body && node !== document.documentElement; node = node.parentElement) {
          point = pointIn(node, spec.fx, spec.fy);
          if (point) return JSON.stringify({ reason: 'hover', x: point.x, y: point.y });
        }
        return JSON.stringify({ reason: 'blocked' });
      },
      act: function (spec) {
        var el = find(spec || {});
        if (!el) {
          var blocked = visiblePassword();
          return done(false, blocked ? 'password' : 'missing', blocked);
        }
        if ((spec.action === 'fill' || spec.action === 'select') && sensitive(el)) return done(false, 'password', true);
        try { el.scrollIntoView({ block: 'center', inline: 'nearest' }); } catch (e) {}
        if (spec.action === 'click') { el.click(); return done(true); }
        if (spec.action === 'fill') { setValue(el, spec.text || ''); return done(true); }
        if (spec.action === 'select') {
          var wanted = spec.text || '';
          el.value = wanted;
          if (el.value !== wanted && el.options) {
            for (var i = 0; i < el.options.length; i++) {
              if (el.options[i].value === wanted || el.options[i].text === wanted) { el.value = el.options[i].value; break; }
            }
          }
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
          return done(true);
        }
        if (spec.action === 'press') {
          el.focus();
          var init = { key: spec.text || '', bubbles: true, cancelable: true };
          el.dispatchEvent(new KeyboardEvent('keydown', init));
          el.dispatchEvent(new KeyboardEvent('keyup', init));
          if (spec.text === 'Enter' && el.form) {
            if (el.form.requestSubmit) el.form.requestSubmit();
            else el.form.submit();
          }
          return done(true);
        }
        return done(false, 'missing', false);
      }
    };
    window.__bananaMark = function (specs) {
      window.__bananaMarked = specs || [];
      function paint() {
        var previous = document.querySelectorAll('[data-banana-watch]');
        for (var i = 0; i < previous.length; i++) {
          previous[i].style.outline = previous[i].getAttribute('data-banana-outline') || '';
          previous[i].style.outlineOffset = previous[i].getAttribute('data-banana-offset') || '';
          previous[i].removeAttribute('data-banana-watch');
          previous[i].removeAttribute('data-banana-outline');
          previous[i].removeAttribute('data-banana-offset');
        }
        var colors = ['#0a84ff', '#30d158', '#ff9f0a', '#ff375f', '#bf5af2', '#64d2ff'];
        (window.__bananaMarked || []).forEach(function (spec, index) {
          var el = null;
          (spec.selectors || []).some(function (selector) {
            try { el = document.querySelector(selector); } catch (e) { el = null; }
            return !!el;
          });
          if (!el || !el.style) return;
          var color = colors[index % colors.length];
          el.setAttribute('data-banana-watch', String(index + 1));
          el.setAttribute('data-banana-outline', el.style.outline || '');
          el.setAttribute('data-banana-offset', el.style.outlineOffset || '');
          el.style.outline = '3px solid ' + color;
          el.style.outlineOffset = '2px';
        });
      }
      paint();
      if (!window.__bananaMarkWatch) {
        window.__bananaMarkWatch = new MutationObserver(function () {
          if (window.__bananaMarkPending) return;
          window.__bananaMarkPending = true;
          requestAnimationFrame(function () {
            window.__bananaMarkPending = false;
            paint();
          });
        });
        window.__bananaMarkWatch.observe(document.documentElement || document, { childList: true, subtree: true });
      }
    };
    window.__bananaWatch = {
      read: function (spec) {
        var el = find(spec || {});
        if (!el) {
          var blocked = visiblePassword();
          return JSON.stringify({ ok: false, reason: blocked ? 'password' : 'missing', password: !!blocked, text: '' });
        }
        if (sensitive(el)) return JSON.stringify({ ok: false, reason: 'password', password: true, text: '' });
        var text = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
        var tables = el.querySelectorAll('table').length;
        if (el.tagName && el.tagName.toLowerCase() === 'table') tables += 1;
        return JSON.stringify({ ok: true, reason: '', password: false, text: text.slice(0, 2000), tables: tables });
      }
    };
    function announce() {
      try { webkit.messageHandlers.bananaShell.postMessage({ kind: 'frame', framePath: framePath() }); } catch (e) {}
    }
    document.addEventListener('DOMContentLoaded', announce);
    announce();
    """# + "\n})();\n"
}

func browserLog(_ line: String) {
    fputs(line + "\n", stdout)
    fflush(stdout)
}

/// WebKit keeps the message handler. This keeps the handler from keeping the page owner.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class BrowserRecordingSession: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    let storeID: UUID
    @Published private(set) var tape: BrowserTape?
    @Published private(set) var finished = false
    @Published private(set) var error: String?
    @Published private(set) var stepCount = 0
    @Published var address = ""
    @Published private(set) var pickingWatch = false
    @Published private(set) var watches: [BrowserWatch] = []
    @Published private(set) var pageURL: URL?
    var monitors = false
    private(set) var createdWebView = false
    private var builder = BrowserTapeBuilder()
    private var webView: WKWebView?
    private var scriptHandler: WeakScriptHandler?

    init(storeID: UUID) { self.storeID = storeID }

    func makeWebView() -> WKWebView {
        if let webView { return webView }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = BrowserAutomation.dataStore(for: storeID)
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: BrowserAutomation.recorderScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let handler = WeakScriptHandler(self)
        scriptHandler = handler
        content.add(handler, name: "bananaShell")
        configuration.userContentController = content
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        webView = view
        createdWebView = true
        view.underPageBackgroundColor = .white
        view.load(URLRequest(url: URL(string: "about:blank")!))
        return view
    }

    func go() {
        guard let url = BrowserAutomation.acceptedURL(address) else {
            error = "Enter an http or https address."
            return
        }
        address = url.absoluteString
        apply(.address(url))
        makeWebView().load(URLRequest(url: url))
    }

    func finish() {
        if monitors {
            guard builderHasPage else {
                error = "Open the page to watch."
                return
            }
            guard !watches.isEmpty else {
                error = "Choose at least one component before finishing."
                return
            }
        }
        apply(.finish)
    }

    private var builderHasPage: Bool { tape != nil || pageURL != nil }

    func beginWatchPick() {
        pickingWatch = true
        error = nil
    }

    func removeWatch(at index: Int) {
        guard watches.indices.contains(index) else { return }
        watches.remove(at: index)
        publishTape()
        markWatches()
    }

    func clearWatch() {
        pickingWatch = false
        watches = []
        publishTape()
    }

    func reset() {
        builder = BrowserTapeBuilder()
        tape = nil
        finished = false
        error = nil
        stepCount = 0
        address = ""
        pageURL = nil
        clearWatch()
        webView?.load(URLRequest(url: URL(string: "about:blank")!))
    }

    func stop() {
        guard let webView else { return }
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "bananaShell")
        webView.removeFromSuperview()
        self.webView = nil
        scriptHandler = nil
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String,
              let snapshot = ElementSnapshot(body) else { return }
        if pickingWatch, kind == "click" {
            if snapshot.sensitive {
                error = "Password fields cannot be watched."
                pickingWatch = false
                return
            }
            if let watch = BrowserWatch.make(from: snapshot) { watches.append(watch) }
            pickingWatch = false
            error = nil
            publishTape()
            markWatches()
            return
        }
        switch kind {
        case "click": apply(.click(snapshot))
        case "input": apply(.input(snapshot))
        case "blur": apply(.blur(snapshot))
        case "change": apply(.change(snapshot))
        case "press": apply(.press(snapshot, key: body["key"] as? String ?? ""))
        default: break
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url, let accepted = BrowserAutomation.acceptedURL(url.absoluteString) {
            address = accepted.absoluteString
            pageURL = accepted
        }
        markWatches()
    }

    private func markWatches() {
        guard monitors, let webView else { return }
        let specs = watches.map { $0.target.payload(action: "mark", text: "") }
        guard let data = try? JSONSerialization.data(withJSONObject: specs),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__bananaMark && window.__bananaMark(\(json))")
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }

    private func apply(_ event: BrowserRecordEvent) {
        builder.receive(event)
        publishTape()
    }

    private func publishTape() {
        tape = builder.tape
        if var tape {
            tape.watches = monitors ? watches : []
            self.tape = tape
        }
        finished = builder.finished
        if let builderError = builder.error { error = builderError }
        stepCount = builder.tape?.steps.count ?? 0
    }
}

enum BrowserRunner {
    @MainActor static func startIfRequested() {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--browser-run") else { return }
        guard index + 1 < arguments.count else {
            browserLog("bananaShell: missing browser automation.")
            exit(1)
        }
        let app = NSApplication.shared
        let controller = BrowserRunController(label: arguments[index + 1])
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        let menu = NSMenu()
        let edit = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "Edit")
        edit.submenu = submenu
        submenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        submenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        submenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(edit)
        app.mainMenu = menu
        app.run()
        exit(controller.exitStatus)
    }
}

/// Clicks in a page with real mouse events, the way a person would: move there,
/// rest a moment, press, release. The Mac's own pointer does not move.
@MainActor
final class BrowserPointer {
    enum Result { case clicked, unreachable, missing, password, closed }

    /// WebKit ignores hovering outside the key window, so a page that is not on
    /// screen gets a window that is never shown and always counts as key.
    private final class Stage: NSWindow {
        override var isKeyWindow: Bool { true }
    }

    private struct Spot: Decodable { var reason: String; var x: Double?; var y: Double? }

    private weak var webView: WKWebView?
    private var stage: Stage?
    private var position: CGPoint?
    private let isClosed: () -> Bool

    init(webView: WKWebView, isClosed: @escaping () -> Bool = { false }) {
        self.webView = webView
        self.isClosed = isClosed
    }

    /// `unreachable` means the element is there, but the mouse cannot get to it
    /// (covered, hidden or disabled) or should not (a native menu would open).
    func click(_ target: ElementTarget, wait: TimeInterval = 15, reachWait: TimeInterval = 5) async -> Result {
        let deadline = Date().addingTimeInterval(wait)
        var reachDeadline: Date?
        let aim = CGPoint(x: .random(in: 0.3...0.7), y: .random(in: 0.3...0.7))
        while Date() < deadline && !isClosed() {
            let spot = await locate(target, aim: aim)
            switch spot?.reason {
            case "password": return .password
            case "script": return .unreachable
            case "ok", "hover", "blocked":
                if let reachDeadline, Date() >= reachDeadline { return .unreachable }
                if reachDeadline == nil { reachDeadline = Date().addingTimeInterval(reachWait) }
                guard let point = spot?.point else { break }
                await move(to: point)
                await rest(80...250)
                guard !isClosed() else { return .closed }
                // The page may have moved, or a menu may have opened, meanwhile.
                guard spot?.reason == "ok", let now = await locate(target, aim: aim), now.reason == "ok",
                      let settled = now.point, abs(settled.x - point.x) < 2, abs(settled.y - point.y) < 2 else { continue }
                await press(at: point)
                return .clicked
            default: break
            }
            await rest(200...200)
        }
        return isClosed() ? .closed : .missing
    }

    private func locate(_ target: ElementTarget, aim: CGPoint) async -> (reason: String, point: CGPoint?)? {
        var spec = target.payload(action: "click", text: "")
        spec["fx"] = aim.x
        spec["fy"] = aim.y
        guard let webView, let data = try? JSONSerialization.data(withJSONObject: spec),
              let value = try? await webView.callAsyncJavaScript("return window.__bananaReplay.locate(JSON.parse(payload));",
                  arguments: ["payload": String(decoding: data, as: UTF8.self)], in: nil, contentWorld: .page) as? String,
              let spot = try? JSONDecoder().decode(Spot.self, from: Data(value.utf8)) else { return nil }
        guard let x = spot.x, let y = spot.y else { return (spot.reason, nil) }
        return (spot.reason, CGPoint(x: x, y: y))
    }

    /// Glides along a slight curve, slower at both ends.
    private func move(to end: CGPoint) async {
        guard let webView else { return }
        let bounds = webView.bounds
        let start = position ?? CGPoint(x: bounds.width * .random(in: 0.2...0.8), y: bounds.height * .random(in: 0.2...0.8))
        let dx = end.x - start.x, dy = end.y - start.y
        let bend = CGFloat.random(in: -0.15...0.15)
        let middle = CGPoint(x: start.x + dx / 2 - dy * bend, y: start.y + dy / 2 + dx * bend)
        let steps = max(1, min(40, Int(hypot(dx, dy) / 15) + 4))
        for step in 1...steps {
            guard !isClosed() else { return }
            let linear = CGFloat(step) / CGFloat(steps)
            let t = linear * linear * (3 - 2 * linear)
            send(.mouseMoved, at: CGPoint(x: (1 - t) * (1 - t) * start.x + 2 * (1 - t) * t * middle.x + t * t * end.x,
                                          y: (1 - t) * (1 - t) * start.y + 2 * (1 - t) * t * middle.y + t * t * end.y))
            await rest(12...20)
        }
        position = end
    }

    private func press(at point: CGPoint) async {
        guard let window = webView?.window else { return }
        // The click must not take the keyboard from a terminal in the same window.
        let responder = window.firstResponder
        send(.leftMouseDown, at: point)
        await rest(60...140)
        send(.leftMouseUp, at: point)
        await rest(50...50)
        if window !== stage, window.firstResponder !== responder, let responder { window.makeFirstResponder(responder) }
    }

    private func rest(_ milliseconds: ClosedRange<Int>) async {
        try? await Task.sleep(nanoseconds: UInt64(Int.random(in: milliseconds)) * 1_000_000)
    }

    private func send(_ type: NSEvent.EventType, at point: CGPoint) {
        guard let webView else { return }
        if webView.window == nil { putOnStage(webView) }
        guard let window = webView.window else { return }
        let local = NSPoint(x: point.x, y: webView.isFlipped ? point.y : webView.bounds.height - point.y)
        guard let event = NSEvent.mouseEvent(with: type, location: webView.convert(local, to: nil), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1,
                                             pressure: type == .leftMouseDown ? 1 : 0) else { return }
        switch type {
        case .leftMouseDown: webView.mouseDown(with: event)
        case .leftMouseUp: webView.mouseUp(with: event)
        default:
            // WebKit follows the mouse through its tracking area, not the view.
            let moved = #selector(NSResponder.mouseMoved(with:))
            let owner = webView.trackingAreas.first { $0.options.contains(.mouseMoved) }?.owner as? NSObject
            if let owner, owner.responds(to: moved) { owner.perform(moved, with: event) } else { webView.mouseMoved(with: event) }
        }
    }

    /// The Live run area takes the page back when it is shown.
    private func putOnStage(_ webView: WKWebView) {
        let stage = self.stage ?? {
            let window = Stage(contentRect: webView.bounds, styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.isExcludedFromWindowsMenu = true
            return window
        }()
        self.stage = stage
        webView.removeFromSuperview()
        stage.contentView?.addSubview(webView)
        webView.updateTrackingAreas()
    }
}

@MainActor
final class BrowserRunController: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let label: String
    var exitStatus: Int32 = 1
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private var window: NSWindow?
    private var webView: WKWebView?
    private var frames: [String: WKFrameInfo] = [:]
    private var navigationCount = 0
    private var pointer: BrowserPointer?
    private var scriptHandler: WeakScriptHandler?
    private var loadFinish: ((Bool) -> Void)?
    private var closeWaiter: (() -> Void)?
    private var closed = false
    private var name = "Browser automation"

    init(label: String) { self.label = label }

    private var logURL: URL?
    var onFinish: ((Int32) -> Void)?

    func start(logURL: URL) -> WKWebView? {
        self.logURL = logURL
        guard let id = BrowserAutomation.jobID(label: label) else {
            note("bananaShell: invalid browser automation.")
            onFinish?(1)
            return nil
        }
        let tape: BrowserTape
        do { tape = try BrowserAutomation.loadTape(home: home, label: label) }
        catch {
            note("bananaShell: this browser recording could not be read.")
            onFinish?(1)
            return nil
        }
        name = BrowserAutomation.jobName(home: home, label: label)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = BrowserAutomation.dataStore(for: id)
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: BrowserAutomation.replayScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let handler = WeakScriptHandler(self)
        scriptHandler = handler
        content.add(handler, name: "bananaShell")
        configuration.userContentController = content
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 640), configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.underPageBackgroundColor = .white
        self.webView = view
        pointer = BrowserPointer(webView: view) { [weak self] in self?.closed ?? true }
        let present = BrowserAutomation.presentURL(home: home, label: label)
        let focus = FileManager.default.fileExists(atPath: present.path)
        try? FileManager.default.removeItem(at: present)
        if focus { showWindow() }
        Task { @MainActor in
            let status = await self.run(tape)
            self.exitStatus = status
            self.onFinish?(status)
        }
        return view
    }

    func stop() {
        closed = true
        let finish = loadFinish
        loadFinish = nil
        finish?(false)
        closeWaiter?()
        closeWaiter = nil
        webView?.stopLoading()
    }

    /// Drops the page after the run has stopped, so the cookie store can be removed.
    func tearDown() {
        stop()
        pointer = nil
        frames.removeAll()
        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            let content = webView.configuration.userContentController
            content.removeScriptMessageHandler(forName: "bananaShell")
            content.removeAllUserScripts()
            webView.removeFromSuperview()
        }
        webView = nil
        scriptHandler = nil
    }

    private func note(_ line: String) {
        browserLog(line)
        guard let logURL else { return }
        let data = Data((line + "\n").utf8)
        if FileManager.default.fileExists(atPath: logURL.path), let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: logURL)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["kind"] as? String == "frame" else { return }
        let path = (body["framePath"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? Int) } ?? []
        frames[path.map(String.init).joined(separator: ".")] = message.frameInfo
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.targetFrame?.isMainFrame == true, let scheme = navigationAction.request.url?.scheme?.lowercased(),
           scheme != "http", scheme != "https", scheme != "about" {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        navigationCount += 1
        frames.removeAll()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationCount = max(0, navigationCount - 1)
        let finish = loadFinish
        loadFinish = nil
        finish?(true)
    }

    private func markWatches(_ watches: [BrowserWatch]) {
        guard let webView, !watches.isEmpty else { return }
        let specs = watches.map { $0.target.payload(action: "mark", text: "") }
        guard let data = try? JSONSerialization.data(withJSONObject: specs),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__bananaMark && window.__bananaMark(\(json))")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationCount = max(0, navigationCount - 1)
        let finish = loadFinish
        loadFinish = nil
        finish?(false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationCount = max(0, navigationCount - 1)
        if (error as NSError).code == NSURLErrorCancelled { return }
        let finish = loadFinish
        loadFinish = nil
        finish?(false)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }

    private func run(_ tape: BrowserTape) async -> Int32 {
        guard await load(tape.startURL) else {
            note("Could not open " + tape.startURL.absoluteString)
            return closed ? 1 : 1
        }
        note("Opened " + tape.startURL.absoluteString)
        if let status = await replay(tape) { return status }
        if tape.isMonitor {
            let page = webView?.url.flatMap { BrowserAutomation.acceptedURL($0.absoluteString) } ?? tape.startURL
            return await watchLoop(tape.watches, start: page)
        }
        return 0
    }

    private func replay(_ tape: BrowserTape) async -> Int32? {
        var clickDelay: Int?
        for (index, step) in tape.steps.enumerated() {
            if closed { return 1 }
            window?.title = "\(name) · \(index + 1)/\(tape.steps.count)"
            if case .navigate(let url) = step {
                guard await load(url) else {
                    note("Could not open " + url.absoluteString)
                    return 1
                }
                note(step.logLine)
                continue
            }
            if case .click = step {
                let delay = BrowserTape.clickDelay(after: clickDelay)
                clickDelay = delay
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000)
                if closed { return 1 }
            }
            switch await perform(step) {
            case .done:
                note(step.logLine)
                await settle()
            case .password:
                note("Sign-in expired")
                return await signIn()
            case .missing, .closed:
                note("Could not find \(step.target?.label ?? "step") (step \(index + 1))")
                return 1
            }
        }
        return nil
    }

    private enum Outcome { case done, missing, password, closed }
    private enum StableRead { case snapshot(BrowserSnapshot), password, closed }

    private var noticeNonce: String?

    private func watchLoop(_ watches: [BrowserWatch], start: URL) async -> Int32 {
        window?.title = name + " · Watching"
        let tape = (try? BrowserAutomation.loadTape(home: home, label: label)) ?? BrowserTape(startURL: start)
        note("Watching every " + tape.watchIntervalTitle)
        var loaded = true
        while !closed {
            if !loaded {
                if let choice = await waitForNotice() {
                    if choice == "Stop" {
                        clearNotice()
                        return 0
                    }
                    if choice == "Open" {
                        clearNotice()
                        showWindow()
                    }
                }
                if closed { break }
                guard await load(start) else {
                    note("Could not reload " + start.absoluteString)
                    loaded = false
                    continue
                }
            }
            loaded = false
            await settle()
            markWatches(watches)
            var latest: [BrowserSnapshot] = []
            var stopped: Int32?
            for watch in watches {
                switch await readStable(watch) {
                case .snapshot(let snapshot):
                    latest.append(snapshot)
                case .password:
                    note("Sign-in expired")
                    clearNotice()
                    stopped = await signIn()
                case .closed:
                    stopped = 0
                }
                if stopped != nil { break }
            }
            if let stopped { return stopped }
            let previous = BrowserAutomation.loadSnapshots(home: home, label: label)
            let baseline = previous == nil || previous?.count != latest.count
            var notes: [String] = []
            if !baseline, let previous {
                for (index, snapshot) in latest.enumerated() {
                    if let note = BrowserAutomation.notice(label: watches[index].label, previous: previous[index], current: snapshot) {
                        notes.append(note)
                    }
                }
            }
            do { try BrowserAutomation.saveSnapshots(latest, home: home, label: label) }
            catch { note("Could not save the watch snapshot.") }
            if baseline {
                note("Baseline saved")
            } else if !notes.isEmpty {
                let message = notes.joined(separator: " ")
                note(message)
                notify(message)
            }
        }
        clearNotice()
        return 0
    }

    private func readStable(_ watch: BrowserWatch) async -> StableRead {
        let deadline = Date().addingTimeInterval(15)
        let frameKey = watch.framePath.map(String.init).joined(separator: ".")
        var latest: BrowserSnapshot?
        var stableSince: Date?
        while Date() < deadline && !closed {
            if !watch.framePath.isEmpty, frames[frameKey] == nil {
                try? await Task.sleep(nanoseconds: 200_000_000)
                continue
            }
            do {
                if let result = try await read(watch) {
                    if result.password || result.reason == "password" { return .password }
                    if result.ok {
                        let snapshot = BrowserSnapshot.normalized(text: result.text, tables: result.tables)
                        if latest == snapshot {
                            stableSince = stableSince ?? Date()
                            if Date().timeIntervalSince(stableSince!) >= 1 { return .snapshot(snapshot) }
                        } else {
                            latest = snapshot
                            stableSince = Date()
                        }
                    }
                }
            } catch {}
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        if closed { return .closed }
        guard let latest else { return .snapshot(.absent) }
        return .snapshot(latest)
    }

    private func waitForNotice() async -> String? {
        // Read again each time, so an edited interval applies to a running monitor.
        let interval = (try? BrowserAutomation.loadTape(home: home, label: label).randomWatchInterval()) ?? 5
        let deadline = Date().addingTimeInterval(interval)
        while Date() < deadline && !closed {
            if let choice = noticeChoice() { return choice }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return noticeChoice()
    }

    private func notify(_ question: String) {
        clearNotice()
        let nonce = "\(ProcessInfo.processInfo.processIdentifier)-\(Int(Date().timeIntervalSince1970 * 1000))"
        let pending = BrowserAutomation.pendingURL(home: home, label: label)
        let body = nonce + "\n0\nOpen/Stop\n" + question
        let temporary = pending.appendingPathExtension("tmp")
        do {
            try FileManager.default.createDirectory(at: pending.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(body.utf8).write(to: temporary, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            if FileManager.default.fileExists(atPath: pending.path) { try FileManager.default.removeItem(at: pending) }
            try FileManager.default.moveItem(at: temporary, to: pending)
            noticeNonce = nonce
        } catch { return }
        pingApp()
    }

    private func noticeChoice() -> String? {
        guard let noticeNonce else { return nil }
        let reply = BrowserAutomation.replyURL(home: home, label: label, nonce: noticeNonce)
        guard let text = try? String(contentsOf: reply, encoding: .utf8) else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func clearNotice() {
        let pending = BrowserAutomation.pendingURL(home: home, label: label)
        try? FileManager.default.removeItem(at: pending)
        if let noticeNonce {
            try? FileManager.default.removeItem(at: BrowserAutomation.replyURL(home: home, label: label, nonce: noticeNonce))
        }
        noticeNonce = nil
    }

    private func showWindow() {
        guard !closed, let id = BrowserAutomation.jobID(label: label) else { return }
        NotificationCenter.default.post(name: .bananaOpenAutomation, object: id)
    }

    private func pingApp() {
        let appPath = home.appendingPathComponent("Library/Application Support/bananaShell/app-path")
        if let app = try? String(contentsOf: appPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !app.isEmpty {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            task.arguments = ["-g", "-a", app, "--args", "--automation-notification"]
            try? task.run()
        }
    }

    private struct WatchResult { var ok: Bool; var reason: String; var password: Bool; var text: String; var tables: Int }

    private func read(_ watch: BrowserWatch) async throws -> WatchResult? {
        guard let webView,
              let payload = String(data: try JSONSerialization.data(withJSONObject: watch.target.payload(action: "read", text: "")), encoding: .utf8) else { return nil }
        let frame = watch.framePath.isEmpty ? nil : frames[watch.framePath.map(String.init).joined(separator: ".")]
        let value = try await webView.callAsyncJavaScript(
            "return window.__bananaWatch.read(JSON.parse(payload));",
            arguments: ["payload": payload], in: frame, contentWorld: .page)
        guard let parsed = parse(value) else { return nil }
        let object: [String: Any]
        if let raw = value as? String, let data = raw.data(using: .utf8),
           let parsedObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            object = parsedObject
        } else if let parsedObject = value as? [String: Any] {
            object = parsedObject
        } else {
            object = [:]
        }
        let tables = (object["tables"] as? NSNumber)?.intValue ?? (object["tables"] as? Int) ?? 0
        return WatchResult(ok: parsed.ok, reason: parsed.reason, password: parsed.password,
                           text: object["text"] as? String ?? "", tables: tables)
    }

    private func perform(_ step: BrowserStep) async -> Outcome {
        guard let target = step.target else { return .missing }
        // Inside a frame the point on screen is not known, so the script clicks there.
        if case .click = step, target.framePath.isEmpty, let pointer {
            switch await pointer.click(target) {
            case .clicked: return .done
            case .missing: return .missing
            case .password: return .password
            case .closed: return .closed
            case .unreachable: break // The script clicks it, as it does in frames.
            }
        }
        let deadline = Date().addingTimeInterval(15)
        let frameKey = target.framePath.map(String.init).joined(separator: ".")
        while Date() < deadline && !closed {
            if !target.framePath.isEmpty, frames[frameKey] == nil {
                try? await Task.sleep(nanoseconds: 200_000_000)
                continue
            }
            do {
                if let result = try await evaluate(step) {
                    if result.ok { return .done }
                    if result.password || result.reason == "password" { return .password }
                }
            } catch {}
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return closed ? .closed : .missing
    }

    private struct ActResult { var ok: Bool; var reason: String; var password: Bool }

    private func evaluate(_ step: BrowserStep) async throws -> ActResult? {
        guard let webView, let target = step.target,
              let payload = String(data: try JSONSerialization.data(withJSONObject: target.payload(action: action(step), text: text(step))), encoding: .utf8) else { return nil }
        let frame = target.framePath.isEmpty ? nil : frames[target.framePath.map(String.init).joined(separator: ".")]
        let value = try await webView.callAsyncJavaScript(
            "return window.__bananaReplay.act(JSON.parse(payload));",
            arguments: ["payload": payload], in: frame, contentWorld: .page)
        return parse(value)
    }

    private func action(_ step: BrowserStep) -> String {
        switch step {
        case .navigate: return "navigate"
        case .click: return "click"
        case .fill: return "fill"
        case .select: return "select"
        case .press: return "press"
        }
    }

    private func text(_ step: BrowserStep) -> String {
        switch step {
        case .fill(_, let text), .select(_, let text), .press(_, let text): return text
        default: return ""
        }
    }

    private func parse(_ value: Any?) -> ActResult? {
        guard let value else { return nil }
        let object: [String: Any]
        if let text = value as? String, let data = text.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { object = parsed }
        else if let parsed = value as? [String: Any] { object = parsed }
        else { return nil }
        func flag(_ key: String) -> Bool {
            if let value = object[key] as? Bool { return value }
            if let value = object[key] as? NSNumber { return value.boolValue }
            return false
        }
        return ActResult(ok: flag("ok"), reason: object["reason"] as? String ?? "", password: flag("password"))
    }

    private final class LoadGate {
        var resume: ((Bool) -> Void)?
        func finish(_ ok: Bool) {
            let resume = self.resume
            self.resume = nil
            resume?(ok)
        }
    }

    private func load(_ url: URL) async -> Bool {
        guard let webView, !closed else { return false }
        let gate = LoadGate()
        return await withCheckedContinuation { continuation in
            gate.resume = { continuation.resume(returning: $0) }
            loadFinish = { gate.finish($0) }
            webView.load(URLRequest(url: url))
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                gate.finish(false)
            }
        }
    }

    private func settle() async {
        try? await Task.sleep(nanoseconds: 250_000_000)
        let deadline = Date().addingTimeInterval(15)
        while navigationCount > 0 && Date() < deadline && !closed {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func signIn() async -> Int32 {
        await prompt("Sign in again. The password was not saved.", status: 77)
    }

    private func prompt(_ question: String, status: Int32 = 0) async -> Int32 {
        let nonce = "\(ProcessInfo.processInfo.processIdentifier)-\(Int(Date().timeIntervalSince1970 * 1000))"
        let pending = BrowserAutomation.pendingURL(home: home, label: label)
        let reply = BrowserAutomation.replyURL(home: home, label: label, nonce: nonce)
        let body = nonce + "\n0\nOpen/Stop\n" + question
        let temporary = pending.appendingPathExtension("tmp")
        do {
            try FileManager.default.createDirectory(at: pending.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(body.utf8).write(to: temporary, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            if FileManager.default.fileExists(atPath: pending.path) { try FileManager.default.removeItem(at: pending) }
            try FileManager.default.moveItem(at: temporary, to: pending)
        } catch { return 77 }
        pingApp()
        var choice = "Stop"
        while !closed {
            if let text = try? String(contentsOf: reply, encoding: .utf8) {
                choice = text.trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        try? FileManager.default.removeItem(at: pending)
        try? FileManager.default.removeItem(at: reply)
        if choice == "Open", !closed { showWindow() }
        return status
    }
}

extension Notification.Name {
    static let bananaOpenAutomation = Notification.Name("bananaOpenAutomation")
}

@MainActor
final class BrowserRunHost {
    static let shared = BrowserRunHost()
    private var controllers: [String: BrowserRunController] = [:]
    private var views: [String: WKWebView] = [:]
    private var storesToRemove: [String: UUID] = [:]
    private let home = FileManager.default.homeDirectoryForCurrentUser

    func webView(for label: String) -> WKWebView? { views[label] }

    func isStopping(_ label: String) -> Bool {
        storesToRemove[label] != nil || controllers[label] != nil
    }

    func poll() {
        let folder = BrowserAutomation.recordingsDirectory(home: home)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let requested = Set(names.filter { $0.hasSuffix(".run") }.map { String($0.dropLast(4)) })
        for label in requested where controllers[label] == nil { start(label) }
        for label in Array(controllers.keys) where !requested.contains(label) { stop(label) }
    }

    func stop(_ label: String, removeStore id: UUID? = nil) {
        if let id { storesToRemove[label] = id }
        controllers[label]?.stop()
        if let view = views[label] {
            view.stopLoading()
            view.navigationDelegate = nil
            view.uiDelegate = nil
            view.removeFromSuperview()
        }
        views[label] = nil
        if controllers[label] == nil { finish(label) }
    }

    private func start(_ label: String) {
        let controller = BrowserRunController(label: label)
        let log = home.appendingPathComponent("Library/Logs/bananaShell").appendingPathComponent(label + ".log")
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        controller.onFinish = { [weak self] _ in self?.finish(label) }
        guard let view = controller.start(logURL: log) else {
            finish(label)
            return
        }
        controllers[label] = controller
        views[label] = view
    }

    private func finish(_ label: String) {
        controllers[label]?.tearDown()
        controllers[label] = nil
        views[label] = nil
        try? FileManager.default.removeItem(at: BrowserAutomation.runRequestURL(home: home, label: label))
        if let id = storesToRemove.removeValue(forKey: label) {
            // The run task still holds the controller until this turn ends.
            DispatchQueue.main.async { BrowserAutomation.removeDataStore(for: id) }
        }
    }
}
