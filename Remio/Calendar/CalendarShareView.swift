import RemioCore
import SwiftUI

/// Sharing and settings of one calendar (IpadKalSdileni): members and roles for the owner, leaving for the others,
/// personal settings for everyone, the secret ICS link for the owner (D-091 to D-093, D-103).
struct CalendarShareView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let calendarId: String

    /// The parts of the window (A2MacNastaveni, A2MacSdileni, A2MacZdroj).
    private enum Part: Hashable { case general, sharing, source }
    @State private var part = Part.general
    @State private var name = ""
    @State private var color = ""

    @State private var members: [CalMember]?
    @State private var feed: IcsFeed?
    /// Shown only right after issuing (D-103): the server keeps a hash, not the link.
    @State private var fresh: IcsFeed?
    @State private var copied = false
    @State private var query = ""
    @State private var role = CalRole.read
    @State private var found: [Person]?
    @State private var error: String?
    @State private var askLeave = false
    @State private var askReplace = false
    // where the events come from (D-093, D-104)
    @State private var sub: CalSubscription?
    @State private var dav: CalDavState?
    @State private var srcBusy = false
    @State private var newPassword = ""
    @State private var passwordError: String?
    @State private var askDisconnect = false
    #if os(macOS)
    /// "Add Person" was clicked: the search shows in its place.
    @State private var adding = false
    @FocusState private var searching: Bool
    #endif

    private var c: CalendarT? { model.cal.calMap[calendarId] }
    private var owner: Bool { c?.role == .owner }

    var body: some View {
        content
        .macSheet(width: 660, height: platformMac ? 500 : 520)
        .onAppear { name = c?.name ?? ""; color = c?.color ?? "" }
        .onDisappear(perform: saveLook)
        .task { await load() }
        .task(id: query) { await find() }
        .task(id: sourceKey) { await loadSource() }
        .onChange(of: model.cal.calMap[calendarId] == nil) { if $1 { dismiss() } } // deleted, or left
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        if let c { columns(c) } else { whole } // not measured on the Mac, as AddCalendarView
        #else
        // columns by the sheet's own width, as AddCalendarView
        GeometryReader { g in
            if g.size.width >= 500, let c { columns(c) } else { whole }
        }
        #endif
    }

    private func columns(_ c: CalendarT) -> some View {
        HStack(spacing: 0) {
            SideNav(items: parts(c), selected: $part) {
                #if os(macOS)
                HStack(spacing: 8) { CalDot(color: c.tint, size: 13); Text(c.name).font(.system(size: 14, weight: .bold)).lineLimit(1) }
                    .padding(.horizontal, 9).padding(.top, 2).padding(.bottom, 12)
                #else
                HStack(spacing: 8) { CalDot(color: c.tint, size: 10); Text(c.name).font(.headline).lineLimit(1) }
                    .padding(8)
                #endif
            }
            Divider()
            #if os(macOS)
            dialogs(macPage(c), c)
            #else
            NavigationStack { page(c, all: false) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            #endif
        }
    }

    private var whole: some View {
        NavigationStack {
            if let c { page(c, all: true) } else {
                ContentUnavailableView("Calendar Not Found", systemImage: "calendar.badge.exclamationmark")
            }
        }
    }

    private func parts(_ c: CalendarT) -> [(item: Part, title: LocalizedStringKey, symbol: String)] {
        var p: [(Part, LocalizedStringKey, String)] = [(.general, "General", platformMac ? "gear" : "gearshape"), (.sharing, "Sharing", "person.2")]
        if c.kind != "local" { p.append((.source, "Source", "server.rack")) }
        return p
    }

    /// Name and colour, the owner's to change, saved when the window closes.
    private func saveLook() {
        guard owner, let c, !name.trimmingCharacters(in: .whitespaces).isEmpty, name != c.name || color != c.color else { return }
        model.updateCalendar(c, name: name, color: color)
    }

    /// One part where the column picks it, all of them in one list on the iPhone.
    private func page(_ c: CalendarT, all: Bool) -> some View {
        dialogs(form(c, all: all), c)
    }

    private func form(_ c: CalendarT, all: Bool) -> some View {
        Form {
            if all || part == .general {
                if owner {
                    Section {
                        TextField("Name", text: $name)
                        CalColorPicker(color: $color)
                    }
                }
                mine(c)
            }
            if (all || part == .source) && c.kind != "local" { source(c) }
            if all || part == .sharing {
                membersSection(c)
                if owner, let feed, feed.available { ics(feed) }
            }
            if (all || part == .general) && owner {
                // to the trash with Undo, no question first (D-042)
                Section { Button("Delete Calendar", systemImage: "trash", role: .destructive) { model.deleteCalendar(c) } }
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text(all ? (owner ? "Sharing and Settings" : "Calendar Settings") : parts(c).first { $0.item == part }?.title ?? "General"))
        .titleMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }

    private func dialogs(_ view: some View, _ c: CalendarT) -> some View {
        view
        .confirmationDialog(Text("Leave “\(c.name)”?"), isPresented: $askLeave, titleVisibility: .visible) {
            Button("Leave Calendar", role: .destructive) { run { try await model.removeCalendarMember(model.userId ?? "", from: c.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Only the owner can invite you back.") }
        .confirmationDialog(Text("Replace the link?"), isPresented: $askReplace, titleVisibility: .visible) {
            Button("Replace Link", role: .destructive) { issue(feed?.detail ?? "full") }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The old one stops working and subscriptions in other apps need setting up again.") }
        .confirmationDialog(Text("Disconnect the account on \(dav?.host ?? "")?"), isPresented: $askDisconnect, titleVisibility: .visible) {
            Button("Disconnect Account", role: .destructive) { disconnect() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Its calendars go to the trash in remio and stay on the server.") }
    }

    // MARK: source (D-093, D-104)

    /// Reloads the source's state whenever a sync changes the calendar record.
    private var sourceKey: String { [c?.kind, c?.syncedAt, c?.syncError].map { $0 ?? "" }.joined(separator: "|") }

    @ViewBuilder private func source(_ c: CalendarT) -> some View {
        Section {
            switch c.kind {
            case "holidays":
                Text("Made by remio, they update on their own and cannot be edited.").foregroundStyle(.secondary)
            case "subscription":
                if let url = sub?.url {
                    Text(verbatim: url).font(.footnote.monospaced()).textSelection(.enabled).lineLimit(3)
                }
                Text("The events are read-only. You can copy them to a calendar of your own.").font(.footnote).foregroundStyle(.secondary)
                if owner, let sub {
                    Picker("Refresh", selection: Binding(get: { sub.refreshMin }, set: { setRefresh($0) })) {
                        ForEach(refreshChoices(sub), id: \.self) { Text(Self.refreshLabel($0)).tag($0) }
                    }
                }
                lastSync(sub?.fetchedAt ?? c.syncedAt)
            case "caldav":
                if let dav { LabeledContent("CalDAV Account") { Text(dav.host) } }
                lastSync(dav?.syncedAt ?? c.syncedAt)
                if let n = dav?.pending, n > 0 {
                    Label("Waiting to be sent: \(n)", systemImage: "arrow.up.circle").foregroundStyle(.secondary)
                }
            default:
                EmptyView()
            }
            if let e = c.syncError {
                Label(calSourceMessage(e), systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            if c.kind == "caldav", c.syncError.map(calSourceErrorKey) == "auth", dav?.accountId != nil {
                SecureField("New App Password", text: $newPassword)
                    #if os(iOS)
                    .textContentType(.password)
                    #endif
                    .onSubmit(savePassword)
                Button("Save Password", systemImage: "key") { savePassword() }.disabled(srcBusy || newPassword.isEmpty)
                if let passwordError { Text(passwordError).foregroundStyle(.red) }
            }
            if c.kind != "holidays", owner || (c.kind == "caldav" && c.role == .write) {
                Button(c.kind == "caldav" ? LocalizedStringKey("Sync Now") : LocalizedStringKey("Refresh Now"), systemImage: "arrow.clockwise") { refreshNow() }
                    .disabled(srcBusy)
                if c.kind == "caldav", dav?.accountId != nil {
                    Button("Disconnect Account…", systemImage: "xmark.circle", role: .destructive) { askDisconnect = true }
                }
            }
        } header: {
            Text("Source")
        }
    }

    private func lastSync(_ at: String?) -> some View {
        LabeledContent("Last Synced") {
            Text(at.flatMap(parseInstant).map { $0.formatted(date: .abbreviated, time: .shortened) } ?? String(localized: "never yet"))
        }
    }

    private func refreshChoices(_ s: CalSubscription) -> [Int] {
        Self.refreshSteps.filter { $0 >= (s.refreshMinMin ?? 15) || $0 == s.refreshMin } + (Self.refreshSteps.contains(s.refreshMin) ? [] : [s.refreshMin])
    }

    static let refreshSteps = [15, 30, 60, 180, 360, 720, 1440]

    static func refreshLabel(_ m: Int) -> String {
        if m >= 1440 && m % 1440 == 0 { return m == 1440 ? String(localized: "Once a day") : String(localized: "Every \(m / 1440) days") }
        if m >= 60 && m % 60 == 0 { return m == 60 ? String(localized: "Every hour") : String(localized: "Every \(m / 60) hours") }
        return String(localized: "Every \(m) minutes")
    }

    private func loadSource() async {
        guard let c else { return }
        switch c.kind {
        case "subscription": sub = try? await model.calendarSubscription(c.id)
        case "caldav": dav = try? await model.caldavState(c.id)
        default: break
        }
    }

    private func setRefresh(_ m: Int) {
        run { sub = try await model.setSubscriptionRefresh(calendarId, minutes: m) }
    }

    private func refreshNow() {
        guard let c else { return }
        srcBusy = true
        let kind = c.kind
        run {
            defer { srcBusy = false }
            if kind == "subscription" { sub = try await model.refreshSubscription(calendarId) }
            else if kind == "caldav" { try await model.caldavSync(calendarId); dav = try? await model.caldavState(calendarId) }
        }
    }

    private func savePassword() {
        guard let id = dav?.accountId, !newPassword.isEmpty, !srcBusy else { return }
        let pw = newPassword
        newPassword = "" // never kept in the screen longer than the request
        passwordError = nil
        srcBusy = true
        Task {
            do throws(APIError) {
                try await model.caldavSetPassword(id, password: pw)
                srcBusy = false
                refreshNow()
            } catch {
                srcBusy = false
                passwordError = error.sourceMessage
            }
        }
    }

    private func disconnect() {
        guard let id = dav?.accountId else { return }
        run { try await model.caldavDisconnect(id) }
    }

    // MARK: members

    @ViewBuilder private func membersSection(_ c: CalendarT) -> some View {
        Section {
            if members == nil { ProgressView().frame(maxWidth: .infinity) }
            ForEach(members ?? []) { m in memberRow(m) }
            if owner {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Find People", text: $query)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }
                Picker("Role for New Members", selection: $role) { roleOptions }
                ForEach(found ?? []) { p in
                    HStack {
                        Avatar(name: p.displayName, color: .green)
                        Text(p.displayName)
                        Spacer()
                        Button("Invite") { run { try await model.addCalendarMember(p, role: role, to: c.id); query = ""; await load() } }
                            .buttonStyle(.borderless)
                    }
                    .frame(minHeight: touchTarget)
                }
                if found?.isEmpty == true { Text("No one found").foregroundStyle(.secondary) }
            } else if c.role != .owner {
                Button("Leave Calendar", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { askLeave = true }
            }
        } header: {
            Text("Members")
        } footer: {
            if owner { Text("Can edit changes events, Can view sees details, Busy sees times without titles. Others see private events as Busy.") }
        }
    }

    private func memberRow(_ m: CalMember) -> some View {
        HStack(spacing: 10) {
            Avatar(name: m.displayName, color: m.role == "owner" ? .accentColor : .pink)
            Group { if m.userId == model.userId { Text("\(m.displayName) (you)") } else { Text(verbatim: m.displayName) } }.lineLimit(1)
            Spacer(minLength: 8)
            if m.role == "owner" {
                Text("Owner").foregroundStyle(.secondary)
            } else if owner {
                Picker(selection: Binding(get: { CalRole.of(m.role) }, set: { r in setRole(m, r) })) { roleOptions } label: {
                    Text("Role: \(m.displayName)")
                }
                .labelsHidden()
                .fixedSize()
                Button { run { try await model.removeCalendarMember(m.userId, from: calendarId); await load() } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(minWidth: touchTarget, minHeight: touchTarget)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Remove \(m.displayName)"))
            } else {
                Text(roleTitle(CalRole.of(m.role))).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: touchTarget)
    }

    @ViewBuilder private var roleOptions: some View {
        ForEach([CalRole.write, .read, .busy], id: \.self) { Text(roleTitle($0)).tag($0) }
    }

    private func roleTitle(_ r: CalRole) -> LocalizedStringResource {
        switch r {
        case .owner: "Owner"
        case .write: "Can edit"
        case .read: "Can view"
        case .busy: "Sees busy times only"
        }
    }

    // MARK: just for me

    @ViewBuilder private func mine(_ c: CalendarT) -> some View {
        Section {
            if c.shared {
                Toggle(isOn: Binding(get: { c.notifyChanges }, set: { model.setNotifyChanges(c, $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notify Me About Changes")
                        Text("When others add, change or delete an event.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if c.role != .busy {
                Picker("Alert for Events", selection: Binding(get: { c.defaultAlarms.timed.first }, set: { model.setDefaultAlarms(c, timed: $0, allDay: c.defaultAlarms.allDay.first) })) {
                    Text("None").tag(Int?.none)
                    ForEach(timedAlarms, id: \.self) { Text(CalFormat.alarm($0, allDay: false)).tag(Int?.some($0)) }
                }
                Picker("Alert for All-Day Events", selection: Binding(get: { c.defaultAlarms.allDay.first }, set: { model.setDefaultAlarms(c, timed: c.defaultAlarms.timed.first, allDay: $0) })) {
                    Text("None").tag(Int?.none)
                    ForEach(allDayAlarms, id: \.self) { Text(CalFormat.alarm($0, allDay: true)).tag(Int?.some($0)) }
                }
            }
        } header: {
            Text("Just for Me")
        } footer: {
            if c.role != .busy { Text("For new events in this calendar; others have their own.") }
        }
    }

    // MARK: ICS link (D-093, D-103)

    @ViewBuilder private func ics(_ feed: IcsFeed) -> some View {
        Section {
            if let fresh, let url = fresh.url {
                Text(verbatim: url).font(.footnote.monospaced()).textSelection(.enabled)
                Text("You can see the address only now, the server does not keep it. Copy it.").font(.footnote).foregroundStyle(.secondary)
                Button(copied ? "Copied" : "Copy Link", systemImage: copied ? "checkmark" : "doc.on.doc") { copy(url) }
                if let w = fresh.webcalUrl.flatMap(URL.init(string:)) {
                    Link(destination: w) { Label("Subscribe in a Calendar App", systemImage: "calendar.badge.plus") }
                }
            }
            if feed.enabled {
                Picker("Detail", selection: Binding(get: { feed.detail ?? "full" }, set: { setDetail($0) })) {
                    Text("Full events").tag("full")
                    Text("Busy times only").tag("busy")
                }
                LabeledContent("Last Fetched") {
                    Text(feed.fetchedAt.flatMap(parseInstant).map { $0.formatted(date: .abbreviated, time: .shortened) } ?? String(localized: "never yet"))
                }
                Button("Replace Link…", systemImage: "arrow.triangle.2.circlepath") { askReplace = true }
                Button("Turn Link Off", systemImage: "xmark.circle", role: .destructive) { stop() }
            } else {
                Button("Create Link", systemImage: "link") { issue("full") }
            }
        } header: {
            Text("ICS Link")
        } footer: {
            if !feed.enabled { Text("A secret link to subscribe to the calendar in another app. Anyone who has it can see the calendar.") }
        }
    }

    // MARK: the Mac's parts (A2MacNastaveni, A2MacSdileni, A2MacZdroj)

    #if os(macOS)
    private func macPage(_ c: CalendarT) -> some View {
        MacSheetPage(title: Text(parts(c).first { $0.item == part }?.title ?? "General")) {
            switch part {
            case .general: macGeneral(c)
            case .sharing: macSharing(c)
            case .source: macSource(c)
            }
            if let error {
                MacFootnote(text: Text(verbatim: error), color: .red)
            }
        } footer: {
            Button("Done") { dismiss() }.buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
        }
        .onExitCommand { dismiss() }
    }

    @ViewBuilder private func macGeneral(_ c: CalendarT) -> some View {
        if owner {
            EKGroup {
                EKFieldRow(label: "Title", text: $name, prompt: "")
                EKValueRow(label: "Color") { CalColorPicker(color: $color) }
            }
        }
        if c.role != .busy {
            EKGroup(heading: "Just for Me · New Events") {
                EKValueRow(label: "Reminder") {
                    MacAlarmPopUp(value: c.defaultAlarms.timed.first, allDay: false, label: "Reminder") {
                        model.setDefaultAlarms(c, timed: $0, allDay: c.defaultAlarms.allDay.first)
                    }
                }
                EKValueRow(label: "All-Day Events") {
                    MacAlarmPopUp(value: c.defaultAlarms.allDay.first, allDay: true, label: "All-Day Events") {
                        model.setDefaultAlarms(c, timed: c.defaultAlarms.timed.first, allDay: $0)
                    }
                }
            }
        }
        if c.shared {
            EKGroup {
                EKValueRow(label: "Notify Me About Changes from Others") {
                    Toggle("Notify Me About Changes from Others", isOn: Binding(get: { c.notifyChanges }, set: { model.setNotifyChanges(c, $0) }))
                        .toggleStyle(.switch).controlSize(.small).labelsHidden().tint(EK.accent)
                }
            }
        }
        if owner {
            // to the trash with Undo, no question first (D-042)
            EKGroup { macAction("trash", "Delete Calendar…", destructive: true) { model.deleteCalendar(c) } }
        }
    }

    /// A blue row that does something, or a red one that takes something away.
    private func macAction(_ icon: String, _ title: LocalizedStringKey, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            EKRow {
                HStack(spacing: 9) {
                    Image(systemName: icon).frame(width: 15).accessibilityHidden(true)
                    Text(title)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(destructive ? Color.adaptive(light: "#b3261e", dark: "#ff7b72") : EK.accent)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func macSharing(_ c: CalendarT) -> some View {
        VStack(spacing: 5) {
            EKGroup(heading: "Members") {
                if members == nil { ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: EK.row) }
                ForEach(members ?? []) { m in macMemberRow(m) }
                if owner {
                    if adding {
                        EKRow {
                            Image(systemName: "magnifyingglass").foregroundStyle(EK.muted).accessibilityHidden(true)
                            TextField(text: $query, prompt: Text("Find People").foregroundStyle(EK.muted)) { Text("Find People") }
                                .textFieldStyle(.plain).labelsHidden().autocorrectionDisabled()
                                .focused($searching)
                                .onAppear { searching = true }
                        }
                        EKValueRow(label: "Role for New Members") {
                            macRolePopUp(role, label: "Role for New Members") { role = $0 }
                        }
                        ForEach(found ?? []) { p in
                            EKRow {
                                Text(verbatim: p.displayName).lineLimit(1)
                                Spacer(minLength: 8)
                                Button("Invite") { run { try await model.addCalendarMember(p, role: role, to: c.id); query = ""; adding = false; await load() } }
                                    .buttonStyle(EKButtonStyle(height: 22))
                            }
                        }
                        if found?.isEmpty == true { EKRow { Text("No one found").foregroundStyle(EK.muted) } }
                    } else {
                        macAction("plus", "Add Person") { adding = true }
                    }
                } else if c.role != .owner {
                    macAction("rectangle.portrait.and.arrow.right", "Leave Calendar", destructive: true) { askLeave = true }
                }
            }
            if owner { MacFootnote(text: Text("Can edit changes events. Can view sees details. Busy sees times without titles.")) }
        }
        if owner, let feed, feed.available { macIcs(feed) }
    }

    private func macMemberRow(_ m: CalMember) -> some View {
        EKRow {
            Group { if m.userId == model.userId { Text("\(m.displayName) (you)") } else { Text(verbatim: m.displayName) } }.lineLimit(1)
            Spacer(minLength: 8)
            if m.role == "owner" {
                Text("Owner").foregroundStyle(EK.muted)
            } else if owner {
                macRolePopUp(CalRole.of(m.role), label: "Role: \(m.displayName)") { setRole(m, $0) }
                Button { run { try await model.removeCalendarMember(m.userId, from: calendarId); await load() } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(EK.muted)
                        .frame(width: 22, height: 22).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Remove \(m.displayName)"))
            } else {
                Text(macRoleTitle(CalRole.of(m.role))).foregroundStyle(EK.muted)
            }
        }
    }

    private func macRoleTitle(_ r: CalRole) -> LocalizedStringResource { r == .write ? "Can Edit" : roleTitle(r) }

    private func macRolePopUp(_ value: CalRole, label: LocalizedStringKey, set: @escaping (CalRole) -> Void) -> some View {
        EKPopUp(value: String(localized: macRoleTitle(value)), label: label) {
            Picker(label, selection: Binding(get: { value }, set: { set($0) })) {
                ForEach([CalRole.write, .read, .busy], id: \.self) { Text(macRoleTitle($0)).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        }
    }

    @ViewBuilder private func macIcs(_ feed: IcsFeed) -> some View {
        EKGroup {
            if let fresh, let url = fresh.url {
                EKRow { Text(verbatim: url).font(.system(size: 11, design: .monospaced)).textSelection(.enabled) }
                EKRow { Text("You can see the address only now, the server does not keep it. Copy it.").font(.system(size: 11)).foregroundStyle(EK.muted) }
                macAction(copied ? "checkmark" : "doc.on.doc", copied ? "Copied" : "Copy Link") { copy(url) }
                if let w = fresh.webcalUrl.flatMap(URL.init(string:)) {
                    Link(destination: w) { EKRow { EKActionLabel(icon: "calendar.badge.plus", title: "Subscribe in a Calendar App") } }
                        .buttonStyle(.plain)
                }
            }
            EKRow {
                VStack(alignment: .leading, spacing: 0) {
                    Text("ICS Link")
                    if !feed.enabled {
                        Text("For subscribing in another app. Anyone who has it can see the calendar.")
                            .font(.system(size: 11)).foregroundStyle(EK.muted)
                    }
                }
                Spacer(minLength: 8)
                if !feed.enabled {
                    Button { issue("full") } label: { Label("Create Link", systemImage: "link") }.buttonStyle(EKButtonStyle())
                }
            }
            if feed.enabled {
                EKValueRow(label: "Detail") {
                    EKPopUp(value: feed.detail == "busy" ? String(localized: "Busy times only") : String(localized: "Full events"), label: "Detail") {
                        Picker("Detail", selection: Binding(get: { feed.detail ?? "full" }, set: { setDetail($0) })) {
                            Text("Full events").tag("full")
                            Text("Busy times only").tag("busy")
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
                EKValueRow(label: "Last Fetched") {
                    Text(feed.fetchedAt.flatMap(parseInstant).map { $0.formatted(date: .abbreviated, time: .shortened) } ?? String(localized: "never yet"))
                        .foregroundStyle(EK.muted)
                }
                macAction("arrow.triangle.2.circlepath", "Replace Link…") { askReplace = true }
                macAction("xmark.circle", "Turn Link Off", destructive: true) { stop() }
            }
        }
    }

    @ViewBuilder private func macSource(_ c: CalendarT) -> some View {
        let syncs = c.kind != "holidays" && (owner || (c.kind == "caldav" && c.role == .write))
        EKGroup(heading: "Source") {
            switch c.kind {
            case "holidays":
                EKRow { Text("Made by remio, they update on their own and cannot be edited.").foregroundStyle(EK.muted) }
            case "subscription":
                if let url = sub?.url {
                    EKRow { Text(verbatim: url).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).lineLimit(3) }
                }
                EKRow { Text("The events are read-only. You can copy them to a calendar of your own.").foregroundStyle(EK.muted) }
                if owner, let sub {
                    EKValueRow(label: "Refresh") {
                        EKPopUp(value: Self.refreshLabel(sub.refreshMin), label: "Refresh") {
                            Picker("Refresh", selection: Binding(get: { sub.refreshMin }, set: { setRefresh($0) })) {
                                ForEach(refreshChoices(sub), id: \.self) { Text(Self.refreshLabel($0)).tag($0) }
                            }
                            .pickerStyle(.inline).labelsHidden()
                        }
                    }
                }
                macLastSync(sub?.fetchedAt ?? c.syncedAt, relative: false)
            case "caldav":
                if let dav {
                    EKValueRow(label: "CalDAV Account") { Text(verbatim: dav.host).foregroundStyle(EK.muted) }
                }
                macLastSync(dav?.syncedAt ?? c.syncedAt)
                if let n = dav?.pending {
                    EKValueRow(label: "Waiting to Be Sent") { Text("\(n) changes").foregroundStyle(EK.muted) }
                }
            default:
                EmptyView()
            }
            if let e = c.syncError {
                EKRow { Label(calSourceMessage(e), systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
            if c.kind == "caldav", c.syncError.map(calSourceErrorKey) == "auth", dav?.accountId != nil {
                EKRow {
                    SecureField(text: $newPassword, prompt: Text("New App Password").foregroundStyle(EK.muted)) { Text("New App Password") }
                        .textFieldStyle(.plain).labelsHidden()
                        .onSubmit(savePassword)
                    Button("Save Password") { savePassword() }.buttonStyle(EKButtonStyle(height: 22)).disabled(srcBusy || newPassword.isEmpty)
                }
                if let passwordError { EKRow { Text(passwordError).foregroundStyle(.red) } }
            }
            if syncs {
                macAction("arrow.clockwise", c.kind == "caldav" ? "Sync Now" : "Refresh Now") { refreshNow() }
                    .disabled(srcBusy)
            }
        }
        if syncs, c.kind == "caldav", dav?.accountId != nil {
            VStack(spacing: 5) {
                EKGroup { macAction("xmark", "Disconnect Account…", destructive: true) { askDisconnect = true } }
                MacFootnote(text: Text("Its calendars go to the trash in remio and stay on the server."))
            }
        }
    }

    /// "today at 9:41" for a CalDAV account, the full date for a subscription (A2MacZdrojOdber).
    private func macLastSync(_ at: String?, relative: Bool = true) -> some View {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = relative
        return EKValueRow(label: "Last Synced") {
            Text(verbatim: at.flatMap(parseInstant).map(f.string(from:)) ?? String(localized: "never yet")).foregroundStyle(EK.muted)
        }
    }
    #endif

    // MARK: actions

    private func load() async {
        do throws(APIError) {
            members = try await model.calendarMembers(calendarId)
        } catch { members = []; show(error) }
        if owner { feed = try? await model.icsFeed(calendarId) }
    }

    private func find() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { found = nil; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let hits = await model.searchPeople(q)
        found = hits.filter { p in !(members ?? []).contains { $0.userId == p.id } }
    }

    private func setRole(_ m: CalMember, _ r: CalRole) {
        run {
            try await model.setCalendarRole(m.userId, role: r, in: calendarId)
            if let i = members?.firstIndex(where: { $0.userId == m.userId }) { members?[i].role = r.rawValue }
        }
    }

    private func issue(_ detail: String) {
        run {
            let f = try await model.issueIcs(calendarId, detail: detail)
            fresh = f; feed = f; copied = false
        }
    }

    private func setDetail(_ detail: String) { run { feed = try await model.setIcsDetail(calendarId, detail: detail) } }

    private func stop() {
        run {
            try await model.stopIcs(calendarId)
            feed?.enabled = false; feed?.detail = nil; fresh = nil
        }
    }

    private func copy(_ url: String) {
        #if os(iOS)
        UIPasteboard.general.string = url
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
        #endif
        copied = true
        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        error = nil
        Task {
            do { try await work() } catch let e as APIError { show(e) } catch { self.error = String(localized: "Something went wrong. Try again.") }
        }
    }

    private func show(_ e: APIError) { error = e.calendarMessage }
}

/// A person's initial in a circle; the name stays next to it.
struct Avatar: View {
    let name: String
    let color: Color
    @ScaledMetric private var size: CGFloat = 28

    var body: some View {
        Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
            .font(.footnote.weight(.semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: .circle)
            .accessibilityHidden(true)
    }
}

extension APIError {
    /// What a calendar screen says when the server or the network refuses.
    var calendarMessage: String {
        switch self {
        case .network: String(localized: "No connection. Try again when you are online.")
        case .signedOut: String(localized: "You are signed out.")
        case .server(let status, let code):
            switch (status, code) {
            case (_, "invalid_ics"): String(localized: "The file is not a valid calendar (.ics).")
            case (413, _): String(localized: "The file is larger than the server allows.")
            case (403, _): String(localized: "You cannot do this in this calendar.")
            case (404, _): String(localized: "Not found. It may have been deleted.")
            case (_, "already_member"): String(localized: "Already a member.")
            default: calSourceText(code) ?? String(localized: "The server refused it (\(code)).")
            }
        default: String(localized: "Something went wrong. Try again.")
        }
    }
}
