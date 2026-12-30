import RemioCore
import SwiftUI

extension AppModel {
    func appPasswords() async throws(APIError) -> AppPasswords {
        guard let api else { throw .signedOut }
        return try await api.appPasswords()
    }

    func createAppPassword(name: String) async throws(APIError) -> NewAppPassword {
        guard let api else { throw .signedOut }
        return try await api.createAppPassword(name: name)
    }

    func appPasswordProfileLink(name: String) async throws(APIError) -> AppPasswordProfileLink {
        guard let api else { throw .signedOut }
        return try await api.appPasswordProfileLink(name: name)
    }

    func revokeAppPassword(_ id: String) async throws(APIError) {
        guard let api else { throw .signedOut }
        try await api.revokeAppPassword(id)
    }
}

/// Apps connected over CalDAV (D-105): their list, a new password shown once, the profile for Apple devices (D-106) and
/// revoking. One instance per open settings, shared by the Sync page and the pages under it.
@MainActor @Observable
final class CalendarApps {
    private(set) var state: AppPasswords?
    private(set) var busy = false
    var error: LocalizedStringKey?
    /// Lives only while the sheet shows it; never saved anywhere.
    var fresh: NewAppPassword?

    /// False only when the server says so: before the answer the rows are there, and offline the error explains it.
    var enabled: Bool { state?.enabled ?? true }

    func load(_ model: AppModel) async {
        do { state = try await model.appPasswords(); error = nil } catch { self.error = message(error) }
    }

    /// True when the password was created; it waits in `fresh`.
    @discardableResult
    func create(_ model: AppModel, name: String) async -> Bool {
        guard let n = trimmed(name), !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            fresh = try await model.createAppPassword(name: n)
            await load(model)
            return true
        } catch {
            self.error = message(error)
            return false
        }
    }

    /// A one-time link to the profile, opened in Safari: only Safari installs profiles on iPhone and iPad. True when it opened.
    @discardableResult
    func installProfile(_ model: AppModel, name: String, openURL: OpenURLAction) async -> Bool {
        guard let n = trimmed(name), !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let link = try await model.appPasswordProfileLink(name: n)
            guard let url = URL(string: link.url), let scheme = url.scheme?.lowercased(),
                  scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1"].contains(url.host() ?? "")) else {
                error = "Something went wrong. Try again."
                return false
            }
            #if os(iOS)
            var safari = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            safari.scheme = "x-safari-\(scheme)"
            // x-safari-https opens Safari even when another browser is the default; plain http (a local server) has no such scheme
            openURL(safari.url ?? url) { accepted in if !accepted { openURL(url) } }
            #else
            try await openProfile(url)
            #endif
            error = nil
            return true
        } catch {
            self.error = message(error as? APIError)
            return false
        }
    }

    func revoke(_ model: AppModel, _ item: AppPassword) async {
        do { try await model.revokeAppPassword(item.id); await load(model) } catch { self.error = message(error) }
    }

    static func used(_ iso: String?) -> String {
        guard let date = iso.flatMap(parseInstant) else { return String(localized: "never") }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func trimmed(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? nil : String(n.prefix(100))
    }

    private func message(_ e: APIError?) -> LocalizedStringKey {
        if case .network = e { return "The server cannot be reached. Try again with a connection." }
        return switch e?.code {
        case "limit_reached": "You cannot have more app passwords, revoke one first."
        case "caldav_disabled": "The CalDAV server is turned off on this server."
        case "too_many_links": "Too many profile links at once. Try again in a few minutes."
        default: "Something went wrong. Try again."
        }
    }

    #if os(macOS)
    /// The profile holds the password, so it is not left in Downloads: it goes to a private temporary folder,
    /// System Settings takes it over when it opens, and the file is deleted after a minute.
    private func openProfile(_ url: URL) async throws {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let data: Data, res: URLResponse
        do { (data, res) = try await URLSession(configuration: .ephemeral).data(for: req) }
        catch { throw APIError.network(error.localizedDescription) }
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw APIError.server(status: status, code: status == 409 ? "limit_reached" : "profile") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let file = dir.appendingPathComponent("remio-calendar.mobileconfig")
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        NSWorkspace.shared.open(file)
        Task.detached {
            try? await Task.sleep(for: .seconds(60))
            try? FileManager.default.removeItem(at: dir)
        }
    }
    #endif
}

/// The new password, shown once; only Done closes it, so it is not lost by a swipe.
struct FreshPasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    let password: NewAppPassword
    @State private var copied = false

    var body: some View {
        #if os(macOS)
        MacSheetFrame(title: "Password for “\(password.name)”", width: 400) {
            Text(verbatim: password.password)
                .font(.title2.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity)
                .accessibilityLabel(Text(verbatim: password.password.replacingOccurrences(of: "-", with: " ")))
            Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                copyText(password.password, secret: true)
                copied = true
            }
            .frame(maxWidth: .infinity)
            Text("You can see the password only now, remio does not keep it. Enter it in the app instead of your account password.")
                .font(.caption).foregroundStyle(.secondary)
            EKGroup(heading: nil) {
                EKValueRow(label: "Server") { Text(verbatim: password.serverURL).textSelection(.enabled).lineLimit(1) }
                EKValueRow(label: "User Name") { Text(verbatim: password.username).textSelection(.enabled).lineLimit(1) }
            }
        } actions: {
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        }
        .interactiveDismissDisabled()
        #else
        NavigationStack {
            List {
                Section {
                    Text(verbatim: password.password)
                        .font(.title3.monospaced()).textSelection(.enabled)
                        .accessibilityLabel(Text(verbatim: password.password.replacingOccurrences(of: "-", with: " ")))
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        copyText(password.password, secret: true)
                        copied = true
                    }
                } footer: {
                    Text("You can see the password only now, remio does not keep it. Enter it in the app instead of your account password.")
                }
                Section("Connection Details") {
                    LabeledContent("Server") { Text(verbatim: password.serverURL).textSelection(.enabled) }
                    LabeledContent("User Name") { Text(verbatim: password.username).textSelection(.enabled) }
                }
            }
            .navigationTitle(Text("Password for “\(password.name)”"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .interactiveDismissDisabled()
        #endif
    }
}

/// Copies to the pasteboard; a secret expires there after a few minutes and stays on this device.
func copyText(_ text: String, secret: Bool) {
    #if os(iOS)
    if secret {
        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: text]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
    } else {
        UIPasteboard.general.string = text
    }
    #elseif os(macOS)
    NSPasteboard.general.clearContents()
    if secret {
        // clipboard managers and Universal Clipboard skip concealed and transient items (nspasteboard.org)
        let marks = [NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"), NSPasteboard.PasteboardType("org.nspasteboard.TransientType")]
        NSPasteboard.general.declareTypes([.string] + marks, owner: nil)
        for m in marks { NSPasteboard.general.setString("", forType: m) }
    }
    NSPasteboard.general.setString(text, forType: .string)
    #endif
}
