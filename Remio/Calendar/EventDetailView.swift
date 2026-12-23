import RemioCore
import SwiftUI

/// An event (IphoneKalDetail, IpadKalDetail): when, where, how to join, alarms, calendar and notes. Edit and Delete only
/// for calendars the user writes to, and never for busy time (D-091).
struct EventDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let ref: OccRef
    var onClose: (() -> Void)?
    /// The Mac's inspector changes the event in place of the detail instead of in a sheet.
    var onEdit: (() -> Void)?
    /// The Mac's inspector names itself "Event"; the column of the day view does not (A2MacPozvanka, A2MacDen).
    var heading = true
    @State private var editing = false
    @State private var asking = false
    /// "Find a Time" (D-108) open. Kept here: a sheet on a Section inside a List does not present reliably.
    @State private var finding = false

    private var occ: Occ? { model.cal.find(id: ref.id, rid: ref.rid) }
    @State private var attendees: EventAttendees?
    @State private var query = ""
    @State private var found: [Person]?

    var body: some View {
        Group {
            if let o = occ { content(o) } else {
                ContentUnavailableView("Event Not Found", systemImage: "calendar.badge.exclamationmark",
                                       description: Text("It was deleted or moved."))
            }
        }
        .navigationTitle(Text("Event"))
        .titleMode(.inline)
        .toolbar {
            if let o = occ, model.cal.canEditOcc(o) {
                ToolbarItem(placement: .trailingBar) {
                    Button("Edit") { if let onEdit { onEdit() } else { editing = true } }.keyboardShortcut("e", modifiers: .command)
                }
            }
        }
        .sheet(isPresented: $editing) {
            if let o = occ { EventEditView(mode: .edit(o)).macSheet(width: 480, height: 640) }
        }
        .sheet(isPresented: $finding) {
            if let o = occ, let attendees { FindTimeView(occ: o, attendees: attendees).macSheet(width: 640, height: 720) }
        }
    }

    private func content(_ o: Occ) -> some View {
        DetailCards(heading: heading, close: onClose) {
            EventHeader(o: o)
        } content: {
            if EventLinkRows.any(o) { Section { EventLinkRows(o: o) } }
            if let inv = o.invite { InviteAnswerSection(occ: o, invite: inv, organizer: attendees?.organizer?.displayName) }
            if !o.ev.busy, attendees?.attendees.isEmpty == false || !model.cal.guests(of: o.master.id).isEmpty || canInvite(o) {
                AttendeesSection(occ: o, attendees: attendees, canInvite: canInvite(o), counted: platformMac && !heading, query: $query, found: found) { finding = true }
            }
            Section {
                let own = !o.ev.busy && !model.cal.canEditOcc(o)
                EventInfoRows(o: o, alerts: !own)
                // alarms are personal: who cannot edit the event still sets their own here
                if own { OwnAlarmsRows(occ: o, alarms: model.cal.alarmsOf(o.master.id)) }
            }
            if !o.ev.notes.isEmpty, !o.ev.busy {
                Section { EventRow(icon: "text.alignleft", title: o.ev.notes).textSelection(.enabled) }
            }
            if !o.ev.busy {
                #if os(macOS)
                // "Create Task" as the panel's other blue rows; linked tasks keep their own plain style
                EventTasksSection(occ: o).menuStyle(.button).buttonStyle(PanelActionStyle()).menuIndicator(.hidden)
                #else
                EventTasksSection(occ: o)
                #endif
            }
            if !o.ev.busy, !model.cal.isMember(o) || !model.cal.canEditOcc(o), o.invite == nil, !model.cal.writable.isEmpty {
                Section {
                    Menu {
                        ForEach(model.cal.writable) { c in
                            Button(c.name) { model.copyOcc(o, to: c.id) }
                        }
                    } label: {
                        ActionLabel(icon: "doc.on.doc", title: "Copy to…").frame(minHeight: touchTarget, alignment: .leading).contentShape(.rect)
                    }
                    .panelMenu()
                } footer: {
                    Text("A copy of this occurrence in a calendar of yours, as an event of its own.")
                }
            }
            if model.cal.canEditOcc(o), model.cal.isMember(o) {
                Section {
                    Button(role: .destructive) {
                        if o.recurring { asking = true } else { delete(o, nil) }
                    } label: { DeleteLabel() }
                    #if os(macOS)
                    .buttonStyle(.plain)
                    #endif
                }
            }
        }
        .task(id: attendeeKey(o)) { await loadAttendees(o) }
        .task(id: query) { await find() }
        .confirmationDialog("This is a repeating event.", isPresented: $asking, titleVisibility: .visible) {
            // D-103: the narrowest first
            Button("Delete This Event Only", role: .destructive) { delete(o, .this) }
            Button("Delete All Future Events", role: .destructive) { delete(o, .following) }
            Button("Delete All Events", role: .destructive) { delete(o, .all) }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Who may invite: Owner and Can edit in a calendar of remio's own kind, for events whose content they see (D-091).
    private func canInvite(_ o: Occ) -> Bool {
        model.cal.isMember(o) && model.cal.canEditOcc(o) && model.cal.calMap[o.master.calendarId]?.kind == "local"
    }

    /// Changes when the attendee rows of the event do, so the names reload.
    private func attendeeKey(_ o: Occ) -> String {
        "\(o.master.id):\(model.cal.attendeesSignature(event: o.master.id))"
    }

    private func loadAttendees(_ o: Occ) async {
        guard !o.ev.busy, model.cal.isMember(o) || o.invite != nil else { attendees = nil; return }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        do throws(APIError) { attendees = try await model.attendees(of: o) } catch { attendees = nil }
    }

    private func find() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { found = nil; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let hits = await model.searchPeople(q)
        found = hits.filter { p in p.id != model.userId && !(attendees?.attendees ?? []).contains { $0.userId == p.id } }
    }

    private func delete(_ o: Occ, _ scope: SeriesScope?) {
        model.deleteOcc(o, scope: scope ?? .this)
        if let onClose { onClose() } else { dismiss() }
    }
}

/// The head and the sections of the detail: the design's cards in the Mac's panel (A2MacPozvanka, A2MacDen), an inset
/// grouped list on touch.
private struct DetailCards<Head: View, Content: View>: View {
    let heading: Bool
    /// The Mac's panel has its own close button; on touch the system dismisses.
    var close: (() -> Void)?
    @ViewBuilder var head: Head
    @ViewBuilder var content: Content

    #if os(macOS)
    @ViewBuilder private var closeButton: some View {
        if let close {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(EK.muted)
                    .frame(width: 22, height: 22).background(Color.primary.opacity(0.08), in: .circle).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(Text("Close"))
            .help(Text("Close"))
        }
    }
    #endif

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            if heading {
                HStack {
                    Text("Event").font(.system(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    closeButton
                }
                .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52)
                .padding(.horizontal, 12)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: heading ? 8 : 12) {
                    head.padding(.bottom, heading ? 4 : 0)
                    ForEach(sections: content) { s in
                        if !s.content.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                if !s.header.isEmpty {
                                    s.header.font(.system(size: 11, weight: .semibold)).foregroundStyle(EK.muted).padding(.horizontal, EK.pad)
                                }
                                EKGroup { ForEach(s.content) { row in EKRow { row } } }
                                if !s.footer.isEmpty {
                                    s.footer.font(.system(size: 11)).foregroundStyle(EK.muted).padding(.horizontal, EK.pad)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.top, heading ? 0 : 14).padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 13))
        .tint(EK.accent)
        .background(EK.ground)
        // the day view's column has no heading row: the button sits over its corner
        .overlay(alignment: .topTrailing) { if !heading { closeButton.padding(6) } }
        #else
        List {
            Section {
                head
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            }
            content
        }
        .listStyle(.insetGrouped)
        #endif
    }
}

/// A row that adds or does something: the design's blue row on the Mac, a Label on touch.
private struct ActionLabel: View {
    let icon: String
    let title: LocalizedStringKey

    var body: some View {
        #if os(macOS)
        EKActionLabel(icon: icon, title: title)
        #else
        Label(title, systemImage: icon)
        #endif
    }
}

private struct DeleteLabel: View {
    var body: some View {
        #if os(macOS)
        HStack(spacing: 9) {
            Image(systemName: "trash").frame(width: 15).accessibilityHidden(true)
            Text("Delete Event")
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.adaptive(light: "#b3261e", dark: "#ff7b72"))
        .contentShape(.rect)
        #else
        Label("Delete Event", systemImage: "trash").frame(maxWidth: .infinity, alignment: .leading)
        #endif
    }
}

#if os(macOS)
private struct PanelActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(EK.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
    }
}
#endif

private extension View {
    /// A menu that is a row of a card on the Mac.
    @ViewBuilder func panelMenu() -> some View {
        #if os(macOS)
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        #else
        self
        #endif
    }
}

/// The initial of a person in a circle, at the design's size in the Mac's panel.
private struct PersonDot: View {
    let name: String
    let color: Color

    var body: some View {
        #if os(macOS)
        Text(verbatim: String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 22, height: 22).background(color, in: .circle).accessibilityHidden(true)
        #else
        Avatar(name: name, color: color)
        #endif
    }
}

/// My own alerts on an event I cannot edit (a read-only member, an invited guest): remove one, add one of the usual
/// offsets, at most five (D-092).
private struct OwnAlarmsRows: View {
    @Environment(AppModel.self) private var model
    let occ: Occ
    let alarms: [EventAlarm]

    var body: some View {
        let offsets = alarms.compactMap(\.offsetMin)
        let choices = (occ.allDay ? allDayAlarms : timedAlarms).filter { !offsets.contains($0) }
        ForEach(alarms) { a in
            HStack {
                let text = a.offsetMin.map { CalFormat.alarm($0, allDay: occ.allDay) } ?? a.at ?? ""
                if platformMac { EventRow(icon: "bell", title: text) } else { Label(text, systemImage: "bell") }
                Spacer()
                Button {
                    model.setAlarms(eventId: occ.master.id, calendarId: occ.master.calendarId, offsets: offsets.filter { $0 != a.offsetMin })
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless).frame(minWidth: touchTarget, minHeight: touchTarget)
                    .accessibilityLabel(Text("Remove Alert"))
            }
        }
        if alarms.count < 5, !choices.isEmpty {
            Menu {
                ForEach(choices, id: \.self) { m in
                    Button(CalFormat.alarm(m, allDay: occ.allDay)) {
                        model.setAlarms(eventId: occ.master.id, calendarId: occ.master.calendarId, offsets: offsets + [m])
                    }
                }
            } label: {
                ActionLabel(icon: "bell.badge", title: "Add Alert").frame(minHeight: touchTarget, alignment: .leading).contentShape(.rect)
            }
            .panelMenu()
        }
    }
}

/// My answer to an invitation and the calendar of mine it shows in (D-091).
private struct InviteAnswerSection: View {
    @Environment(AppModel.self) private var model
    let occ: Occ
    let invite: Invite
    let organizer: String?

    var body: some View {
        Section {
            #if os(macOS)
            answer.controlSize(.small).fixedSize().frame(maxWidth: .infinity, minHeight: touchTarget)
            HStack(spacing: 9) {
                Text("Show In")
                Spacer(minLength: 8)
                let shown = model.cal.calendars.first { $0.id == invite.displayCalendarId }
                EKPopUp(value: shown?.name ?? String(localized: "Default Calendar"), dot: shown?.tint, label: "Show In") {
                    showIn.pickerStyle(.inline).labelsHidden()
                }
            }
            #else
            answer.frame(minHeight: touchTarget)
            showIn
            #endif
        } header: {
            Text("Your Answer")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let organizer { Text("Invited by \(organizer)") }
                if !occ.master.attendeesEdit { Text("The organizer does not let attendees change the event. Your alerts are your own.") }
            }
        }
    }

    private var answer: some View {
        Picker("Your Answer", selection: Binding(get: { invite.response }, set: { model.respond(invite, response: $0) })) {
            Text("Accept").tag(CalResponse.accepted)
            Text("Maybe").tag(CalResponse.tentative)
            Text("Decline").tag(CalResponse.declined)
            if invite.response == .needsAction { Text("No answer").tag(CalResponse.needsAction) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel(Text("Your Answer"))
    }

    private var showIn: some View {
        Picker("Show In", selection: Binding(get: { invite.displayCalendarId ?? "" }, set: { model.showInvite(invite, in: $0.isEmpty ? nil : $0) })) {
            Text("Default Calendar").tag("")
            ForEach(model.cal.calendars.filter { $0.role == .owner }) { c in
                HStack { CalDot(color: c.tint); Text(c.name) }.tag(c.id)
            }
        }
    }
}

/// The organizer and the invited with their answers; Owner and Can edit of a remio calendar invite and remove (D-091).
private struct AttendeesSection: View {
    @Environment(AppModel.self) private var model
    let occ: Occ
    let attendees: EventAttendees?
    let canInvite: Bool
    /// The Mac's day view says how many there are (A2MacDen).
    let counted: Bool
    @Binding var query: String
    let found: [Person]?
    /// Opens "Find a Time" (D-108).
    let onFindTime: () -> Void
    /// Invitations by e-mail (D-107): asked once the section can invite.
    @State private var mail: Invitations?
    @State private var mailError: String?

    private var guests: [Guest] { model.cal.guests(of: occ.master.id) }
    /// The typed text as an address not invited yet, else nil.
    private var asEmail: String? {
        let e = query.trimmingCharacters(in: .whitespaces).lowercased()
        return looksLikeEmail(e) && !guests.contains { $0.email == e } ? e : nil
    }

    var body: some View {
        Section {
            rows
        } header: {
            let count = (attendees?.attendees.count ?? 0) + guests.count
            if counted, count > 0 { Text("Attendees · \(count)") } else { Text("Attendees") }
        } footer: {
            if let mailError { Text(verbatim: mailError).foregroundStyle(.red) }
        }
        .task(id: canInvite) { if canInvite, mail == nil { mail = await model.invitations() } }
    }

    @ViewBuilder private var rows: some View {
        Group {
            if let o = attendees?.organizer {
                HStack(spacing: platformMac ? 9 : 10) {
                    PersonDot(name: o.displayName, color: platformMac ? Color(hex: "#0066cc") : .accentColor)
                    Text(o.displayName).lineLimit(1)
                    Spacer(minLength: 8)
                    Text("Organizer").foregroundStyle(.secondary)
                }
                .frame(minHeight: touchTarget)
            }
            ForEach(attendees?.attendees ?? []) { a in
                HStack(spacing: platformMac ? 9 : 10) {
                    PersonDot(name: a.displayName, color: platformMac ? Color(hex: "#1b7a37") : .green)
                    Group { if a.userId == model.userId { Text("\(a.displayName) (you)") } else { Text(verbatim: a.displayName) } }.lineLimit(1)
                    Spacer(minLength: 8)
                    ResponseLabel(response: CalResponse.of(a.response)).font(platformMac ? .system(size: 11.5) : .footnote)
                    if canInvite {
                        Button { model.uninvite(a.userId, from: occ) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(minWidth: touchTarget, minHeight: touchTarget)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Remove \(a.displayName)"))
                    }
                }
                .frame(minHeight: touchTarget)
            }
            // Find a Time (D-108): for anyone who may move a timed event, the organizer or an attendee allowed to edit
            if attendees?.attendees.isEmpty == false, !occ.allDay, model.cal.canEditOcc(occ) {
                Button(action: onFindTime) {
                    ActionLabel(icon: "calendar.badge.clock", title: "Find a Time").frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading).contentShape(.rect)
                }
                #if os(macOS)
                .buttonStyle(.plain)
                #endif
            }
            if canInvite {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Invite People from remio or by Email", text: $query)
                        #if os(macOS)
                        .textFieldStyle(.plain).labelsHidden()
                        #endif
                        .autocorrectionDisabled()
                        .capitalization(.never)
                }
                .frame(minHeight: touchTarget)
                ForEach(guests) { g in
                HStack(spacing: platformMac ? 9 : 10) {
                    Image(systemName: "envelope.fill").font(.footnote).foregroundStyle(.secondary)
                        .frame(width: platformMac ? 22 : 28, height: platformMac ? 22 : 28).background(Circle().fill(.quaternary)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: g.name ?? g.email).lineLimit(1)
                        Group { if let _ = g.name { Text(verbatim: g.email) } else { Text("Invited by email") } }
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    ResponseLabel(response: g.response).font(platformMac ? .system(size: 11.5) : .footnote)
                    if canInvite {
                        Button { model.removeGuest(g) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(minWidth: touchTarget, minHeight: touchTarget)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Remove \(g.name ?? g.email)"))
                    }
                }
                .frame(minHeight: touchTarget)
                .accessibilityElement(children: .combine)
            }
            ForEach(found ?? []) { p in
                    HStack {
                        PersonDot(name: p.displayName, color: platformMac ? Color(hex: "#1b7a37") : .green)
                        Text(p.displayName)
                        Spacer()
                        Button("Invite") { model.invite(p.id, to: occ); query = "" }.buttonStyle(.borderless)
                    }
                    .frame(minHeight: touchTarget)
                }
                if found?.isEmpty == true, asEmail == nil { Text("No one found").foregroundStyle(.secondary) }
                if let e = asEmail {
                    if mail?.enabled == true {
                        HStack {
                            Image(systemName: "envelope").foregroundStyle(.secondary).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: e).lineLimit(1)
                                Text("They get an email invitation and answer on a remio page. A new time or place reaches them by email.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Invite by Email") {
                                query = ""
                                Task { mailError = await model.inviteByEmail(e, to: occ).map(guestErrorText) }
                            }
                            .buttonStyle(.borderless)
                        }
                        .frame(minHeight: touchTarget)
                    } else if mail != nil {
                        Text("Invitations by email are turned off on this server.").foregroundStyle(.secondary)
                    }
                }
                if attendees?.attendees.isEmpty == false {
                    let attendeesEdit = Binding(get: { occ.master.attendeesEdit }, set: { model.setAttendeesEdit(occ, $0) })
                    #if os(macOS)
                    HStack(spacing: 9) {
                        Text("Attendees Can Edit the Event").accessibilityHidden(true)
                        Spacer(minLength: 8)
                        Toggle("Attendees Can Edit the Event", isOn: attendeesEdit).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    }
                    #else
                    Toggle("Attendees Can Edit the Event", isOn: attendeesEdit)
                    #endif
                }
            }
        }
    }
}

/// The text of a refusal of a guest; other codes show the generic one.
func guestErrorText(_ code: String) -> String {
    switch code {
    case "imip_disabled": String(localized: "Invitations by email are turned off on this server.")
    case "mail_limit": String(localized: "You can send at most 100 invitations by email a day, try again tomorrow.")
    case "too_many_guests": String(localized: "An event can have at most 50 guests invited by email.")
    case "already_invited": String(localized: "This address is already invited.")
    default: String(localized: "The change could not be saved.")
    }
}
