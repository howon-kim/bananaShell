import AppKit
import SwiftUI

extension APIKeyStore {
    /// The keys this copy of the app works with. A separate profile keeps its own.
    static let app = APIKeyStore(namespace: "local.bananaShell.api-keys" + PersistentTerminal.profileSuffix)
}

/// Shows what `banana` commands ask for, one at a time, on the window of the terminal that asked.
@MainActor
final class CommandRequests {
    /// The window holding a terminal, or the one in use.
    var window: (UUID?) -> NSWindow? = { _ in nil }
    private let store = APIKeyStore.app
    private var server: BananaCommandServer?
    private var asking = false

    func start() {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/bananaShell/commands" + PersistentTerminal.profileSuffix + ".sock").path
        let server = BananaCommandServer(path: path) { [weak self] envelope in
            await self?.answer(envelope) ?? .failed("bananaShell is closing.")
        }
        do {
            try server.start()
            self.server = server
        } catch { NSLog("The banana command is unavailable: %@", error.localizedDescription) }
    }

    func stop() { server?.stop(); server = nil }

    private func answer(_ envelope: BananaCommand.Envelope) async -> BananaCommand.Reply {
        do {
            switch envelope.request {
            case .listKeys:
                return .keys(try await records().map { .init(name: $0.name, service: $0.service, kind: $0.kind) })
            case .addKey(let name, let service, let link, let file, let variable):
                var draft = APIKeyDraft(name: name, service: service, link: link)
                if let file { try Self.fill(&draft, from: file, variable: variable) }
                return try await add(draft, from: envelope.terminal)
            case .useKey(let name, let variable, let command):
                return try await use(name, variable: variable, command: command, envelope: envelope)
            }
        } catch { return .failed(error.localizedDescription) }
    }

    private func records() async throws -> [APIKeyRecord] {
        let store = store
        return try await Task.detached(priority: .userInitiated) { try store.list() }.value
    }

    /// Reads the value here, so it never passes through the program that asked.
    private static func fill(_ draft: inout APIKeyDraft, from path: String, variable: String?) throws {
        let url = URL(fileURLWithPath: path)
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw BananaCommand.Failure("“\(path)” could not be read.") }
        defer { try? handle.close() }
        let limit = 1_048_576
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit, let text = String(data: data, encoding: .utf8) else {
            throw BananaCommand.Failure("“\(url.lastPathComponent)” is empty, too large or not a text file.")
        }
        if let variable {
            let values = BananaCommand.variables(in: text)
            guard let value = values[variable], !value.isEmpty else {
                let others = values.filter { !$0.value.isEmpty }.keys.sorted().joined(separator: ", ")
                throw BananaCommand.Failure("“\(url.lastPathComponent)” has no value for \(variable)." + (others.isEmpty ? "" : " It has: " + others + "."))
            }
            draft.secret = value
            draft.source = variable + " in " + url.lastPathComponent
            if draft.name.isEmpty { draft.name = variable }
        } else {
            guard let key = PrivateKeyFile.normalized(text) else {
                throw BananaCommand.Failure("Add --var VARIABLE to choose what to save from “\(url.lastPathComponent)”.")
            }
            draft.secret = key
            draft.source = url.lastPathComponent
            draft.keyID = PrivateKeyFile.keyID(inFilename: url.lastPathComponent) ?? ""
            if draft.name.isEmpty { draft.name = url.deletingPathExtension().lastPathComponent }
        }
    }

    private func add(_ draft: APIKeyDraft, from terminal: UUID?) async throws -> BananaCommand.Reply {
        // Stays open if the command goes away: the user may be halfway through.
        let id: UUID? = try await present(from: terminal, cancellable: false) { store, finish in
            var savedID: UUID?
            return APIKeyEditor(draft: draft, store: store, close: { finish(savedID) }, saved: { savedID = $0 })
        }
        guard let id else { return .failed("The key was not saved: the user cancelled.") }
        NotificationCenter.default.post(name: .apiKeysChanged, object: nil)
        let name = (try? await records())?.first { $0.id == id }?.name ?? draft.name
        return .done("Saved “\(name)” in the Keychain.")
    }

    private func use(_ name: String, variable: String, command: [String], envelope: BananaCommand.Envelope) async throws -> BananaCommand.Reply {
        let records = try await records()
        let matches = records.filter { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
        guard let key = matches.first else {
            throw BananaCommand.Failure("No saved key is named “\(name)”. Run “banana keys list” to see them.")
        }
        guard matches.count == 1 else {
            throw BananaCommand.Failure("\(matches.count) saved keys are named “\(name)”. Rename one in bananaShell first.")
        }
        let allowed: Bool? = try await present(from: envelope.terminal, cancellable: true) { _, finish in
            KeyUseRequestView(key: key, variable: variable, command: BananaCommand.display(command),
                              directory: BananaCommand.display([(envelope.directory as NSString).abbreviatingWithTildeInPath]),
                              answer: { finish($0) })
        }
        guard allowed == true, !Task.isCancelled else { return .failed("The user did not allow this, so nothing was run.") }
        let store = store
        let secret = try await Task.detached(priority: .userInitiated) { try store.secret(for: key.id) }.value
        KeyDates.accessed(key.id.uuidString)
        return .secret(secret)
    }

    /// Shows a sheet and waits for its answer; nil when it was cancelled.
    private func present<Answer, Content: View>(from terminal: UUID?, cancellable: Bool,
                                                _ content: (APIKeyStore, @escaping (Answer?) -> Void) -> Content) async throws -> Answer? {
        guard !asking else { throw BananaCommand.Failure("bananaShell is already showing another request. Answer it first.") }
        guard let parent = window(terminal) else { throw BananaCommand.Failure("bananaShell has no open window.") }
        asking = true
        defer { asking = false }
        let request = PendingRequest<Answer>()
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: ThemedRoot(content: content(store) { request.finish($0) })))
        sheet.styleMask = [.titled, .fullSizeContentView]
        sheet.titleVisibility = .hidden
        sheet.titlebarAppearsTransparent = true
        sheet.appearance = parent.appearance
        if parent.isMiniaturized { parent.deminiaturize(nil) }
        parent.makeKeyAndOrderFront(nil)
        // Don't take over from another app; bounce in the Dock instead.
        if !NSApp.isActive { NSApp.requestUserAttention(.criticalRequest) }
        parent.beginSheet(sheet, completionHandler: nil)
        let answer = await withTaskCancellationHandler {
            await withCheckedContinuation { request.wait($0) }
        } onCancel: {
            if cancellable { Task { @MainActor in request.finish(nil) } }
        }
        parent.endSheet(sheet)
        return answer
    }
}

/// Resumes once, whichever of the answer and the wait comes first.
@MainActor
private final class PendingRequest<Answer> {
    private var continuation: CheckedContinuation<Answer?, Never>?
    private var answer: Answer??

    func wait(_ continuation: CheckedContinuation<Answer?, Never>) {
        if let answer { continuation.resume(returning: answer) } else { self.continuation = continuation }
    }

    func finish(_ value: Answer?) {
        guard answer == nil else { return }
        answer = .some(value)
        continuation?.resume(returning: value)
        continuation = nil
    }
}

/// Asks whether one command may have one key. Return and Escape both refuse, so typing
/// in the terminal as the sheet appears can't allow it.
struct KeyUseRequestView: View {
    let key: APIKeyRecord
    let variable: String
    let command: String
    let directory: String
    let answer: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                APIKeyMark(size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Allow a command to use “\(key.name)”?").bananaTypography(.sectionTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("It can read the key's value. Allow only a command you expect.")
                        .bananaTypography(.secondary).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 24).padding(.vertical, 18)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                row("Command") {
                    ScrollView {
                        code(command).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: command.count > 60 ? 110 : 22)
                }
                row("Folder") { code(directory) }
                row("Given as") { code(variable) }
            }.padding(16).settingsSurface().padding(24)
            Divider()
            HStack {
                Spacer()
                Button("Allow Once") { answer(true) }
                Button("Don't Allow") { answer(false) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.controlSize(.large).padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 520)
        .onExitCommand { answer(false) }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).bananaTypography(.caption).foregroundStyle(.secondary)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func code(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Font(terminalFont(size: 13)))
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
