import RemioCore
import SwiftUI

/// What the Add Calendar menu adds from outside (D-093, D-104).
enum CalAddKind: String, Identifiable {
    case subscription, holidays, caldav
    var id: String { rawValue }
}

/// Adding a calendar from outside: an address to subscribe to, the holidays of a country, or the calendars of a CalDAV
/// account. As `CalAdd.svelte` on the web; the new calendar's settings open when it is added.
struct CalAddView: View {
    @Environment(AppModel.self) private var model
    let kind: CalAddKind
    var close: () -> Void
    /// The calendar added, for its settings.
    var added: (String) -> Void = { _ in }

    @State private var error: String?
    @State private var busy = false
    // subscription and CalDAV
    @State private var url = ""
    @State private var name = ""
    #if os(macOS)
    @State private var color = ""
    @State private var refreshMin = 60
    #endif
    // holidays
    @State private var regions: [HolidayRegion]?
    @State private var region = ""
    // CalDAV
    @State private var accounts: [CalDavAccount] = []
    @State private var user = ""
    @State private var password = ""
    @State private var account: (id: String, host: String, username: String, remote: [CalDavRemote])?
    @State private var chosen: Set<String> = []

    var body: some View {
        content
            .interactiveDismissDisabled(busy)
            .task { await load() }
            .onChange(of: error) { _, e in if let e { AccessibilityNotification.Announcement(e).post() } }
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        MacSheetPage(title: title) {
            switch kind {
            case .subscription: macSubscription
            case .holidays: macHolidays
            case .caldav: if let account { macChoose(account) } else { macSignIn }
            }
            if let error {
                MacFootnote(text: Text(verbatim: error), color: .red)
            }
        } footer: {
            Button("Cancel", action: close).buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction).disabled(busy)
            // a sign-in that cannot be sent yet is a plain button (A2MacPridatCaldavPrihlaseni)
            confirm.buttonStyle(EKButtonStyle(primary: !(kind == .caldav && account == nil && signInBlocked)))
                .keyboardShortcut(.defaultAction)
        }
        .onAppear { if color.isEmpty { color = model.nextCalendarColor } }
        #else
        Form {
            switch kind {
            case .subscription: subscription
            case .holidays: holidays
            case .caldav: if let account { caldavChoose(account) } else { caldavSignIn }
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(title)
        .titleMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close).disabled(busy) }
            ToolbarItem(placement: .confirmationAction) { confirm }
        }
        #endif
    }

    private var title: Text {
        switch kind {
        case .subscription: Text("Subscribe to an Address")
        case .holidays: Text("Holidays")
        case .caldav: Text("CalDAV Account")
        }
    }

    @ViewBuilder private var confirm: some View {
        if busy {
            ProgressView()
        } else {
            switch kind {
            case .subscription:
                Button("Subscribe") { subscribe() }.disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
            case .holidays:
                Button("Add") { addHolidays() }.disabled(region.isEmpty)
            case .caldav:
                if account != nil {
                    Button("Connect (\(chosen.count))") { connect() }.disabled(chosen.isEmpty)
                } else {
                    Button("Sign In") { signIn() }.disabled(signInBlocked)
                }
            }
        }
    }

    private var signInBlocked: Bool {
        url.trimmingCharacters(in: .whitespaces).isEmpty || user.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty
    }

    // MARK: subscription

    @ViewBuilder private var subscription: some View {
        Section {
            TextField("Address", text: $url, prompt: Text(verbatim: "https://… / webcal://…"))
                .keyboard(.url).capitalization(.never).autocorrectionDisabled()
                .onSubmit(subscribe)
            TextField("Name", text: $name, prompt: Text("From the calendar"))
        } footer: {
            Text("The address of an .ics calendar (Google, iCloud, Outlook, timetables). The server fetches it and the events are read-only.")
        }
    }

    private func subscribe() {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines), n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, !busy else { return }
        #if os(macOS)
        let c = color, r = refreshMin
        run { try await model.subscribeCalendar(url: u, name: n.isEmpty ? nil : n, color: c, refreshMin: r == 60 ? nil : r) }
        #else
        run { try await model.subscribeCalendar(url: u, name: n.isEmpty ? nil : n) }
        #endif
    }

    // MARK: holidays

    @ViewBuilder private var holidays: some View {
        Section {
            if let regions {
                Picker("Country", selection: $region) {
                    ForEach(regions) { Text($0.name).tag($0.code) }
                }
                .disabled(regions.isEmpty)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } footer: {
            Text("Public holidays as a read-only calendar. Later years are added on their own.")
        }
    }

    private func addHolidays() {
        guard !region.isEmpty, !busy else { return }
        let r = region
        run { try await model.addHolidays(region: r) }
    }

    // MARK: CalDAV

    @ViewBuilder private var caldavSignIn: some View {
        if !accounts.isEmpty {
            Section("Connected Accounts") {
                ForEach(accounts) { a in
                    Button { open(a) } label: {
                        LabeledContent { Text(a.host) } label: { Text(a.username).foregroundStyle(.primary) }
                            .contentShape(.rect)
                    }
                    .frame(minHeight: touchTarget)
                    .disabled(busy)
                }
            }
        }
        Section {
            TextField("Server", text: $url, prompt: Text(verbatim: "https://cloud.example.com"))
                .keyboard(.url).capitalization(.never).autocorrectionDisabled()
            TextField("User", text: $user)
                .capitalization(.never).autocorrectionDisabled()
                #if os(iOS)
                .textContentType(.username)
                #endif
            SecureField("Password", text: $password)
                #if os(iOS)
                .textContentType(.password)
                #endif
                .onSubmit(signIn)
        } header: {
            if !accounts.isEmpty { Text("Or Another Account") }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Nextcloud, iCloud, Fastmail, Radicale and others. Events change in remio, offline too, and the changes are written back to the server.")
                Text("Use an app password, not the account’s main one. remio stores it encrypted and never shows it.")
            }
        }
    }

    private func caldavChoose(_ a: (id: String, host: String, username: String, remote: [CalDavRemote])) -> some View {
        Section {
            if a.remote.isEmpty { Text("The server has no calendar with events.").foregroundStyle(.secondary) }
            ForEach(a.remote) { r in
                let connected = r.connected == true
                Button {
                    if chosen.contains(r.url) { chosen.remove(r.url) } else { chosen.insert(r.url) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: connected || chosen.contains(r.url) ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(connected ? Color.secondary : calendarColor)
                            .accessibilityHidden(true)
                        CalDot(color: r.color.map { Color(hex: $0) } ?? .secondary)
                        Text(r.name).foregroundStyle(.primary).lineLimit(1)
                        Spacer(minLength: 8)
                        if connected { Text("connected").font(.footnote).foregroundStyle(.secondary) }
                        else if r.readOnly == true { Text("View only").font(.footnote).foregroundStyle(.secondary) }
                    }
                    .frame(minHeight: touchTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(connected || busy)
                .accessibilityAddTraits(connected || chosen.contains(r.url) ? .isSelected : [])
            }
        } header: {
            Text("Calendars on \(a.host)")
        }
    }

    private func signIn() {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines), n = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, !n.isEmpty, !password.isEmpty, !busy else { return }
        let pw = password
        password = "" // never kept in the screen longer than the request
        busy = true; error = nil
        Task {
            do throws(APIError) {
                let acc = try await model.caldavSignIn(url: u, username: n, password: pw)
                pick(acc.id, acc.host, acc.username, acc.remote ?? [])
            } catch { self.error = error.sourceMessage }
            busy = false
        }
    }

    private func open(_ a: CalDavAccount) {
        busy = true; error = nil
        Task {
            do throws(APIError) { pick(a.id, a.host, a.username, try await model.caldavRemote(a.id)) } catch { self.error = error.sourceMessage }
            busy = false
        }
    }

    private func pick(_ id: String, _ host: String, _ username: String, _ remote: [CalDavRemote]) {
        account = (id, host, username, remote)
        chosen = Set(remote.filter { $0.connected != true }.map(\.url))
    }

    private func connect() {
        guard let a = account, !busy else { return }
        let picked = a.remote.filter { chosen.contains($0.url) }
        busy = true; error = nil
        Task {
            let r = await model.caldavConnect(a.id, picked)
            busy = false
            if let e = r.error { error = e.sourceMessage }
            else if let id = r.calendarId { finish(id) }
        }
    }

    // MARK: the Mac's pages (A2MacPridatAdresa, A2MacPridatCaldav)

    #if os(macOS)
    @ViewBuilder private var macSubscription: some View {
        VStack(spacing: 5) {
            EKGroup {
                addressRow("Address", prompt: String(localized: "https://… or webcal://…")).onSubmit(subscribe)
                EKFieldRow(label: "Title", text: $name, prompt: "From the calendar")
                EKValueRow(label: "Color") { CalColorPicker(color: $color) }
            }
            MacFootnote(text: Text("Google, iCloud, Outlook and school timetables provide an .ics address. The server downloads the events and they are read-only."))
        }
        EKGroup {
            EKValueRow(label: "Refresh") {
                EKPopUp(value: CalendarShareView.refreshLabel(refreshMin), label: "Refresh") {
                    Picker("Refresh", selection: $refreshMin) {
                        ForEach(CalendarShareView.refreshSteps, id: \.self) { Text(CalendarShareView.refreshLabel($0)).tag($0) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
            }
        }
    }

    /// As EKFieldRow, but the prompt stays plain text: a localized key would turn an address in it into a link.
    private func addressRow(_ label: LocalizedStringKey, prompt: String) -> some View {
        EKRow {
            Text(label).foregroundStyle(EK.muted).frame(width: 80, alignment: .leading).accessibilityHidden(true)
            TextField(text: $url, prompt: Text(verbatim: prompt).foregroundStyle(EK.muted)) { Text(label) }
                .textFieldStyle(.plain).labelsHidden().autocorrectionDisabled()
        }
    }

    @ViewBuilder private var macHolidays: some View {
        VStack(spacing: 5) {
            EKGroup {
                if let regions {
                    EKValueRow(label: "Country") {
                        EKPopUp(value: regions.first { $0.code == region }?.name ?? "", label: "Country") {
                            Picker("Country", selection: $region) {
                                ForEach(regions) { Text($0.name).tag($0.code) }
                            }
                            .pickerStyle(.inline).labelsHidden()
                        }
                        .disabled(regions.isEmpty)
                    }
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: EK.row)
                }
            }
            MacFootnote(text: Text("Public holidays as a read-only calendar. Later years are added on their own."))
        }
    }

    @ViewBuilder private var macSignIn: some View {
        if !accounts.isEmpty {
            EKGroup(heading: "Connected Accounts") {
                ForEach(accounts) { a in
                    Button { open(a) } label: {
                        EKRow {
                            Text(verbatim: a.username)
                            Spacer(minLength: 8)
                            Text(verbatim: a.host).foregroundStyle(EK.muted)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
            }
        }
        VStack(spacing: 5) {
            EKGroup(heading: accounts.isEmpty ? nil : "Or Another Account") {
                addressRow("Server", prompt: "https://cloud.example.com")
                EKFieldRow(label: "User", text: $user, prompt: "")
                EKRow {
                    Text("Password").foregroundStyle(EK.muted).frame(width: 80, alignment: .leading).accessibilityHidden(true)
                    SecureField(text: $password) { Text("Password") }
                        .textFieldStyle(.plain).labelsHidden()
                        .onSubmit(signIn)
                }
            }
            MacFootnote(text: Text("Nextcloud, iCloud, Fastmail, Radicale and others. Events change in remio, offline too, and the changes are written back to the server."))
            MacFootnote(text: Text("Use an app password, not the account’s main one. remio stores it encrypted and never shows it."))
                .padding(.top, 10) // a paragraph of its own
        }
    }

    @ViewBuilder private func macChoose(_ a: (id: String, host: String, username: String, remote: [CalDavRemote])) -> some View {
        EKGroup {
            EKRow {
                Image(systemName: "server.rack").foregroundStyle(EK.muted).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: a.username).lineLimit(1)
                    Text(verbatim: a.host).font(.system(size: 11)).foregroundStyle(EK.muted).lineLimit(1)
                }
                .padding(.leading, 3)
                Spacer(minLength: 8)
                Text("Signed In").foregroundStyle(Color.adaptive(light: "#1b7a37", dark: "#5fd07f"))
            }
        }
        VStack(spacing: 5) {
            EKGroup(heading: "Calendars on the Server") {
                if a.remote.isEmpty { EKRow { Text("The server has no calendar with events.").foregroundStyle(EK.muted) } }
                ForEach(a.remote) { r in
                    let connected = r.connected == true
                    let on = connected || chosen.contains(r.url)
                    let tint = connected ? Color(hex: "#8e8e93") : r.color.map { Color(hex: $0) } ?? Color(hex: "#0066cc")
                    Button {
                        if chosen.contains(r.url) { chosen.remove(r.url) } else { chosen.insert(r.url) }
                    } label: {
                        EKRow {
                            RoundedRectangle(cornerRadius: 4).fill(on ? tint : .clear)
                                .overlay {
                                    if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
                                    else { RoundedRectangle(cornerRadius: 4).strokeBorder(tint, lineWidth: 1.5) }
                                }
                                .frame(width: 15, height: 15)
                                .accessibilityHidden(true)
                            Text(verbatim: r.name).lineLimit(1).padding(.leading, 3)
                            Spacer(minLength: 8)
                            if connected { Text("already connected").foregroundStyle(EK.muted) }
                            else if r.readOnly == true { Text("read-only").foregroundStyle(EK.muted) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(connected || busy)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            MacFootnote(text: Text("Changes are written back to the server, including ones made offline."))
        }
    }
    #endif

    // MARK: plumbing

    private func load() async {
        switch kind {
        case .holidays:
            do throws(APIError) {
                let list = try await model.holidayRegions()
                regions = list
                let guess = (Locale.current.region?.identifier ?? "").uppercased()
                region = list.first { $0.code.uppercased() == guess }?.code ?? list.first?.code ?? ""
            } catch { regions = []; self.error = error.sourceMessage }
        case .caldav:
            accounts = (try? await model.caldavAccounts()) ?? []
        case .subscription: break
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> String) {
        busy = true; error = nil
        Task {
            do {
                let id = try await work()
                busy = false
                finish(id)
            } catch {
                busy = false
                self.error = (error as? APIError)?.sourceMessage ?? String(localized: "Something went wrong. Try again.")
            }
        }
    }

    private func finish(_ id: String) {
        close()
        added(id)
    }
}
