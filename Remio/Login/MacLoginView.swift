#if os(macOS)
import AppKit
import RemioCore
import SwiftUI

/// Sign-in on the Mac (artifact boards MacPrihlaseniPremium*): a window of 1000 × 640 with the form on the left and a
/// picture of the app on the right. Registration and the states of signing in change only the left half. The logic is
/// that of `ServerStepView`, `SignInView` and `RegisterView`, shared with iPhone and iPad.
struct MacLoginShell<Middle: View, Foot: View>: View {
    @ViewBuilder var middle: Middle
    @ViewBuilder var foot: Foot

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(LinearGradient(colors: [LoginPaint.rgb(0x4da3ff), LoginPaint.rgb(0x0a6cff)], startPoint: .top, endPoint: .bottom),
                                    in: .rect(cornerRadius: 8))
                        .shadow(color: LoginPaint.rgb(0x0a6cff).opacity(0.35), radius: 7, y: 5)
                        .accessibilityHidden(true)
                    Text(verbatim: "remio").font(.system(size: 17, weight: .bold))
                }
                .padding(.top, 34)
                Spacer(minLength: 8)
                VStack(alignment: .leading, spacing: 0) { middle }
                Spacer(minLength: 8)
                foot
            }
            .padding(.horizontal, 48).padding(.top, 16).padding(.bottom, 22)
            .frame(width: 412)
            MacLoginArt().padding([.vertical, .trailing], 8)
        }
        // the height is the window's (MacLoginWindow): a fixed one would add the title bar on top of it
        .frame(width: MacLoginStyle.size.width)
        .frame(maxHeight: .infinity)
        .background(Color.adaptive(light: "#fbfbfd", dark: "#1c1c1f"))
        .ignoresSafeArea()
    }
}

enum MacLoginStyle {
    static let size = CGSize(width: 1000, height: 640)
}

// MARK: - parts

private struct MacLoginTitle: View {
    let title: LocalizedStringKey
    var lead: Text?

    var body: some View {
        Text(title).font(.system(size: 30, weight: .heavy)).tracking(-0.8).lineSpacing(-2)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if let lead {
            lead.font(.system(size: 13.5)).foregroundStyle(.secondary).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        }
    }
}

private struct MacLoginField<Content: View>: View {
    let label: LocalizedStringKey
    var invalid = false
    var focused = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 2).accessibilityHidden(true)
            HStack(spacing: 6) { content }
                .textFieldStyle(.plain).labelsHidden()
                .font(.system(size: 13.5))
                .padding(.horizontal, 12).frame(height: 36)
                .background(EK.cell, in: .rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(invalid ? Color.red : focused ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: invalid || focused ? 1.5 : 0.5) }
                .overlay { if focused { RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor.opacity(0.3), lineWidth: 3).padding(-2) } }
        }
        .padding(.top, 12)
    }
}

/// Password with the eye that shows it.
private struct MacPasswordField: View {
    let label: LocalizedStringKey
    @Binding var text: String
    var newPassword = false
    var invalid = false
    var submit: () -> Void
    @State private var shown = false
    @FocusState private var focused: Bool

    var body: some View {
        MacLoginField(label: label, invalid: invalid, focused: focused) {
            Group {
                if shown { TextField(label, text: $text) } else { SecureField(label, text: $text) }
            }
            .textContentType(newPassword ? .newPassword : .password)
            .autocorrectionDisabled()
            .focused($focused)
            .onSubmit(submit)
            Button { shown.toggle() } label: {
                Image(systemName: shown ? "eye.slash" : "eye").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shown ? Text("Hide password") : Text("Show password"))
        }
    }
}

private struct MacCapsuleStyle: ButtonStyle {
    var prominent = true

    func makeBody(configuration: Configuration) -> some View { CapsuleLabel(configuration: configuration, prominent: prominent) }

    private struct CapsuleLabel: View {
        @Environment(\.isEnabled) private var enabled
        let configuration: ButtonStyleConfiguration
        let prominent: Bool

        var body: some View {
            configuration.label
                .font(.system(size: 13.5, weight: prominent ? .semibold : .medium))
                .foregroundStyle(prominent ? Color.white : .primary)
                .frame(maxWidth: .infinity).frame(height: 38)
                .background {
                    if prominent {
                        Capsule().fill(LinearGradient(colors: [LoginPaint.rgb(0x1a7ae0), LoginPaint.rgb(0x0062c4)], startPoint: .top, endPoint: .bottom))
                            .shadow(color: LoginPaint.rgb(0x0062c4).opacity(enabled ? 0.45 : 0), radius: 7, y: 6)
                    } else {
                        Capsule().fill(EK.cell).overlay { Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5) }
                    }
                }
                .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
                .contentShape(.capsule)
        }
    }
}

private struct MacBusyLabel: View {
    let text: LocalizedStringKey
    let busy: Bool

    var body: some View {
        HStack(spacing: 7) {
            if busy { ProgressView().controlSize(.small).tint(.white) }
            Text(text)
        }
    }
}

private struct MacLink: View {
    let title: LocalizedStringKey
    var size: CGFloat = 12.5
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(EK.accent)
    }
}

// MARK: - server address

extension ServerStepView {
    var macBody: some View {
        MacLoginShell {
            MacLoginTitle(title: "Connect to your server",
                          lead: Text("remio keeps your data on your own remio server. Its administrator gives you the address."))
            MacLoginField(label: "Server address", invalid: error != nil, focused: focused) {
                TextField(text: $address, prompt: Text(verbatim: "remio.example.com")) { Text("Server address") }
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .onSubmit(check)
                    .onChange(of: address) { error = nil }
            }
            .padding(.top, 4)
            Text("Encrypted connection only (HTTPS). The app remembers the address.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary).padding(.horizontal, 2).padding(.top, 8)
            if let error { MessageBox(text: error).padding(.top, 12) }
            Button(action: check) { MacBusyLabel(text: "Continue", busy: busy) }
                .buttonStyle(MacCapsuleStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
                .padding(.top, 16)
        } foot: {
            Link("No server? How to install one", destination: URL(string: "https://github.com/lufigo/remio#readme")!)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(maxWidth: .infinity)
        }
        .onAppear { focused = true }
    }
}

// MARK: - sign-in

extension SignInView {
    var macBody: some View {
        Group {
            if registering {
                RegisterView(server: server) { waiting in
                    registering = false
                    if waiting { notice = "We sent you a confirmation link. Open it, then sign in." }
                }
            } else {
                macSignIn
            }
        }
    }

    private var macSignIn: some View {
        MacLoginShell {
            MacLoginTitle(title: model.expired ? "Sign in again" : "Welcome back",
                          lead: Text(model.expired ? "Your session has ended. Changes saved on this Mac are sent after you sign in."
                                     : "Your tasks and plans are waiting."))
            if cfg.local { macForm }
            if let notice { MessageBox(text: notice, kind: .notice).padding(.top, 12) }
            if let error { MessageBox(text: error).padding(.top, 12) }
            if unverified && cfg.mail { MacLink(title: "Send the confirmation link again") { resend() }.padding(.top, 8) }
            if cfg.local {
                Button(action: submit) { MacBusyLabel(text: "Log in", busy: busy) }
                    .buttonStyle(MacCapsuleStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
                    .padding(.top, 16)
            }
            if let oidc = cfg.provider {
                if cfg.local {
                    HStack(spacing: 10) {
                        line
                        Text("or").font(.system(size: 12)).foregroundStyle(.secondary)
                        line
                    }
                    .padding(.top, 14).accessibilityHidden(true)
                }
                Button { startOIDC(oidc) } label: { Label { Text("Sign in with \(oidc.name)") } icon: { Image(systemName: "key") } }
                    .buttonStyle(MacCapsuleStyle(prominent: !cfg.local))
                    .disabled(busy)
                    .padding(.top, 12)
            }
            if cfg.local && cfg.registration {
                HStack(spacing: 4) {
                    Text("No account?").font(.system(size: 12.5)).foregroundStyle(.secondary)
                    MacLink(title: "Create account") { registering = true }
                }
                .frame(maxWidth: .infinity).padding(.top, 16)
            }
            if !cfg.local && cfg.provider == nil {
                MessageBox(text: "This server offers no way to sign in from the app. Contact its administrator.").padding(.top, 12)
            }
        } foot: {
            HStack(spacing: 8) {
                Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
                Group {
                    if let v = server.version { Text("\(server.host) · version \(v)") } else { Text(verbatim: server.host) }
                }
                .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                MacLink(title: "Change", size: 12, action: onChangeServer).accessibilityLabel(Text("Change server"))
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.primary.opacity(0.05), in: .capsule)
        }
        .onChange(of: email) { error = nil; unverified = false }
        .onChange(of: password) { error = nil }
        .onAppear { focus = .email }
        .alert(Text("Forgot password"), isPresented: $forgot) { forgotButtons } message: { forgotText }
    }

    private var line: some View { Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5) }

    @ViewBuilder private var macForm: some View {
        MacLoginField(label: "Email", invalid: error != nil, focused: focus == .email) {
            TextField(text: $email, prompt: Text("name@example.com")) { Text("Email") }
                .textContentType(.username)
                .autocorrectionDisabled()
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
        }
        .padding(.top, 2)
        MacPasswordField(label: "Password", text: $password, invalid: error != nil, submit: submit)
            .focused($focus, equals: .password)
        MacLink(title: "Forgot password?", size: 12) { forgot = true }
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 7)
    }
}

// MARK: - registration

extension RegisterView {
    var macBody: some View {
        MacLoginShell {
            MacLoginTitle(title: "Create account", lead: Text("Account on the server \(server.host)."))
            MacNameField(label: "Name", text: $name, contentType: .name, submit: submit)
            MacNameField(label: "Email", text: $email, contentType: .username, submit: submit)
            MacPasswordField(label: "Password", text: $password, newPassword: true, submit: submit)
            Label { Text("At least 10 characters") } icon: { Image(systemName: longEnough ? "checkmark" : "xmark") }
                .font(.system(size: 11.5))
                .foregroundStyle(longEnough ? .green : .secondary)
                .padding(.horizontal, 2).padding(.top, 6)
            if let error { MessageBox(text: error).padding(.top, 10) }
            Button(action: submit) { MacBusyLabel(text: "Create account", busy: busy) }
                .buttonStyle(MacCapsuleStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(!valid || busy)
                .padding(.top, 14)
            Text(server.config.setup ? "The first account on the server becomes its administrator."
                 : "If the server confirms emails, you get a link and can sign in after confirming.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        } foot: {
            MacLink(title: "Back to sign-in") { onDone(false) }
                .keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct MacNameField: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let contentType: NSTextContentType
    let submit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        MacLoginField(label: label, focused: focused) {
            TextField(label, text: $text).textContentType(contentType).autocorrectionDisabled()
                .focused($focused).onSubmit(submit)
        }
    }
}

// MARK: - picture

/// The right half: what remio looks like, over blue light.
private struct MacLoginArt: View {
    var body: some View {
        // an overlay, so that the pictures running over the edge do not widen the panel
        Color.clear.overlay(alignment: .topLeading) { picture }
            .background(LoginBackdrop())
            .clipShape(.rect(cornerRadius: 12))
    }

    private var picture: some View {
        ZStack(alignment: .topLeading) {
            LoginShot(name: "LoginCalendar", width: 560).offset(x: 118, y: 196)
            LoginShot(name: "LoginTasks", width: 600).offset(x: 40, y: 308)
            VStack(alignment: .leading, spacing: 10) {
                LoginHeadline()
                LoginSubtitle().frame(width: 380, alignment: .leading)
            }
            .padding(.leading, 40).padding(.top, 44)
            LoginCard(kind: .task)
                .padding(.trailing, 22).padding(.top, 262)
                .frame(maxWidth: .infinity, alignment: .trailing)
            LoginCard(kind: .event)
                .padding(.leading, 18).padding(.bottom, 30)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - window

/// Gives the window the board's shape while sign-in is on screen (fixed size, the title bar over the content) and
/// hands it back to the app afterwards.
struct MacLoginWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> Shaper { Shaper() }
    func updateNSView(_ view: Shaper, context: Context) {}
    static func dismantleNSView(_ view: Shaper, coordinator: ()) { view.restore() }

    final class Shaper: NSView {
        private weak var shaped: NSWindow?
        private var before: (style: NSWindow.StyleMask, title: NSWindow.TitleVisibility, transparent: Bool, frame: NSRect)?
        private var toolbar: NSToolbar?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, shaped == nil else { return }
            shaped = window
            before = (window.styleMask, window.titleVisibility, window.titlebarAppearsTransparent, window.frame)
            DispatchQueue.main.async { [self, weak window] in
                guard let window else { return }
                window.styleMask.insert(.fullSizeContentView)
                window.styleMask.remove(.resizable)
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.titlebarSeparatorStyle = .none
                window.isMovableByWindowBackground = true
                self.toolbar = window.toolbar
                window.toolbar = nil
                let size = window.frameRect(forContentRect: NSRect(origin: .zero, size: MacLoginStyle.size)).size
                window.setFrame(NSRect(x: window.frame.midX - size.width / 2, y: window.frame.midY - size.height / 2,
                                       width: size.width, height: size.height), display: true)
            }
        }

        func restore() {
            guard let window = shaped, let before else { return }
            shaped = nil
            window.styleMask = before.style
            window.titleVisibility = before.title
            window.titlebarAppearsTransparent = before.transparent
            window.isMovableByWindowBackground = false
            window.titlebarSeparatorStyle = .automatic
            if let toolbar { window.toolbar = toolbar }
            // the frame remembered from a run that ended on this screen is the small one: then the app's own default
            var frame = before.frame
            if frame.width <= MacLoginStyle.size.width {
                frame = NSRect(x: window.frame.midX - 600, y: window.frame.midY - 390, width: 1200, height: 780)
                if let visible = window.screen?.visibleFrame { frame = window.constrainFrameRect(frame.intersection(visible), to: window.screen) }
            }
            window.setFrame(frame, display: true)
        }
    }
}
#endif
