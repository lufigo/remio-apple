#if os(iOS)
import RemioCore
import SwiftUI
import UserNotifications

/// The pages of the settings: the categories of the first level and what opens from them.
enum SettingsRoute: Hashable {
    case account, reminders, notes, calendar, sync, app
    case profile, caldav, notesTrash, deleteAccount
}

/// The settings sheet (artifact NastIphone*, NastIpad*): categories with pages under them. On iPhone and in a narrow window
/// a stack; on iPad the categories stay in a panel on the left and the page is beside them.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let me: Me
    /// The open category first, then the pages in it; both layouts share it, so resizing the window keeps the place.
    @State private var path: [SettingsRoute] = []
    @State private var apps = CalendarApps()

    var body: some View {
        GeometryReader { geo in
            if isPad && geo.size.width >= 640 { columns } else { stack }
        }
        .presentationSizing(SettingsSizing())
        // back from Safari or the system Settings: the profile made a new password
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await apps.load(model) } } }
        .sheet(item: $apps.fresh) { p in FreshPasswordSheet(password: p) }
    }

    private var stack: some View {
        NavigationStack(path: $path) {
            List {
                Section { NavigationLink(value: SettingsRoute.account) { profile } }
                Section { category(.reminders); category(.notes); category(.calendar) }
                Section { category(.sync) }
                Section { category(.app) }
            }
            .navigationTitle("Settings")
            .titleMode(.large)
            .toolbar { closeButton }
            .navigationDestination(for: SettingsRoute.self) { page($0) }
        }
    }

    private var columns: some View {
        let root = path.first ?? .reminders
        return HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Settings").font(.title.bold()).padding(.horizontal, 10).padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                    sidebarRow(.account, current: root) { profile }.padding(.bottom, 8)
                    ForEach([SettingsRoute.reminders, .notes, .calendar, .sync, .app], id: \.self) { r in
                        sidebarRow(r, current: root) { CategoryLabel(route: r) }
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 18)
            }
            .frame(width: 268)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
            .padding([.leading, .vertical], 10)
            NavigationStack(path: Binding { Array(path.dropFirst()) } set: { path = [root] + $0 }) {
                page(root).navigationDestination(for: SettingsRoute.self) { page($0) }
            }
            .id(root) // another category starts at its first page, without an animation
        }
        .background(Color(.systemGroupedBackground))
    }

    private var profile: some View {
        HStack(spacing: 12) {
            InitialCircle(name: me.displayName, font: .title3, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: me.displayName).font(.headline)
                if let email = me.email { Text(verbatim: email).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func category(_ r: SettingsRoute) -> some View {
        NavigationLink(value: r) { CategoryLabel(route: r) }
    }

    private func sidebarRow(_ r: SettingsRoute, current: SettingsRoute, @ViewBuilder label: () -> some View) -> some View {
        Button { path = [r] } label: {
            label()
                .fontWeight(r == current ? .semibold : nil)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.horizontal, 10)
                .background(r == current ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 16))
                .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(r == current ? .isSelected : [])
    }

    @ToolbarContentBuilder private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { model.settingsShown = false } label: { Label("Close", systemImage: "xmark") }
                .keyboardShortcut(.cancelAction)
        }
    }

    private func page(_ r: SettingsRoute) -> some View {
        Group {
            switch r {
            case .account: AccountPage(me: me)
            case .reminders: RemindersPage(me: me)
            case .notes: NotesPage()
            case .calendar: CalendarPage(me: me, connect: { path = [.sync, .profile] })
            case .sync: SyncPage(apps: apps)
            case .app: AppPage()
            case .profile: ProfilePage(apps: apps)
            case .caldav: CaldavPage(apps: apps)
            case .notesTrash: if let store = model.notes { NotesTrashView(store: store) }
            case .deleteAccount: DeleteAccountView(me: me)
            }
        }
        .titleMode(.inline)
        .contentMargins(.top, 8, for: .scrollContent)
        .toolbar { closeButton }
    }
}

/// On iPad wide enough for the categories beside the page; an iPhone shows its usual sheet.
private struct SettingsSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        // wider than the window, the system would stretch the sheet over the whole screen (iPad in portrait)
        let window = MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds.width }.first ?? 860
        }
        return ProposedViewSize(width: min(860, window - 64), height: 660)
    }
}

/// The coloured symbol and the name of a category.
private struct CategoryLabel: View {
    let route: SettingsRoute

    var body: some View {
        HStack(spacing: 14) {
            SymbolTile(symbol: symbol, color: color)
            Text(title)
        }
    }

    private var title: LocalizedStringKey {
        switch route {
        case .reminders: "Reminders"
        case .notes: "Notes"
        case .calendar: "Calendar"
        case .sync: "Synchronization"
        default: "App"
        }
    }

    private var symbol: String {
        switch route {
        case .reminders: "bell.fill"
        case .notes: "doc.text.fill"
        case .calendar: "calendar"
        case .sync: "arrow.triangle.2.circlepath"
        default: "gearshape.fill"
        }
    }

    private var color: Color {
        switch route {
        case .reminders: Color(hex: "#0066cc")
        case .notes: Color(hex: "#a85d00")
        case .calendar: Color(hex: "#c3261c")
        case .sync: Color(hex: "#1b7a37")
        default: Color(hex: "#636366")
        }
    }
}

private struct SymbolTile: View {
    let symbol: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var side = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.5, weight: .semibold)).foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(color, in: .rect(cornerRadius: side * 0.25))
            .padding(.vertical, -4) // the row stays as high as one without a tile
            .accessibilityHidden(true)
    }
}

private struct InitialCircle: View {
    let name: String
    let font: Font
    let size: CGFloat
    @ScaledMetric private var scale = 1.0

    var body: some View {
        let side = size * min(scale, 1.6)
        return Text(verbatim: String(name.prefix(1)).uppercased())
            .font(font.weight(.semibold)).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.5).frame(width: side, height: side).background(Color(hex: "#0066cc"), in: .circle)
            .accessibilityHidden(true)
    }
}

/// "Change in Settings": language and permissions belong to the system.
private struct SystemSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Change in Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}

// MARK: pages

/// Who is signed in, the name and the password, signing out and deleting the account (D-069).
private struct AccountPage: View {
    @Environment(AppModel.self) private var model
    let me: Me
    @State private var name = ""
    @FocusState private var naming: Bool
    @State private var password = false
    @State private var asking = false
    @State private var signingOut = false
    @State private var failed = false

    private var providerOwnsName: Bool { me.oidc && !me.hasPassword } // D-075

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    InitialCircle(name: me.displayName, font: .largeTitle, size: 72)
                    Text(verbatim: me.displayName).font(.title2.weight(.semibold))
                    if let email = me.email { Text(verbatim: email).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6) }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                if !providerOwnsName {
                    FieldRow(label: "Name") {
                        TextField("Name", text: $name)
                            .textContentType(.name)
                            .focused($naming).submitLabel(.done)
                            .onChange(of: naming) { _, on in if !on { rename() } }
                    }
                }
                LabeledContent("Sign-in", value: providerOwnsName ? String(localized: "Sign-in provider") : String(localized: "Email and password"))
                if me.role == "admin" { LabeledContent("Role", value: String(localized: "Administrator")) }
                if me.hasPassword || me.email != nil {
                    Button(me.hasPassword ? "Change Password…" : "Set a Password…") { password = true }
                }
            }
            Section {
                Button("Sign out") { if model.summary.pending > 0 { asking = true } else { signOut() } }
                    .disabled(signingOut)
                    .confirmationDialog("Sign out?", isPresented: $asking, titleVisibility: .visible) {
                        Button("Sign out", role: .destructive) { signOut() }
                    } message: {
                        Text("\(model.summary.pending) changes have not been sent yet and will be lost.")
                    }
            }
            Section {
                NavigationLink(value: SettingsRoute.deleteAccount) { Text("Delete Account…").foregroundStyle(.red) }
            } footer: {
                Text("Deletes the account and your data on the server for good. Shared lists and collections pass to another member.")
            }
        }
        .navigationTitle("Account")
        .onAppear { name = me.displayName }
        .sheet(isPresented: $password) { PasswordSheet(hasPassword: me.hasPassword) }
        .saveFailedAlert($failed)
    }

    private func rename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { name = me.displayName; return }
        guard n != me.displayName else { return }
        Task { do { try await model.updateMe(displayName: n) } catch { failed = true } }
    }

    private func signOut() {
        signingOut = true
        Task { await model.signOut() }
    }
}

private struct RemindersPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let me: Me
    @State private var notifications: Bool?
    @State private var alarms: Bool?
    @State private var failed = false

    var body: some View {
        List {
            Section {
                DatePicker("All-day reminders", selection: Binding {
                    DateText.timeDate(me.prefs?.allDayTime ?? "09:00") ?? Date()
                } set: { d in save { try await model.updateMe(allDayTime: DateText.hhmm(d)) } }, displayedComponents: .hourAndMinute)
                Toggle("Notify me of assigned tasks", isOn: Binding { me.prefs?.notifyAssigned ?? true } set: { v in
                    save { try await model.updateMe(notifyAssigned: v) }
                })
            } footer: {
                Text("remio reminds you of all-day tasks at this time.")
            }
            Section {
                LabeledContent("Notifications") { permission(notifications, allowed: Text("Allowed")) }
                if #available(iOS 26.1, *) { LabeledContent("Urgent reminders") { permission(alarms, allowed: Text("Allowed (urgent)")) } }
                SystemSettingsButton()
            } header: {
                if isPad { Text("On This iPad") } else { Text("On This iPhone") }
            } footer: {
                if notifications == false { Text("Notifications are off, reminders will not arrive") }
                else if #available(iOS 26.1, *), alarms != false { Text("Urgent reminders sound even in silent mode.") }
            }
        }
        .navigationTitle("Reminders")
        .task { await check() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await check() } } } // back from Settings
        .saveFailedAlert($failed)
    }

    @ViewBuilder private func permission(_ state: Bool?, allowed: Text) -> some View {
        switch state {
        case true?: allowed
        case false?:
            HStack(spacing: 6) { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true); Text("Off") }
                .foregroundStyle(.orange)
        case nil: Text("Not asked yet") // remio asks with the first reminder
        }
    }

    private func check() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notifications = status == .notDetermined ? nil : status != .denied
        alarms = ReminderScheduler.alarmsAllowed
    }

    private func save(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch { failed = true } }
    }
}

private struct NotesPage: View {
    @Environment(AppModel.self) private var model
    @State private var importing: ImportTarget?
    @State private var busy = false
    @State private var notice: LocalizedStringResource?

    var body: some View {
        List {
            if let store = model.notes {
                Section("Content") {
                    // the row asks where to; the picker of files comes after
                    Menu {
                        Section("Import into") {
                            ForEach(collections(store)) { c in
                                Button { importing = ImportTarget(collectionId: c.id, parentId: nil) } label: { Text(verbatim: c.name) }
                            }
                        }
                    } label: {
                        HStack {
                            TwoLines(title: "Import Markdown…", detail: "An .md file or a ZIP, you choose the collection")
                            Spacer()
                            if busy { ProgressView() } else { Image(systemName: "square.and.arrow.down").foregroundStyle(.tint).accessibilityHidden(true) }
                        }
                        .contentShape(.rect)
                    }
                    .foregroundStyle(.primary)
                    .disabled(busy || collections(store).isEmpty)
                }
                Section {
                    NavigationLink(value: SettingsRoute.notesTrash) {
                        LabeledContent {
                            Text(store.trash.collections.count + store.trash.nodes.count, format: .number)
                        } label: {
                            TwoLines(title: "Notes Trash", detail: "Removed for good after 30 days")
                        }
                    }
                }
            }
        }
        .navigationTitle("Notes")
        .task { await model.notes?.refresh() }
        .sheet(item: $importing) { target in
            DocumentPicker(types: NoteTransfer.importTypes) { url in
                importing = nil
                guard let url, let store = model.notes else { return }
                busy = true
                Task {
                    notice = await NoteTransfer.importFile(store, url, into: target)
                    busy = false
                }
            }
            .ignoresSafeArea()
        }
        .alert(Text(notice ?? ""), isPresented: Binding { notice != nil } set: { if !$0 { notice = nil } }) { Button("OK", role: .cancel) {} }
    }

    private func collections(_ store: NotesStore) -> [NoteCollection] { (store.tree?.collections ?? []).filter(\.canEdit) }
}

private struct CalendarPage: View {
    let me: Me
    let connect: () -> Void
    @State private var failed = false

    var body: some View {
        List {
            Section {
                CalendarSettingsRows(me: me) { failed = true }
            } footer: {
                Text("You can still change the calendar when creating an event.")
            }
            Section("Related") {
                Button(action: connect) {
                    HStack {
                        TwoLines(title: "Apple Calendar", detail: "Set it up in Synchronization")
                        Spacer()
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .foregroundStyle(.primary)
            }
        }
        .navigationTitle("Calendar")
        .saveFailedAlert($failed)
    }
}

private struct SyncPage: View {
    @Environment(AppModel.self) private var model
    @Bindable var apps: CalendarApps
    @State private var revoking: AppPassword?

    var body: some View {
        List {
            Section {
                LabeledContent("Status") { SyncStatusLabel(state: model.syncState, pending: model.summary.pending) }
                Button("Sync now") { model.syncNow() }.disabled(model.syncState == .syncing)
            } footer: {
                VStack(alignment: .leading) {
                    if let at = model.lastSync { Text("Last sync: \(at.formatted(.relative(presentation: .named)))") }
                    Text("On this device: lists \(model.summary.lists), tasks \(model.summary.tasks)")
                }
            }
            if let error = apps.error { Section { Text(error).foregroundStyle(.red) } }
            if apps.enabled {
                Section {
                    NavigationLink(value: SettingsRoute.profile) {
                        HStack(spacing: 12) {
                            SymbolTile(symbol: "calendar", color: Color(hex: "#c3261c"))
                            TwoLines(title: "Apple Calendar and Reminders", detail: "Set up by a profile, password included")
                        }
                    }
                } header: { Text("In Apple's Apps") } footer: {
                    Text("Calendars and lists from remio show up in Apple's apps. Changes there come back.")
                }
                Section("Other Apps") {
                    NavigationLink(value: SettingsRoute.caldav) {
                        TwoLines(title: "Apps over CalDAV", detail: "Thunderbird and others, by hand with a password")
                    }
                }
                if let items = apps.state?.items, !items.isEmpty {
                    Section("Connected Apps") { ForEach(items) { row($0) } }
                }
            } else {
                Section { Text("The CalDAV server is turned off on this server.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Synchronization")
        .task { await apps.load(model) }
        .refreshable { model.syncNow(); await apps.load(model) }
    }

    private func row(_ item: AppPassword) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.name)
                Text("Last used: \(CalendarApps.used(item.lastUsedAt))").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Revoke", role: .destructive) { revoking = item }
                .buttonStyle(.borderless).foregroundStyle(.red)
                .accessibilityLabel(Text("Revoke the password for “\(item.name)”"))
                // the question points at the button it came from
                .confirmationDialog(Text("Revoke the password for “\(item.name)”?"),
                                    isPresented: Binding { revoking?.id == item.id } set: { if !$0 { revoking = nil } },
                                    titleVisibility: .visible) {
                    Button("Revoke Password", role: .destructive) { Task { await apps.revoke(model, item) } }
                } message: {
                    Text("The app stops syncing right away. To connect it again, create a new password.")
                }
        }
    }
}

/// Apple Calendar and Reminders set up by a profile from Safari (D-106).
private struct ProfilePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let apps: CalendarApps
    @State private var name = isPad ? String(localized: "Calendar on iPad") : String(localized: "Calendar on iPhone")

    var body: some View {
        List {
            Section {
                FieldRow(label: "Connection Name") {
                    TextField("Connection Name", text: $name).submitLabel(.done)
                }
            } footer: {
                Text("The name tells you which connection it is when you want to revoke it.")
            }
            Section {
                Button { Task { await apps.installProfile(model, name: name, openURL: openURL) } } label: {
                    Text("Install Profile").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)
                .disabled(apps.busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } footer: {
                if let error = apps.error { Text(error).foregroundStyle(.red) }
            }
            Section("What Comes Next") {
                step(1, "Allow the download of the profile in Safari.")
                step(2, "Open Settings › Profile Downloaded and install it.")
                step(3, "Calendars and lists from remio appear by themselves.")
            }
        }
        .navigationTitle("Profile for Apple")
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: { Image(systemName: "\(n).circle.fill").foregroundStyle(.secondary) }
    }
}

private struct CaldavPage: View {
    @Environment(AppModel.self) private var model
    let apps: CalendarApps
    @State private var name = ""

    var body: some View {
        List {
            if let s = apps.state {
                Section("Connection Details") {
                    CopyRow(label: "Server", value: s.serverURL)
                    CopyRow(label: "User Name", value: s.username)
                }
            }
            Section {
                FieldRow(label: "App") {
                    TextField("App", text: $name, prompt: Text("e.g. Thunderbird"))
                        .submitLabel(.done).onSubmit(create)
                }
                Button("Create Password", action: create)
                    .disabled(apps.busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("New Password") } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let error = apps.error { Text(error).foregroundStyle(.red) }
                    Text("You see the password only once. Enter it in the app instead of your account password.")
                }
            }
        }
        .navigationTitle(Text(verbatim: "CalDAV"))
    }

    private func create() { Task { if await apps.create(model, name: name) { name = "" } } }
}

private struct CopyRow: View {
    let label: LocalizedStringKey
    let value: String
    @State private var copied = 0

    var body: some View {
        Button { copyText(value, secret: false); copied += 1 } label: {
            LabeledContent(label) {
                HStack(spacing: 8) {
                    Text(verbatim: value).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "doc.on.doc").foregroundStyle(.tint)
                        .symbolEffect(.bounce, value: copied)
                }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .sensoryFeedback(.success, trigger: copied)
        .accessibilityLabel(Text(label)).accessibilityValue(Text(verbatim: value)).accessibilityHint(Text("Copy"))
    }
}

private struct AppPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                LabeledContent("Language", value: language)
                SystemSettingsButton()
            } footer: {
                Text("Light and dark appearance follow the device.")
            }
            if let url = model.serverURL {
                Section("Server") { LabeledContent("Address") { Text(verbatim: ServerAddress.display(url)) } }
            }
            Section("About") {
                LabeledContent("Version") { Text(verbatim: version) }
                if let url = model.serverURL { Button("Privacy Policy") { openURL(url.appending(path: "privacy")) } }
            }
        }
        .navigationTitle("App")
    }

    private var language: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        let locale = Locale(identifier: code)
        return (locale.localizedString(forLanguageCode: code) ?? code).capitalized(with: locale)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}

/// A quiet label with the field right after it, so the text starts where one begins to type.
private struct FieldRow<Field: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let field: Field
    @ScaledMetric(relativeTo: .body) private var width = 92
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(label).foregroundStyle(.secondary).frame(minWidth: width, alignment: .leading).accessibilityHidden(true)
            field
        }
    }
}

private struct TwoLines: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
    }
}

private extension View {
    func saveFailedAlert(_ shown: Binding<Bool>) -> some View {
        alert("The change was not saved. Check the connection and try again.", isPresented: shown) { Button("OK", role: .cancel) {} }
    }
}
#endif
