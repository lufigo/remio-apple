#if os(macOS)
import RemioCore
import SwiftUI
import UserNotifications

/// Settings (⌘,) with the tabs of the artifact: General, Account, Reminders, Sync (MacNastaveni*).
struct MacSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            Tab("General", systemImage: "gear") { GeneralSettings() }
            if let me = model.me {
                Tab("Account", systemImage: "person.crop.circle") { AccountSettings(me: me) }
                Tab("Reminders", systemImage: "bell") { ReminderSettings(me: me) }
                Tab("Calendar", systemImage: "calendar") { CalendarSettings(me: me) }
                Tab("Sync", systemImage: "arrow.triangle.2.circlepath") { SyncSettings() }
                Tab("Calendar Apps", systemImage: "calendar.badge.checkmark") { AppPasswordsView().frame(height: 620) }
            }
        }
        .frame(width: 640)
    }
}

private struct GeneralSettings: View {
    @AppStorage(MacPrefs.closeBehavior) private var close = CloseBehavior.dock
    @AppStorage(MacPrefs.menuBarIcon) private var menuBarIcon = true
    @AppStorage(MacPrefs.menuBarCount) private var menuBarCount = true
    @AppStorage(MacPrefs.askedLogin) private var askedLogin = false
    @State private var login = LaunchAtLogin.isOn
    @State private var ask = false
    @State private var updater = AppUpdater.shared

    var body: some View {
        Form {
            Section("When the last window closes") {
                Picker(selection: $close) {
                    choice("Keep running in the Dock", "Reminders and sync keep running; click the Dock icon to open a window.").tag(CloseBehavior.dock)
                    choice("Only the menu bar icon", "remio leaves the Dock and stays in the menu bar with quick entry.").tag(CloseBehavior.menuBar)
                    choice("Quit remio", "Reminders still arrive as system notifications.").tag(CloseBehavior.quit)
                } label: { EmptyView() }
                .pickerStyle(.radioGroup)
                .onChange(of: close) { _, new in
                    if new == .menuBar { menuBarIcon = true; if !login && !askedLogin { ask = true } }
                    DockPolicy.update()
                }
                if ask {
                    HStack {
                        Image(systemName: "info.circle")
                        Text("Open remio when you log in to the Mac? Otherwise the menu bar icon is gone after a restart.")
                        Spacer()
                        Button("Not Now") { ask = false; askedLogin = true }
                        Button("Open at Login") { LaunchAtLogin.set(true); login = LaunchAtLogin.isOn; ask = false; askedLogin = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .font(.callout)
                }
            }
            Section("Menu bar") {
                Toggle("Show icon in the menu bar", isOn: $menuBarIcon).disabled(close == .menuBar)
                Toggle("Show the number of tasks for today", isOn: $menuBarCount).disabled(!menuBarIcon)
            }
            Section {
                LabeledContent("Shortcut from any app") { HotKeyRecorder() }
            } header: { Text("Quick entry") } footer: {
                Text("No shortcut by default. Click the field and press a key combination with ⌘, ⌥ or ⌃.")
            }
            Section("Startup") {
                Toggle("Open remio when you log in", isOn: Binding { login } set: { LaunchAtLogin.set($0); login = LaunchAtLogin.isOn })
            }
            if updater.isAvailable {
                Section {
                    Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
                    Toggle("Download and install automatically", isOn: $updater.downloadsAutomatically)
                        .disabled(!updater.checksAutomatically)
                    Toggle("Get beta versions", isOn: $updater.takesBetas)
                    LabeledContent {
                        Button("Check Now") { updater.check() }.disabled(!updater.canCheck)
                    } label: {
                        Text(updater.statusLine).foregroundStyle(.secondary)
                    }
                } header: { Text("Updates") } footer: {
                    Text("remio downloads updates from GitHub and checks their signature. Beta versions come before the final ones and may have bugs; without them you stay on your version until the next final one.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: updater.isAvailable ? 700 : 560)
        .onAppear { login = LaunchAtLogin.isOn }
    }

    private func choice(_ title: LocalizedStringResource, _ detail: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct AccountSettings: View {
    @Environment(AppModel.self) private var model
    let me: Me
    @State private var name = ""
    @State private var renaming = false
    @State private var password = false
    @State private var deleting = false
    @State private var managing = false
    @State private var signOut = false
    @State private var exporting = false
    @State private var serverVersion: String?
    @State private var devices: [UserDevice]?
    @State private var error: LocalizedStringKey?

    private var providerOwnsName: Bool { me.oidc && !me.hasPassword } // D-075

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Text(verbatim: String(me.displayName.prefix(1)).uppercased())
                        .font(.title.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 52, height: 52).background(Color.accentColor, in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(verbatim: me.displayName).font(.title3.weight(.semibold))
                        if let email = me.email { Text(verbatim: email).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if !providerOwnsName {
                        Button("Edit Name") { name = me.displayName; renaming = true }
                    }
                }
            }
            Section("Account") {
                LabeledContent("Sign-in", value: providerOwnsName ? String(localized: "Sign-in provider") : String(localized: "Email and password"))
                if let url = model.serverURL {
                    LabeledContent("Server") {
                        if let serverVersion { Text("\(ServerAddress.display(url)) · version \(serverVersion)") }
                        else { Text(verbatim: ServerAddress.display(url)) }
                    }
                }
                if me.role == "admin" { LabeledContent("Role", value: String(localized: "Administrator")) }
                if me.hasPassword || me.email != nil {
                    LabeledContent("Password") {
                        Button(me.hasPassword ? "Change Password…" : "Set a Password…") { password = true }
                    }
                }
            }
            Section("Data") {
                LabeledContent("Export my data") {
                    if exporting { ProgressView().controlSize(.small) }
                    Button("Export…", action: export).disabled(exporting)
                }
                LabeledContent("Signed-in devices") {
                    if let devices { Text(devices.count, format: .number) }
                    Button("Manage…") { managing = true }
                }
            }
            Section {
                LabeledContent("Sign out of this Mac") { Button("Sign Out…") { signOut = true } }
            } header: { Text("Sign out") } footer: {
                Text("Signing out removes your data from this Mac, including changes not sent yet. remio first shows how many are waiting.")
            }
            Section {
                HStack(alignment: .top) {
                    Text("Deletes the account and your data on the server for good. Shared lists and collections pass to another member.")
                        .font(.callout)
                    Spacer()
                    Button("Delete Account…", role: .destructive) { deleting = true }
                }
            } header: { Text("Delete account") } footer: {
                if let url = model.serverURL { Link("Privacy Policy", destination: url.appending(path: "privacy")) }
            }
        }
        .formStyle(.grouped)
        .frame(height: 640)
        .task {
            serverVersion = try? await model.api?.health().version
            devices = try? await model.devices()
        }
        .alert("Edit Name", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let n = name.trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty, n != me.displayName else { return }
                Task { do { try await model.updateMe(displayName: n) } catch { self.error = "The change was not saved. Check the connection and try again." } }
            }
        }
        .sheet(isPresented: $password) { MacPasswordSheet(hasPassword: me.hasPassword) }
        .sheet(isPresented: $deleting) { MacDeleteAccountSheet(me: me) }
        .sheet(isPresented: $managing) { MacDevicesSheet(devices: $devices) }
        .confirmationDialog("Sign out of remio on this Mac?", isPresented: $signOut) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
        } message: {
            if model.summary.pending > 0 { Text("\(model.summary.pending) changes have not been sent yet and will be lost.") }
        }
        .alert(Text(error ?? ""), isPresented: Binding { error != nil } set: { if !$0 { error = nil } }) { Button("OK", role: .cancel) {} }
    }

    private func export() {
        exporting = true
        Task {
            defer { exporting = false }
            do {
                let data = try await model.exportData()
                let day = Day.today().description
                let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                defer { try? FileManager.default.removeItem(at: dir) }
                let file = dir.appending(path: "remio-export-\(day).zip")
                try data.write(to: file, options: .atomic)
                MacFilePanels.save(file)
            } catch {
                self.error = "The data was not exported. Check the connection and try again."
            }
        }
    }
}

private struct MacPasswordSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let hasPassword: Bool
    @State private var current = ""
    @State private var new = ""
    @State private var error: LocalizedStringResource?
    @State private var busy = false

    private var valid: Bool { new.count >= 10 && (!hasPassword || !current.isEmpty) }

    var body: some View {
        MacSheetFrame(title: hasPassword ? "Change Password" : "Set a Password", width: 400) {
            if hasPassword { SecureField("Current password", text: $current).textContentType(.password) }
            SecureField("New password", text: $new).textContentType(.newPassword)
            Text("At least 10 characters. Other devices are signed out.").font(.caption).foregroundStyle(.secondary)
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
        } actions: {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(busy || !valid)
        }
    }

    private func save() {
        guard valid, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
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
        }
    }
}

/// D-069: says what happens, asks for the password, and once more whether for good.
private struct MacDeleteAccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let me: Me
    @State private var password = ""
    @State private var confirm = false
    @State private var busy = false
    @State private var error: LocalizedStringResource?

    var body: some View {
        MacSheetFrame(title: "Delete Account", width: 420) {
            Text("Your account and everything that is only yours is deleted from the server right away: lists you do not share, their tasks and files, and your note collections.")
            Text("Lists and collections you share pass to another member. Tasks you created in other people's lists stay there without your name.")
            Text("This cannot be undone.").fontWeight(.semibold)
            if me.hasPassword {
                SecureField("Password", text: $password).textContentType(.password)
                Text("Enter your password to confirm.").font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
        } actions: {
            if busy { ProgressView().controlSize(.small) }
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Delete Account…", role: .destructive) { confirm = true }
                .disabled(busy || (me.hasPassword && password.isEmpty))
        }
        .confirmationDialog("Delete the account for good?", isPresented: $confirm) {
            Button("Delete Account", role: .destructive) { delete() }
        } message: { Text("This cannot be undone.") }
    }

    private func delete() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await model.deleteAccount(password: me.hasPassword ? password : nil) } catch let e {
                error = switch e.code {
                case "wrong_password": "The password is wrong."
                case "last_admin": "You are the last administrator. Make someone else an administrator first."
                default: "The account was not deleted. Check the connection and try again."
                }
            }
        }
    }
}

private struct MacDevicesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var devices: [UserDevice]?
    @State private var removing: UserDevice?
    @State private var failed = false

    var body: some View {
        MacSheetFrame(title: "Signed-in devices", width: 460) {
            if let devices {
                MacPickerRows {
                    // this Mac first
                    ForEach(devices.filter { $0.id == model.deviceId } + devices.filter { $0.id != model.deviceId }) { d in row(d) }
                }
            } else if failed {
                Text("The server cannot be reached. Try again with a connection.").foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            }
        } actions: {
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        }
        .task { await load() }
        .confirmationDialog(Text("Sign out “\(removing.map(name) ?? "")”?"), isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } },
                            presenting: removing) { d in
            Button("Sign Out", role: .destructive) {
                Task {
                    do { try await model.revokeDevice(d.id); await load() } catch { failed = true; devices = nil }
                }
            }
        } message: { _ in Text("That device has to sign in again.") }
    }

    private func load() async {
        do { devices = try await model.devices(); failed = false } catch { failed = devices == nil }
    }

    private func name(_ d: UserDevice) -> String { d.name ?? d.platform }

    private func row(_ d: UserDevice) -> some View {
        EKRow {
            Image(systemName: ["macos", "windows", "linux", "web"].contains(d.platform) ? "laptopcomputer" : "iphone")
                .foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name(d))
                Text(verbatim: detail(d)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if d.id == model.deviceId {
                Text("This Mac").foregroundStyle(.secondary)
            } else {
                Button("Sign Out…") { removing = d }
            }
        }
    }

    private func detail(_ d: UserDevice) -> String {
        let platform = ["ios": "iOS", "macos": "macOS", "android": "Android", "web": "Web"][d.platform] ?? d.platform
        var parts = [platform]
        if let v = d.appVersion { parts.append(String(localized: "version \(v)")) }
        if let at = d.lastSyncAt.flatMap(parseInstant) {
            parts.append(String(localized: "synced \(at.formatted(.relative(presentation: .named)))"))
        }
        return parts.joined(separator: " · ")
    }
}

private struct ReminderSettings: View {
    @Environment(AppModel.self) private var model
    let me: Me
    @AppStorage(MacPrefs.alarmWindow) private var alarmWindow = true
    @AppStorage(MacPrefs.alarmSound) private var alarmSound = true
    @AppStorage(MacPrefs.alarmSoundName) private var soundName = "Glass"
    @AppStorage(MacPrefs.alarmOverFullScreen) private var overFullScreen = true
    @AppStorage(ReminderScheduler.snoozeKey) private var snooze = Reminders.snoozeMinutes
    @State private var allowed: Bool?
    @State private var timeSensitive = false
    @State private var preview: NSSound?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button("Open System Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=cz.remio.app") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(allowed == false ? Color.orange : .green).frame(width: 8, height: 8).accessibilityHidden(true)
                        if allowed == false { Text("Notifications are off, reminders will not arrive") }
                        else if timeSensitive { Text("Allowed, time sensitive on") }
                        else { Text("Notifications are allowed") }
                    }
                }
            } header: { Text("Notifications") } footer: {
                Text("When notifications are off, remio shows it here in orange and reminders do not arrive.")
            }
            Section("Defaults") {
                DatePicker("All-day reminders at", selection: Binding {
                    DateText.timeDate(me.prefs?.allDayTime ?? "09:00") ?? Date()
                } set: { d in save { try await model.updateMe(allDayTime: DateText.hhmm(d)) } }, displayedComponents: .hourAndMinute)
                Toggle("Notify me of assigned tasks", isOn: Binding { me.prefs?.notifyAssigned ?? true } set: { v in
                    save { try await model.updateMe(notifyAssigned: v) }
                })
                Picker("Snooze by", selection: $snooze) {
                    ForEach([5, 10, 15, 30, 60], id: \.self) { m in Text("\(m) minutes").tag(m) }
                }
            }
            Section {
                Toggle("Show a window with sound while remio runs", isOn: $alarmWindow)
                LabeledContent("Sound") {
                    Button {
                        preview?.stop()
                        preview = NSSound(named: soundName)
                        preview?.play()
                    } label: { Image(systemName: "speaker.wave.2") }
                    .accessibilityLabel(Text("Play the sound"))
                    Picker("Sound", selection: $soundName) {
                        Text("None").tag("")
                        ForEach(AlarmClock.sounds, id: \.self) { Text(verbatim: $0).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                .disabled(!alarmWindow)
                Toggle("Window over other apps even in full screen", isOn: $overFullScreen).disabled(!alarmWindow)
            } header: { Text("Urgent reminders") } footer: {
                Text("The notification always comes and repeats 5 times, 2 minutes apart, until you complete or snooze it. The Mac has no alarms like the iPhone, so the window and its sound need remio running.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 560)
        .task {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            allowed = s.authorizationStatus == .notDetermined ? nil : [.authorized, .provisional].contains(s.authorizationStatus)
            timeSensitive = s.timeSensitiveSetting == .enabled
            if !alarmSound { soundName = ""; alarmSound = true } // the former switch "Play a sound"
        }
        .onChange(of: alarmWindow) { model.scheduleReplan() }
        .onChange(of: snooze) { model.reminders.registerCategories() }
        .alert("The change was not saved. Check the connection and try again.", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func save(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch { failed = true } }
    }
}

private struct CalendarSettings: View {
    let me: Me
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                CalendarSettingsRows(me: me) { failed = true }
            } header: { Text("Calendar") } footer: {
                Text("You can still change the calendar when creating an event.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 200)
        .alert("The change was not saved. Check the connection and try again.", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }
}

private struct SyncSettings: View {
    @Environment(AppModel.self) private var model
    @State private var live = false
    @State private var serverVersion: String?
    @State private var copied = false

    private var offline: Bool {
        switch model.syncState {
        case .offline, .failed, .authRequired: true
        default: false
        }
    }

    var body: some View {
        Form {
            if offline {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "wifi.slash").foregroundStyle(.orange).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Cannot connect to the server").fontWeight(.semibold)
                            if let url = model.serverURL {
                                Text("\(ServerAddress.display(url)) does not answer.").font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Try Again") { model.syncNow() }.buttonStyle(.borderedProminent)
                    }
                }
                .listRowBackground(Color.orange.opacity(0.12))
            }
            Section {
                LabeledContent("Status") { SyncStatusLabel(state: model.syncState, pending: model.summary.pending) }
                LabeledContent("Waiting to be sent") {
                    if model.summary.pending == 0 { Text("Nothing") } else { Text("\(model.summary.pending) changes") }
                }
                let titles = model.summary.pending > 0 ? model.pendingTitles() : []
                if !titles.isEmpty {
                    Text(verbatim: titles.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                LabeledContent("Last successful sync") {
                    if let at = model.lastSync { Text(at, format: .dateTime.day().month().hour().minute()) } else { Text("never") }
                }
                LabeledContent("Live changes from other devices") { Text(live && !offline ? "Connected" : "Disconnected") }
            } header: { Text("Status") } footer: {
                Text("remio works offline. Reminders still ring, and changes are sent once the connection is back. The dot: green synced, blue syncing, orange waiting, red error.")
            }
            Section("Synchronization") {
                LabeledContent("Sync now") {
                    Text(verbatim: "⌘R").foregroundStyle(.secondary)
                    Button("Synchronize") { model.syncNow() }.disabled(model.syncState == .syncing)
                }
                LabeledContent("Notes offline") { Text("Opened notes stay on the Mac") }
            }
            Section("Diagnostics") {
                LabeledContent("Information for support (without the content of tasks and notes)") {
                    Button(copied ? "Copied" : "Copy", action: copyInfo)
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 560)
        .task {
            serverVersion = try? await model.api?.health().version
            while !Task.isCancelled {
                live = await model.api?.liveConnected ?? false
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func copyInfo() {
        let info = Bundle.main.infoDictionary
        let lines = [
            "remio \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Server: \(model.serverURL.map(ServerAddress.display) ?? "-") \(serverVersion ?? "?")",
            "Sync: \(String(describing: model.syncState)), live \(live), waiting \(model.summary.pending)",
            "Last sync: \(model.lastSync?.ISO8601Format() ?? "never")",
            "Lists: \(model.summary.lists), tasks: \(model.summary.tasks)",
        ]
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        copied = true
    }
}

#endif
