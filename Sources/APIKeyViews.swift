import BananaUI
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension APIKeyRecord {
    var kind: String { privateKey == nil ? "API key" : ".p8 private key" }
}

struct APIKeyMark: View {
    var size: CGFloat = 34
    var body: some View {
        Image(systemName: "curlybraces")
            .font(.system(size: size * 0.43, weight: .medium)).foregroundStyle(Color.accentColor)
            .frame(width: size, height: size)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: SurfaceRadius.tile))
            .accessibilityHidden(true)
    }
}

/// What a new key's window starts with when a program in a terminal asked for it.
struct APIKeyDraft {
    var name = ""
    var service = ""
    var link = ""
    var secret = ""
    /// Where the value came from, shown instead of the value.
    var source: String?
    var keyID = ""
}

extension Notification.Name {
    /// Posted when a key is saved outside the Keys page.
    static let apiKeysChanged = Notification.Name("bananaShell.apiKeysChanged")
}

struct APIKeyEditor: View {
    private enum Field: Hashable { case name, service, link, secret, keyID, issuerID }
    @Environment(\.dismiss) private var dismiss
    let record: APIKeyRecord?
    let store: APIKeyStore
    let saved: (UUID) -> Void
    private let requested: Bool
    private let close: (() -> Void)?
    @State private var name: String
    @State private var service: String
    @State private var link: String
    @State private var secret = ""
    @State private var filename: String?
    @State private var keyID: String
    @State private var issuerID: String
    @State private var dropping = false
    @State private var saving = false
    @State private var failure: String?
    @FocusState private var focus: Field?

    /// `close` is for a window that SwiftUI did not present.
    init(record: APIKeyRecord? = nil, draft: APIKeyDraft? = nil, store: APIKeyStore, close: (() -> Void)? = nil, saved: @escaping (UUID) -> Void) {
        self.record = record; self.store = store; self.saved = saved; self.close = close
        requested = draft != nil
        _name = State(initialValue: record?.name ?? draft?.name ?? "")
        _service = State(initialValue: record?.service ?? draft?.service ?? "")
        _link = State(initialValue: record?.link?.absoluteString ?? draft?.link ?? "")
        _secret = State(initialValue: draft?.secret ?? "")
        _filename = State(initialValue: draft?.source)
        _keyID = State(initialValue: record?.privateKey?.keyID ?? draft?.keyID ?? "")
        _issuerID = State(initialValue: record?.privateKey?.issuerID ?? "")
    }

    private func finish() { if let close { close() } else { dismiss() } }

    private var isPrivateKey: Bool {
        secret.isEmpty ? record?.privateKey != nil : PrivateKeyFile.looksLikePEM(secret)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                APIKeyMark(size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(record == nil ? "Add API key" : "Edit API key").bananaTypography(.sectionTitle)
                    Text(requested ? "Requested in a terminal. Stored in macOS Keychain." : "Stored securely in macOS Keychain.").bananaTypography(.secondary).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.horizontal, 24).padding(.vertical, 18)
            Divider()
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Details").settingsSectionTitle()
                    VStack(alignment: .leading, spacing: 14) {
                        field("Name") {
                            TextField("e.g. Work API", text: $name).focused($focus, equals: .name)
                                .accessibilityLabel("API key name")
                        }
                        field("Service · Optional") {
                            TextField("e.g. OpenAI, GitHub, or a custom service", text: $service).focused($focus, equals: .service)
                                .accessibilityLabel("API key service")
                        }
                        field("Related link · Optional") {
                            TextField("https://… · dashboard or API documentation", text: $link).focused($focus, equals: .link)
                                .accessibilityLabel("API key related link")
                        }
                    }.padding(16).settingsSurface()
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("API key").settingsSectionTitle()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            if let filename {
                                Image(systemName: "doc.text").foregroundStyle(Color.accentColor).accessibilityHidden(true)
                                Text(verbatim: filename).lineLimit(1).truncationMode(.middle)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                PanelActionButton(symbol: "xmark", title: "Remove " + filename) { self.filename = nil; secret = "" }
                            } else {
                                SecureField(record == nil ? "Paste the API key" : "New key · leave empty to keep current", text: $secret)
                                    .textFieldStyle(.roundedBorder).controlSize(.large).focused($focus, equals: .secret)
                                    .accessibilityLabel("API key value").privacySensitive()
                                    .onChange(of: secret) { value in
                                        // A file dropped on the field itself arrives as its path.
                                        if value.hasPrefix("/"), value.hasSuffix(".p8") { secret = ""; load(URL(fileURLWithPath: value)) }
                                    }
                            }
                            Button("Choose File…", action: chooseFile).controlSize(.large)
                                .help("Choose a .p8 private key")
                        }
                        Text(record == nil ? "Paste a key, or choose or drop a .p8 file." : "Leave empty to keep the saved key. Enter a new value or choose a .p8 file to replace it.")
                            .bananaTypography(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if isPrivateKey {
                            HStack(alignment: .top, spacing: 14) {
                                field("Key ID · Optional") {
                                    TextField("e.g. ABC123DEFG", text: $keyID).focused($focus, equals: .keyID)
                                        .accessibilityLabel("Key ID")
                                }.frame(width: 160)
                                field("Issuer ID · Optional") {
                                    TextField("App Store Connect issuer, or team ID", text: $issuerID).focused($focus, equals: .issuerID)
                                        .accessibilityLabel("Issuer ID")
                                }
                            }.padding(.top, 8)
                        }
                    }.padding(16).settingsSurface()
                        .overlay(RoundedRectangle(cornerRadius: SurfaceRadius.tile)
                            .strokeBorder(Color.accentColor, lineWidth: 2).opacity(dropping ? 1 : 0))
                }
                if let failure { Text(failure).bananaTypography(.secondary).foregroundStyle(.red).textSelection(.enabled) }
            }.padding(24).disabled(saving)
            Divider()
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { finish() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button(saving ? "Saving…" : "Save API Key", action: save)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (record == nil && secret.isEmpty))
            }.padding(.horizontal, 24).padding(.vertical, 16)
        }.frame(width: 520)
         .interactiveDismissDisabled(saving)
         .onAppear { focus = requested && !name.isEmpty && secret.isEmpty ? .secret : .name }
         .onDisappear { secret = "" }
         .dropDestination(for: URL.self) { urls, _ in
             guard !saving, let url = urls.first, url.isFileURL else { return false }
             load(url)
             return true
         } isTargeted: { dropping = $0 }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).bananaTypography(.caption)
            content().textFieldStyle(.roundedBorder).controlSize(.large)
        }
    }

    private func chooseFile() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = ["p8", "pem", "key"].compactMap { UTType(filenameExtension: $0) }
        picker.canChooseDirectories = false
        picker.message = "Choose a .p8 private key."
        guard picker.runModal() == .OK, let url = picker.url else { return }
        load(url)
    }

    private func load(_ url: URL) {
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: 16 * 1024 + 1) ?? Data()
            guard data.count <= 16 * 1024, let text = String(data: data, encoding: .utf8),
                  let pem = PrivateKeyFile.normalized(text) else { throw APIKeyStore.Failure.invalidPrivateKey }
            secret = pem; filename = url.lastPathComponent; failure = nil
            if let id = PrivateKeyFile.keyID(inFilename: url.lastPathComponent) { keyID = id }
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { name = url.deletingPathExtension().lastPathComponent }
        } catch { failure = error.localizedDescription }
    }

    private func save() {
        guard !saving else { return }
        let privateKey = isPrivateKey ? PrivateKeyDetails(keyID: keyID, issuerID: issuerID) : nil
        let name = name, service = service, link = link, secret = secret, id = record?.id, store = store
        saving = true; failure = nil
        Task {
            do {
                let savedID = try await Task.detached(priority: .userInitiated) {
                    if let id {
                        try store.update(id: id, name: name, service: service, link: link, secret: secret.isEmpty ? nil : secret, privateKey: privateKey)
                        return id
                    }
                    return try store.add(name: name, service: service, link: link, secret: secret, privateKey: privateKey)
                }.value
                self.secret = ""
                saved(savedID)
                finish()
            } catch { failure = error.localizedDescription; saving = false }
        }
    }
}

@MainActor
private enum APIKeyClipboard {
    static func copy(_ value: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        let version = pasteboard.changeCount
        // Retain only the change counter; never keep a second secret in a timer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            if NSPasteboard.general.changeCount == version { NSPasteboard.general.clearContents() }
        }
    }
}

struct APIKeyDetail: View {
    let record: APIKeyRecord
    let store: APIKeyStore
    let delete: () -> Void
    @State private var revealed: String?
    @State private var busy = false
    @State private var copied = false
    @State private var copiedDetail: String?
    @State private var failure: String?
    @State private var visible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KeyDetailHeader(mark: KeyMark(recordID: record.id), title: record.name,
                            subtitle: record.kind + (record.service.isEmpty ? "" : " · " + record.service),
                            added: record.createdAt, historyID: record.id.uuidString)
                .overlay(alignment: .topTrailing) {
                    ShellMenuButton {
                        [.actions((record.privateKey == nil ? [] : [.init(title: "Export .p8…", symbol: "square.and.arrow.up", action: export)])
                            + [.init(title: "Delete API Key…", symbol: "trash", destructive: true, action: delete)])]
                    } label: { Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle()) }
                        .buttonStyle(HoverButtonStyle())
                        .help("API key actions").accessibilityLabel("API key actions")
                }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(record.kind).settingsSectionTitle()
                    ProgressView().controlSize(.small).frame(width: 16, height: 16)
                        .opacity(busy ? 1 : 0).accessibilityHidden(!busy)
                }
                KeyValueCard(value: revealed ?? "••••••••••••••••", secret: true,
                             lines: record.privateKey != nil && revealed != nil ? nil : 3) {
                    HStack(spacing: 4) {
                        PanelActionButton(symbol: revealed == nil ? "eye" : "eye.slash",
                                          title: revealed == nil ? "Show API key" : "Hide API key",
                                          highlighted: revealed != nil) {
                            if revealed != nil { revealed = nil } else { readSecret(copy: false) }
                        }
                        PanelActionButton(symbol: copied ? "checkmark" : "doc.on.doc",
                                          title: "Copy API key", highlighted: copied) { readSecret(copy: true) }
                        if record.privateKey != nil {
                            PanelActionButton(symbol: "square.and.arrow.down", title: "Export .p8 file", action: export)
                        }
                    }
                }.disabled(busy)
                if copied { Text("Copied. Clipboard clears in 60 seconds while the app is open.").bananaTypography(.caption).foregroundStyle(.secondary) }
            }
            if let details = record.privateKey {
                if !details.keyID.isEmpty { detail("Key ID", details.keyID) }
                if !details.issuerID.isEmpty { detail("Issuer ID", details.issuerID) }
            }
            if let link = record.link {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Related link").settingsSectionTitle()
                    Link(destination: link) {
                        KeyDestinationLabel(symbol: "link", title: link.host ?? link.absoluteString, subtitle: link.absoluteString)
                    }.buttonStyle(HoverButtonStyle(cornerRadius: SurfaceRadius.tile)).settingsSurface()
                        .help("Open in browser").accessibilityLabel("Open API related link: " + link.absoluteString)
                }
            }
            if let failure { Text(failure).bananaTypography(.secondary).foregroundStyle(.red).textSelection(.enabled) }
            Label("Saved in macOS Keychain", systemImage: "lock.shield")
                .bananaTypography(.secondary).foregroundStyle(.secondary)
        }
        .onAppear { visible = true }
        .onDisappear { visible = false; revealed = nil; copied = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in revealed = nil }
        .task(id: revealed != nil) {
            guard revealed != nil else { return }
            do { try await Task.sleep(nanoseconds: 30_000_000_000); revealed = nil } catch {}
        }
        .task(id: copiedDetail) {
            guard copiedDetail != nil else { return }
            do { try await Task.sleep(nanoseconds: 1_500_000_000); copiedDetail = nil } catch {}
        }
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(nanoseconds: 3_000_000_000); copied = false } catch {}
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).settingsSectionTitle()
            KeyValueCard(value: value) {
                PanelActionButton(symbol: copiedDetail == title ? "checkmark" : "doc.on.doc",
                                  title: "Copy " + title, highlighted: copiedDetail == title) {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string)
                    copiedDetail = title
                }
            }
        }
    }

    private func export() {
        guard !busy else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = PrivateKeyFile.filename(for: record)
        panel.allowedContentTypes = [UTType(filenameExtension: "p8") ?? .data]
        panel.message = "Anyone with this file can use the key. Keep it somewhere private."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true; failure = nil
        let id = record.id, store = store
        Task {
            defer { busy = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try PrivateKeyFile.write(store.secret(for: id), to: url)
                }.value
                KeyDates.accessed(id.uuidString)
            } catch { if visible { failure = error.localizedDescription } }
        }
    }

    private func readSecret(copy: Bool) {
        guard !busy else { return }
        busy = true; failure = nil
        let id = record.id, store = store
        Task {
            defer { busy = false }
            do {
                let value = try await Task.detached(priority: .userInitiated) { try store.secret(for: id) }.value
                guard visible else { return }
                if copy { APIKeyClipboard.copy(value); copied = true }
                else if NSApp.isActive { revealed = value }
                else { return }
                KeyDates.accessed(id.uuidString)
            } catch { if visible { failure = error.localizedDescription } }
        }
    }
}
