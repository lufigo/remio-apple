import RemioCore
import SwiftUI

#if os(iOS)
/// The iPad's sidebar column is compact whatever the device, so its toolbars ask for the device.
@MainActor var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

/// The gear of iPhone and iPad, in every module: the settings and the account.
struct SettingsButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.settingsShown = true } label: { Label("Settings", systemImage: "gearshape") }
    }
}
#endif

/// The sync dot (SYNC.md): synced, syncing, N changes waiting, offline or an error.
struct SyncStatusLabel: View {
    let state: SyncState
    let pending: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // a state change crossfades the indicator (Motion.swift); only its opacity animates, never its place
        HStack(spacing: 6) {
            ZStack {
                ProgressView().controlSize(.mini)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { $0.opacity(state == .syncing ? 1 : 0) }
                Circle().fill(color).frame(width: 8, height: 8)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { $0.opacity(state == .syncing ? 0 : 1) }
            }
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
            Text(text)
        }
        .foregroundStyle(.secondary)
    }

    private var text: LocalizedStringResource {
        switch state {
        case .syncing: "Syncing…"
        case .offline: pending > 0 ? "Offline, \(pending) changes waiting" : "Offline"
        case .authRequired: "Sign in again"
        case .failed(let code): "Sync failed (\(code))"
        case .idle: pending > 0 ? "\(pending) changes waiting" : "Synced"
        }
    }

    private var color: Color {
        switch state {
        case .idle: pending > 0 ? .orange : .green
        case .offline: .gray
        case .syncing: .accentColor
        case .authRequired, .failed: .red
        }
    }
}

struct PasswordSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let hasPassword: Bool
    @State private var current = ""
    @State private var new = ""
    @State private var error: LocalizedStringResource?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                if hasPassword { SecureField("Current password", text: $current).textContentType(.password) }
                Section {
                    SecureField("New password", text: $new).textContentType(.newPassword)
                } footer: {
                    Text("At least 10 characters. Other devices are signed out.")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(hasPassword ? "Change Password" : "Set a Password")
            .titleMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        busy = true
                        Task {
                            do {
                                try await model.changePassword(current: hasPassword ? current : nil, new: new)
                                dismiss()
                            } catch let e {
                                error = switch e.code {
                                case "wrong_password": "The current password is wrong."
                                case "reauth_required": "For your security, sign out and sign in again with OIDC, then set the password within 10 minutes."
                                default: "The password was not changed."
                                }
                            }
                            busy = false
                        }
                    }
                    .disabled(busy || new.count < 10 || (hasPassword && current.isEmpty))
                }
            }
        }
    }
}

/// Deleting the account (D-069, App Store 5.1.1(v)): says what happens, asks for the password of a password account.
struct DeleteAccountView: View {
    @Environment(AppModel.self) private var model
    let me: Me
    @State private var password = ""
    @State private var confirm = false
    @State private var busy = false
    @State private var error: LocalizedStringResource?

    var body: some View {
        Form {
            Section {
                Text("Your account and everything that is only yours is deleted from the server right away: lists you do not share, their tasks and files, and your note collections.")
                Text("Lists and collections you share pass to another member. Tasks you created in other people's lists stay there without your name.")
                Text("This cannot be undone.").fontWeight(.semibold)
            }
            if me.hasPassword {
                Section {
                    SecureField("Password", text: $password).textContentType(.password)
                } footer: {
                    Text("Enter your password to confirm.")
                }
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
            Section {
                Button(role: .destructive) { confirm = true } label: {
                    HStack { Text("Delete Account"); if busy { Spacer(); ProgressView() } }
                }
                .disabled(busy || (me.hasPassword && password.isEmpty))
            }
        }
        .navigationTitle("Delete Account")
        .confirmationDialog("Delete the account for good?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete Account", role: .destructive) {
                busy = true
                error = nil
                Task {
                    do { try await model.deleteAccount(password: me.hasPassword ? password : nil) } catch let e {
                        error = switch e.code {
                        case "wrong_password": "The password is wrong."
                        case "last_admin": "You are the last administrator. Make someone else an administrator first."
                        default: "The account was not deleted. Check the connection and try again."
                        }
                    }
                    busy = false
                }
            }
        }
    }
}
