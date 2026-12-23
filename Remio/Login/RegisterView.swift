import RemioCore
import SwiftUI

/// Create account (artifact boards IphoneRegistrace, IpadRegistrace). `onDone(true)` when the account waits for the e-mail link.
struct RegisterView: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) private var dismiss
    let server: ServerProbe
    let onDone: (Bool) -> Void

    @State var name = ""
    @State var email = ""
    @State var password = ""
    @State var busy = false
    @State var error: LocalizedStringResource?

    var longEnough: Bool { password.count >= 10 }
    var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && email.contains("@") && longEnough }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        phoneBody
        #endif
    }

    private var phoneBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Account on the server \(server.host).").foregroundStyle(.secondary)
                    FieldBox(label: "Name") {
                        TextField("Name", text: $name).textContentType(.name).submitLabel(.next)
                    }
                    FieldBox(label: "Email") {
                        TextField("Email", text: $email)
                            .keyboard(.email).textContentType(.username)
                            .capitalization(.never).autocorrectionDisabled()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldBox(label: "Password") { PasswordInput(text: $password, newPassword: true, submit: submit) }
                        Label { Text("At least 10 characters") } icon: { Image(systemName: longEnough ? "checkmark" : "xmark") }
                            .font(.footnote)
                            .foregroundStyle(longEnough ? .green : .secondary)
                    }
                    Text(server.config.setup ? "The first account on the server becomes its administrator."
                         : "If the server confirms emails, you get a link and can sign in after confirming.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let error { MessageBox(text: error) }
                    Button(action: submit) {
                        HStack { if busy { ProgressView().tint(.white) }; Text("Create account") }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
                    .disabled(!valid || busy)
                }
                .padding(20)
                .readableColumn()
            }
            .background(Color.groupedBackground)
            .navigationTitle("Create account")
            .titleMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    func submit() {
        guard valid, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let r = try await model.register(server, name: name, email: email, password: password)
                onDone(r == .verifyEmail)
            } catch {
                self.error = loginMessage(error)
            }
        }
    }
}
