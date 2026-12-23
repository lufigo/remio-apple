import AuthenticationServices
import RemioCore
import SwiftUI

/// Sign-in (artifact boards IphoneServer, IphonePrihlaseni, IpadPrihlaseni, IphonePrihlaseniChyba): the server address
/// first, then e-mail and password, OIDC as a button, registration when the server offers it (D-074, D-075).
struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var server: ServerProbe?
    @State private var restoring = false

    var body: some View {
        container {
            Group {
                if let server {
                    SignInView(server: server, onChangeServer: { self.server = nil })
                } else if restoring {
                    progress
                } else {
                    ServerStepView(initial: model.serverURL.map(ServerAddress.display) ?? "") { server = $0 }
                }
            }
            .background(Color.groupedBackground)
        }
        .task {
            // an expired session already knows its server: show the sign-in form right away
            guard server == nil, let url = model.serverURL else { return }
            restoring = true
            server = try? await model.probe(url.absoluteString)
            restoring = false
        }
    }

    @ViewBuilder private func container(@ViewBuilder _ content: () -> some View) -> some View {
        #if os(macOS)
        content().background(MacLoginWindow()).toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #else
        content()
        #endif
    }

    private var progress: some View {
        #if os(macOS)
        ProgressView().frame(width: MacLoginStyle.size.width, height: MacLoginStyle.size.height)
        #else
        ProgressView()
        #endif
    }
}

struct ServerStepView: View {
    @Environment(AppModel.self) var model
    @State var address: String
    let onFound: (ServerProbe) -> Void
    @State var busy = false
    @State var error: LocalizedStringResource?
    @FocusState var focused: Bool

    init(initial: String, onFound: @escaping (ServerProbe) -> Void) {
        _address = State(initialValue: initial)
        self.onFound = onFound
    }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        phoneBody
        #endif
    }

    #if os(iOS)
    private var phoneBody: some View {
        PhoneLoginShell(compact: focused || error != nil, lower: true) {
            LoginTitle(title: "Connect to your server",
                       lead: Text("remio keeps your data on your own remio server. Its administrator gives you the address."))
            FieldBox(label: "Server address", invalid: error != nil, focused: focused) {
                TextField(text: $address, prompt: Text(verbatim: "remio.example.com")) { Text("Server address") }
                    .keyboard(.url)
                    .textContentType(.URL)
                    .capitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.continue)
                    .focused($focused)
                    .onSubmit(check)
                    .onChange(of: address) { error = nil }
            }
            .padding(.top, 12)
            Text("Encrypted connection only (HTTPS). The app remembers the address.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 10)
            if let error { MessageBox(text: error).padding(.top, 12) }
            Button(action: check) {
                HStack { if busy { ProgressView().tint(.white) }; Text("Continue") }
            }
            .buttonStyle(LoginButtonStyle())
            .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.top, 14)
        } foot: {
            if !focused {
                Link("No server? How to install one", destination: URL(string: "https://github.com/lufigo/remio#readme")!)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: touchTarget)
            }
        }
    }
    #endif

    func check() {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { onFound(try await model.probe(address)) } catch { self.error = loginMessage(error) }
        }
    }
}

struct SignInView: View {
    @Environment(AppModel.self) var model
    @Environment(\.webAuthenticationSession) var webAuth
    let server: ServerProbe
    let onChangeServer: () -> Void

    @State var email = ""
    @State var password = ""
    @State var busy = false
    @State var error: LocalizedStringResource?
    @State var notice: LocalizedStringResource?
    @State var unverified = false
    @State var forgot = false
    @State var registering = false
    @FocusState var focus: Field?
    enum Field { case email, password }

    var cfg: AuthConfig { server.config }
    var canSubmit: Bool { !busy && !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        phoneBody
        #endif
    }

    #if os(iOS)
    private var phoneBody: some View {
        PhoneLoginShell(compact: focus != nil || error != nil) {
            LoginTitle(title: model.expired ? "Sign in again" : "Welcome back",
                       lead: Text(model.expired ? "Your session has ended. Changes saved on this device are sent after you sign in."
                                  : "Your tasks and plans are waiting."))
            if cfg.local { form }
            if let notice { MessageBox(text: notice, kind: .notice).padding(.top, 12) }
            if let error { MessageBox(text: error).padding(.top, 12) }
            if unverified && cfg.mail {
                Button("Send the confirmation link again") { resend() }.font(.subheadline).frame(minHeight: touchTarget)
            }
            buttons
            if cfg.local && cfg.registration {
                HStack(spacing: 4) {
                    Text("No account?").foregroundStyle(.secondary)
                    Button("Create account") { registering = true }.fontWeight(.semibold)
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: touchTarget)
            }
            if !cfg.local && cfg.provider == nil {
                MessageBox(text: "This server offers no way to sign in from the app. Contact its administrator.").padding(.top, 12)
            }
        } foot: {
            // the keyboard takes its place
            if focus == nil { serverChip }
        }
        .onChange(of: email) { error = nil; unverified = false }
        .onChange(of: password) { error = nil }
        .alert(Text("Forgot password"), isPresented: $forgot) { forgotButtons } message: { forgotText }
        .sheet(isPresented: $registering) {
            RegisterView(server: server) { waiting in
                registering = false
                if waiting { notice = "We sent you a confirmation link. Open it, then sign in." }
            }
        }
    }

    private var serverChip: some View {
        HStack(spacing: 8) {
            Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(verbatim: server.host).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Button("Change", action: onChangeServer).fontWeight(.semibold)
                .frame(minWidth: touchTarget, minHeight: touchTarget)
                .accessibilityLabel(Text("Change server"))
        }
        .font(.footnote).foregroundStyle(.secondary)
        .padding(.leading, 14).padding(.trailing, 8)
        .background(Color.primary.opacity(0.05), in: .capsule)
    }

    @ViewBuilder private var form: some View {
        FieldBox(label: "Email", invalid: error != nil, focused: focus == .email) {
            TextField(text: $email, prompt: Text("name@example.com")) { Text("Email") }
                .keyboard(.email)
                .textContentType(.username)
                .capitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
        }
        .padding(.top, 12)
        FieldBox(label: "Password", invalid: error != nil, focused: focus == .password) {
            PasswordInput(text: $password, submit: submit).focused($focus, equals: .password)
        }
        .padding(.top, 12)
        Button("Forgot password?") { forgot = true }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .trailing)
            .padding(.horizontal, 4)
    }

    @ViewBuilder private var buttons: some View {
        if cfg.local {
            Button(action: submit) {
                HStack { if busy { ProgressView().tint(.white) }; Text("Log in") }
            }
            .buttonStyle(LoginButtonStyle())
            .disabled(!canSubmit)
            .padding(.top, error != nil || notice != nil ? 14 : 4)
            .keyboardShortcut(.defaultAction)
        }
        if let oidc = cfg.provider, focus == nil {
            if cfg.local {
                HStack(spacing: 12) { line; Text("or").font(.footnote).foregroundStyle(.secondary); line }
                    .padding(.top, 14).accessibilityHidden(true)
            }
            Button { startOIDC(oidc) } label: { Label { Text("Sign in with \(oidc.name)") } icon: { Image(systemName: "key") } }
                .buttonStyle(LoginButtonStyle(prominent: !cfg.local))
                .disabled(busy)
                .padding(.top, 14)
        }
    }

    private var line: some View { Rectangle().fill(Color.separatorLine).frame(height: 0.5) }
    #endif

    @ViewBuilder var forgotButtons: some View {
        if cfg.mail && !email.trimmingCharacters(in: .whitespaces).isEmpty {
            Button("Cancel", role: .cancel) {}
            Button("Send link") { sendReset() }
        } else {
            Button("OK", role: .cancel) {}
        }
    }

    var forgotText: Text {
        let e = email.trimmingCharacters(in: .whitespaces)
        if !cfg.mail { return Text("This server sends no emails. Ask its administrator for a link to set a new password.") }
        if e.isEmpty { return Text("Fill in the email of your account first.") }
        return Text("We'll send a link to set a new password to \(e) if it has an account. The link is valid for 24 hours.")
    }

    func submit() {
        guard canSubmit else { return }
        run {
            do {
                try await model.signIn(server, email: email, password: password)
            } catch {
                unverified = error.code == "email_unverified"
                throw error
            }
        }
    }

    private func sendReset() {
        run {
            let mailed = try await model.forgotPassword(server, email: email)
            notice = mailed ? "If the address has an account, a link to set a new password is on its way. It is valid for 24 hours."
                : "This server sends no emails. Ask its administrator for a link to set a new password."
        }
    }

    func resend() {
        run {
            try await model.resendVerification(server, email: email)
            notice = "The confirmation link is on its way."
            unverified = false
        }
    }

    func startOIDC(_ oidc: OIDCConfig) {
        run {
            let request: OIDCRequest
            do { request = try await OIDCRequest.make(oidc) } catch { throw APIError.network(String(describing: error)) }
            let callback: URL
            do {
                callback = try await webAuth.authenticate(using: request.url, callbackURLScheme: OIDCRequest.callbackScheme, preferredBrowserSession: .ephemeral)
            } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
                return // the user closed the sheet
            } catch {
                throw APIError.server(status: 400, code: "denied")
            }
            try await model.signInOIDC(server, request: request, callback: callback)
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        notice = nil
        Task {
            defer { busy = false }
            do { try await work() } catch { self.error = loginMessage(error) }
        }
    }
}

extension Error {
    var code: String? { (self as? APIError)?.code }
}

#if os(iOS)
private struct LoginTitle: View {
    let title: LocalizedStringKey
    let lead: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title.weight(.heavy)).accessibilityAddTraits(.isHeader)
            lead.font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
#endif
