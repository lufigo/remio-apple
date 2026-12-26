import RemioCore
import SwiftUI

// Booking pages and free time (D-108): meeting types with a public link, requests to approve, invitations to host.
// All REST like the web; the event of a confirmed booking comes with the next sync.

extension AppModel {
    func bookingInfo() async throws(APIError) -> BookingInfo {
        guard let api else { throw .signedOut }
        return try await api.bookingInfo()
    }

    func bookingTypes() async throws(APIError) -> [BookingType] {
        guard let api else { throw .signedOut }
        return try await api.bookingTypes()
    }

    /// A new type (with the device's zone, for free time the user has not set yet) or a change of one of mine.
    func saveBookingType(id: String?, _ body: BookingTypeBody) async throws(APIError) -> BookingType {
        guard let api else { throw .signedOut }
        if let id { return try await api.updateBookingType(id, body) }
        var b = body
        b.timezone = TimeZone.current.identifier
        return try await api.createBookingType(b)
    }

    func deleteBookingType(_ id: String) async throws(APIError) {
        guard let api else { throw .signedOut }
        try await api.deleteBookingType(id)
    }

    func newBookingCode(_ id: String) async throws(APIError) -> BookingType {
        guard let api else { throw .signedOut }
        return try await api.newBookingCode(id)
    }

    func answerHost(_ id: String, accept: Bool, calendarId: String?) async throws(APIError) -> BookingType {
        guard let api else { throw .signedOut }
        return try await api.answerHost(id, accept: accept, calendarId: calendarId)
    }

    func bookings(_ scope: String) async throws(APIError) -> [Booking] {
        guard let api else { throw .signedOut }
        let list = try await api.bookings(scope: scope)
        if scope == "pending" { bookingPending = list.count }
        return list
    }

    /// Approve, decline, suggest another time or cancel; the event changes with the sync after it.
    func decideBooking(_ id: String, _ action: BookingAction) async throws(APIError) {
        guard let api else { throw .signedOut }
        try await api.decideBooking(id, action)
        await sync()
    }

    func refreshBookingPending() async { _ = try? await bookings("pending") }

    func availability() async throws(APIError) -> Availability {
        guard let api else { throw .signedOut }
        return try await api.availability()
    }

    func saveAvailability(_ a: Availability) async throws(APIError) -> Availability {
        guard let api else { throw .signedOut }
        return try await api.setAvailability(enabled: a.enabled, visibility: a.visibility, calendarIds: a.calendarIds, hours: a.hours,
                                              timezone: a.timezone ?? TimeZone.current.identifier)
    }

    func freeBusy(_ ids: [String], from: Date, to: Date, exclude: String?) async throws(APIError) -> FreeBusy {
        guard let api else { throw .signedOut }
        return try await api.freeBusy(userIds: ids, from: from, to: to, excludeEventId: exclude)
    }

    /// A type's public page as a full address: the server gives a relative one when it has no public address set.
    func bookingLink(_ url: String) -> URL? {
        if url.hasPrefix("https://") || url.hasPrefix("http://") { return URL(string: url) }
        guard let base = serverURL?.absoluteString else { return nil }
        return URL(string: (base.hasSuffix("/") ? String(base.dropLast()) : base) + url)
    }

    /// Calendars meetings can go to: my own remio calendars and the ones I edit (not subscriptions, holidays or CalDAV).
    var bookingCalendars: [CalendarT] { cal.calendars.filter { $0.kind == "local" && ($0.role == .owner || $0.role == .write) } }
}

/// What a booking screen says when the server refuses.
func bookingError(_ e: APIError) -> String {
    switch e.code {
    case "not_pending": String(localized: "This request has already been decided.")
    case "not_active": String(localized: "This meeting is no longer active.")
    case "too_many": String(localized: "You cannot have more meeting types.")
    case "bad_calendar": String(localized: "Choose one of your own calendars.")
    default: e.calendarMessage
    }
}

/// The page under the calendars: bookings, or free time straight away.
enum BookingsStart: String, Identifiable { case home, freeTime; var id: String { rawValue } }

/// The scheduling rows of the iPhone's calendars list: bookings (with the requests waiting) and free time.
struct SchedulingSection: View {
    @Environment(AppModel.self) private var model
    @State private var open: BookingsStart?

    var body: some View {
        Section("Scheduling") {
            // The sheet and the task hang on one row: on a Section inside a List they are copied to every row,
            // and the sheet then opens only on the second tap.
            row("Bookings", "calendar.badge.clock", .home)
                .badge(model.bookingPending)
                .denseRow()
                .task { await model.refreshBookingPending() }
                .sheet(item: $open, onDismiss: { Task { await model.refreshBookingPending() } }) { s in
                    BookingsSheet(start: s)
                }
            row("Free Time", "clock", .freeTime).denseRow()
        }
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, _ s: BookingsStart) -> some View {
        Button { open = s } label: {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The pages of the calendar module on the iPad and the Mac, at the top of the sidebar (A2MacRezervace).
enum CalPage: String { case calendar, bookings, freeTime }

struct CalPageRows: View {
    @Environment(AppModel.self) private var model
    @Binding var page: CalPage

    var body: some View {
        Section {
            row("Calendar", "calendar", .calendar).denseRow()
            row("Bookings", platformMac ? "clock" : "calendar.badge.clock", .bookings, count: model.bookingPending)
                .badge(platformMac ? 0 : model.bookingPending) // the Mac draws its own red pill
                .denseRow()
                .task { await model.refreshBookingPending() }
            row("Free Time", platformMac ? "person.2" : "clock", .freeTime).denseRow()
        }
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, _ p: CalPage, count: Int = 0) -> some View {
        Button { page = p } label: {
            #if os(macOS)
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(EK.accent).frame(width: 16).accessibilityHidden(true)
                Text(title).fontWeight(page == p ? .semibold : .regular)
                Spacer(minLength: 0)
                if count > 0 {
                    Text(verbatim: "\(count)").font(.system(size: 11)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Color(hex: "#c2261e"), in: .capsule)
                }
            }
            .frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading)
            .contentShape(.rect)
            // the sidebar draws no row background on the Mac: the chosen page is filled here
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(page == p ? Color.primary.opacity(0.09) : .clear, in: .rect(cornerRadius: 7))
            .padding(.horizontal, -6)
            #else
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading).contentShape(.rect)
            #endif
        }
        .buttonStyle(.plain)
        #if os(iOS)
        // the Mac's fill is drawn above; a row background on top of it showed twice as strong
        .listRowBackground(RoundedRectangle(cornerRadius: 7).fill(page == p ? Color.primary.opacity(0.09) : .clear).padding(.horizontal, 4))
        #endif
        .accessibilityAddTraits(page == p ? .isSelected : [])
    }
}

/// Bookings in a sheet of its own (iPhone, iPad and the Mac sidebar).
struct BookingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let start: BookingsStart

    var body: some View {
        NavigationStack {
            Group {
                switch start {
                case .home: BookingsView { id in dismiss(); model.eventToOpen = EventTarget(id: id, rid: nil) }
                case .freeTime: FreeTimeView()
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Bookings (IphoneRezTypy, MacRezNastaveni): requests waiting, invitations to host, meeting types with their links,
/// the meetings ahead and free time.
struct BookingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Shows a booked meeting's event in the calendar.
    var openEvent: (String) -> Void = { _ in }
    @State private var info: BookingInfo?
    @State private var types: [BookingType] = []
    @State private var pending: [Booking] = []
    @State private var upcoming: [Booking] = []
    @State private var past: [Booking]?
    @State private var loaded = false
    @State private var error: String?
    @State private var editing: TypeEdit?
    @State private var hosting: BookingType?
    @State private var cancelling: Booking?
    @State private var proposing: Booking?
    @State private var declining: Booking?

    private var myId: String? { model.userId }
    /// Mine, and the ones I host after agreeing.
    private var shownTypes: [BookingType] { types.filter { $0.mine || $0.hosts.contains { $0.userId == myId && $0.status == "accepted" } } }
    private var invites: [BookingType] { types.filter { !$0.mine && $0.hosts.contains { $0.userId == myId && $0.status == "pending" } } }

    private var wide: Bool { sizeClass != .compact }

    var body: some View {
        layout
        .background(pageGround)
        .navigationTitle("Bookings")
        .titleMode(wide ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = TypeEdit(type: nil) } label: { Label("New Meeting Type", systemImage: "plus") }
                    .labelStyle(.titleAndIcon)
                    .prominentOnMac()
                    .disabled(info?.available == false || types.filter(\.mine).count >= (info?.typesMax ?? 50))
            }
        }
        .navigationDestination(for: Booking.self) { b in
            BookingRequestView(booking: b, type: types.first { $0.id == b.typeId }, openEvent: openEvent) { Task { await load() } }
        }
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog(Text("Which calendar should the meetings go to?"), isPresented: Binding(get: { hosting != nil }, set: { if !$0 { hosting = nil } }),
                            titleVisibility: .visible, presenting: hosting) { t in
            ForEach(model.bookingCalendars) { c in Button(c.name) { answer(t, accept: true, calendar: c.id) } }
        }
        .confirmationDialog(Text("Cancel the meeting with \(cancelling?.guestName ?? "")?"), isPresented: Binding(get: { cancelling != nil }, set: { if !$0 { cancelling = nil } }),
                            titleVisibility: .visible, presenting: cancelling) { b in
            Button("Cancel Meeting", role: .destructive) { decide(b, .cancel) }
            Button("Keep", role: .cancel) {}
        } message: { _ in
            Text("The guest gets an email and the event is removed from your calendar.")
        }
        .confirmationDialog(Text("Ask \(proposing?.guestName ?? "") to pick another time?"), isPresented: Binding(get: { proposing != nil }, set: { if !$0 { proposing = nil } }),
                            titleVisibility: .visible, presenting: proposing) { b in
            Button("Send") { decide(b, .propose) }
            Button("Back", role: .cancel) {}
        } message: { _ in
            Text("The guest gets an email with a link to pick another time. The request stays held until then.")
        }
        .confirmationDialog(Text("Decline the request from \(declining?.guestName ?? "")?"), isPresented: Binding(get: { declining != nil }, set: { if !$0 { declining = nil } }),
                            titleVisibility: .visible, presenting: declining) { b in
            Button("Decline", role: .destructive) { decide(b, .decline) }
            Button("Back", role: .cancel) {}
        } message: { _ in
            Text("The guest gets an email and the time is free again.")
        }
    }

    #if os(macOS)
    private var pageGround: Color { EK.ground }

    /// The page with the meeting type panel beside it (A2MacRezervaceTyp). A plain column of a fixed width, not
    /// `.inspector`, which pushed the panel out of the window.
    private var layout: some View {
        HStack(spacing: 0) {
            macPage.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
            if let e = editing {
                Rectangle().fill(EK.line).frame(width: 0.5)
                BookingTypeEditView(type: e.type, hostsMax: info?.hostsMax ?? 10) { editing = nil; Task { await load() } }
                    .id(e.id)
                    .frame(width: 340)
            }
        }
    }
    #else
    private var pageGround: Color { .groupedBackground }

    private var layout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let error { Text(error).foregroundStyle(.red) }
                if info?.available == false {
                    Text("Booking pages are turned off on this server.").foregroundStyle(.secondary)
                }
                ForEach(pending) { requestCard($0) }
                if !invites.isEmpty {
                    heading("Invitations to Host")
                    ForEach(invites) { t in hostInvite(t).pageCard() }
                }
                if info?.available != false {
                    heading("Meeting Types")
                    if loaded && shownTypes.isEmpty {
                        Text("Create a meeting type and send its link. Guests pick a time when you are free.").foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                        ForEach(shownTypes) { t in typeCard(t) }
                    }
                }
                if !upcoming.isEmpty {
                    heading("Upcoming")
                    bookingList(upcoming)
                }
                if let past {
                    heading("Past")
                    if past.isEmpty { Text("No meetings in the last 90 days.").foregroundStyle(.secondary) }
                    else { bookingList(past) }
                } else if loaded {
                    Button("Show Past Meetings") { Task { await loadPast() } }.buttonStyle(.borderless).padding(.top, 8)
                }
                if !wide {
                    NavigationLink { FreeTimeView() } label: {
                        Label("Free Time", systemImage: "clock").frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading)
                    }
                    .pageCard()
                    .padding(.top, 8)
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        // a meeting type beside the page where there is room (A2MacRezervaceTyp), else in a sheet
        .inspector(isPresented: Binding(get: { wide && editing != nil }, set: { if !$0 { editing = nil } })) {
            if let e = editing {
                BookingTypeEditView(type: e.type, hostsMax: info?.hostsMax ?? 10) { editing = nil; Task { await load() } }
                    .id(e.id)
                    .inspectorColumnWidth(min: 320, ideal: 360, max: 440)
            }
        }
        .sheet(item: Binding(get: { wide ? nil : editing }, set: { editing = $0 }), onDismiss: { Task { await load() } }) { e in
            BookingTypeEditView(type: e.type, hostsMax: info?.hostsMax ?? 10)
        }
    }
    #endif

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 8).accessibilityAddTraits(.isHeader)
    }

    /// A request waiting, answered right here (A2MacRezervace).
    private func requestCard(_ b: Booking) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: b) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Avatar(name: b.guestName, color: .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(b.guestName) is waiting for your answer").font(.headline)
                        Text(verbatim: "\(b.typeTitle) · \(bookingWhen(b)) · \(b.guestEmail)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let answer = b.answers.first(where: { !$0.answer.isEmpty }) {
                Text(verbatim: "“\(answer.answer)”").lineLimit(3)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { requestButtons(b) }
                VStack(spacing: 8) { requestButtons(b) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orange.opacity(0.5), lineWidth: 1) }
    }

    @ViewBuilder private func requestButtons(_ b: Booking) -> some View {
        Button("Approve") { decide(b, .approve) }.buttonStyle(.borderedProminent)
        Button("Suggest Another Time") { proposing = b }.buttonStyle(.bordered)
        Button("Decline", role: .destructive) { declining = b }.buttonStyle(.bordered)
    }

    private func bookingList(_ list: [Booking]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, b in
                if i > 0 { Divider() }
                NavigationLink(value: b) { BookingRow(booking: b, waiting: false).padding(.vertical, 4).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if b.status == "confirmed", b.endAt > Date() { Button("Cancel Meeting", role: .destructive) { cancelling = b } }
                    }
            }
        }
        .pageCard()
    }

    // MARK: rows

    @ViewBuilder private func typeCard(_ t: BookingType) -> some View {
        let link = model.bookingLink(t.url)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: t.title).font(.headline).lineLimit(2)
                Spacer(minLength: 8)
                Text(t.enabled ? "On" : "Off").font(.caption.weight(.medium))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background((t.enabled ? Color.green : Color.secondary).opacity(0.15), in: .capsule)
                    .foregroundStyle(t.enabled ? Color.green : .secondary)
            }
            Text(typeMeta(t)).font(.subheadline).foregroundStyle(.secondary)
            HostAvatars(type: t)
            if !t.mine { Text("You host for \(t.ownerName)").font(.footnote).foregroundStyle(.secondary) }
            let waiting = t.hosts.filter { $0.status == "pending" }.count
            if t.mine && waiting > 0 { Text("Hosts not agreed yet: \(waiting)").font(.footnote).foregroundStyle(.orange) }
            if t.enabled && !t.usable { Text("Guests cannot book yet: check the calendar, hours and hosts.").font(.footnote).foregroundStyle(.orange) }
            if let link {
                Text(verbatim: link.absoluteString.replacingOccurrences(of: "https://", with: ""))
                    .font(.footnote.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            HStack(spacing: 8) {
                if let link, t.enabled { CopyLinkButton(url: link) }
                if t.mine { Button("Edit", systemImage: "pencil") { editing = TypeEdit(type: t) } }
                else { Button("Stop Hosting", role: .destructive) { answer(t, accept: false, calendar: nil) } }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .pageCard()
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: editing?.type?.id == t.id ? 2 : 0) }
        .contextMenu {
            if let link, t.enabled { ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") } }
            if t.mine { Button("Edit…", systemImage: "pencil") { editing = TypeEdit(type: t) } }
        }
    }

    private func hostInvite(_ t: BookingType) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(t.ownerName) asks you to host “\(t.title)”").fixedSize(horizontal: false, vertical: true)
            Text(typeMeta(t)).font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Agree") { hosting = t }.buttonStyle(.borderedProminent)
                Button("Decline", role: .destructive) { answer(t, accept: false, calendar: nil) }.buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    private func typeMeta(_ t: BookingType) -> String {
        var parts = [CalFormat.duration(t.durationMin)]
        switch t.hostsMode {
        case "collective": parts.append(String(localized: "Everyone"))
        case "round_robin": parts.append(String(localized: "Round robin"))
        default: break
        }
        if t.approval { parts.append(String(localized: "you approve")) }
        return parts.joined(separator: " · ")
    }

    // MARK: loading and actions

    private func load() async {
        do {
            async let i = model.bookingInfo()
            async let ts = model.bookingTypes()
            async let p = model.bookings("pending")
            async let u = model.bookings("upcoming")
            info = try await i
            types = try await ts
            pending = try await p
            upcoming = try await u.filter { $0.status != "pending" }
            if past != nil { await loadPast() }
            error = nil
        } catch {
            self.error = (error as? APIError).map(bookingError) ?? String(localized: "Something went wrong. Try again.")
        }
        loaded = true
    }

    private func loadPast() async {
        do throws(APIError) { past = try await model.bookings("past") } catch { self.error = bookingError(error) }
    }

    private func answer(_ t: BookingType, accept: Bool, calendar: String?) {
        Task {
            do throws(APIError) { _ = try await model.answerHost(t.id, accept: accept, calendarId: calendar); await load() }
            catch { self.error = bookingError(error) }
        }
    }

    private func decide(_ b: Booking, _ a: BookingAction) {
        Task {
            do throws(APIError) { try await model.decideBooking(b.id, a); await load() }
            catch { self.error = bookingError(error) }
        }
    }
}

#if os(macOS)
// MARK: - the Mac's page (A2MacRezervace)

/// "po 28. 12.", with the year when it is not this one.
private func macBookingDay(_ d: Date) -> String {
    Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year)
        ? d.formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits))
        : d.formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits).year())
}

/// Where a type's meetings are, in a word or the address; nil while it is to be agreed.
private func macPlace(_ t: BookingType) -> String? {
    switch t.locationKind {
    case "video": String(localized: "video call")
    case "phone": String(localized: "phone")
    case "place": t.location?.trimmingCharacters(in: .whitespaces).nilIfEmpty ?? String(localized: "in person")
    default: nil
    }
}

private struct MacInitial: View {
    let name: String
    let color: Color

    var body: some View {
        Text(verbatim: String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 22, height: 22).background(color, in: .circle).accessibilityHidden(true)
    }
}

extension BookingsView {
    fileprivate var macPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Send a meeting type link and the guest picks a time when you are free.")
                    .foregroundStyle(EK.muted).padding(.bottom, 14)
                if let error { Text(error).foregroundStyle(.red).padding(.bottom, 10) }
                if info?.available == false {
                    Text("Booking pages are turned off on this server.").foregroundStyle(EK.muted).padding(.bottom, 10)
                }
                ForEach(pending) { macRequest($0).padding(.bottom, 18) }
                if !invites.isEmpty {
                    macHeading("Invitations to Host")
                    ForEach(invites) { t in hostInvite(t).pageCard().padding(.bottom, 12) }
                }
                if info?.available != false {
                    macHeading("Meeting Types")
                    if loaded && shownTypes.isEmpty {
                        Text("Create a meeting type and send its link. Guests pick a time when you are free.").foregroundStyle(EK.muted)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                        ForEach(shownTypes) { t in macCard(t) }
                    }
                    .padding(.bottom, 18)
                }
                if !upcoming.isEmpty {
                    macHeading("Upcoming")
                    macList(upcoming).padding(.bottom, 12)
                }
                if let past {
                    macHeading("Past")
                    if past.isEmpty { Text("No meetings in the last 90 days.").foregroundStyle(EK.muted) }
                    else { macList(past) }
                } else if loaded {
                    Button("Show Past") { Task { await loadPast() } }
                        .buttonStyle(.plain).foregroundStyle(EK.accent).frame(minHeight: EK.row)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
    }

    private func macHeading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(EK.muted)
            .padding(.horizontal, EK.pad).padding(.bottom, 5).accessibilityAddTraits(.isHeader)
    }

    private func macRequest(_ b: Booking) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            NavigationLink(value: b) {
                HStack(spacing: 10) {
                    MacInitial(name: b.guestName, color: Color(hex: "#a85d00"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(b.guestName) is waiting for your answer").font(.system(size: 14, weight: .bold))
                        Text(verbatim: "\(b.typeTitle) · \(macBookingDay(b.startAt)) · \(CalFormat.time(b.startAt))–\(CalFormat.time(b.endAt)) · \(b.guestEmail)")
                            .foregroundStyle(EK.muted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let answer = b.answers.first(where: { !$0.answer.isEmpty }) {
                Text(verbatim: "“\(answer.answer)”").lineLimit(3)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { macRequestButtons(b) }
                VStack(alignment: .leading, spacing: 8) { macRequestButtons(b) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#e08a00").opacity(0.09), in: .rect(cornerRadius: 14))
        .background(EK.cell, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: "#c98a2e"), lineWidth: 1) }
    }

    @ViewBuilder private func macRequestButtons(_ b: Booking) -> some View {
        Button("Approve") { decide(b, .approve) }.buttonStyle(EKButtonStyle(primary: true))
        Button("Suggest Another Time") { proposing = b }.buttonStyle(EKButtonStyle())
        Button { declining = b } label: { Text("Decline").foregroundStyle(Color.adaptive(light: "#b3261e", dark: "#ff7b72")) }
            .buttonStyle(EKButtonStyle())
    }

    private func macCard(_ t: BookingType) -> some View {
        let link = model.bookingLink(t.url)
        let tint = t.calendarId.flatMap { model.cal.calMap[$0]?.tint } ?? EK.accent
        let hosts = t.hosts.filter { $0.status == "accepted" }
        let waiting = t.hosts.filter { $0.status == "pending" }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4, height: 18).accessibilityHidden(true)
                Text(verbatim: t.title).font(.system(size: 14, weight: .bold)).lineLimit(2)
                    .foregroundStyle(t.enabled ? EK.ink : EK.muted)
                Spacer(minLength: 0)
                Text(t.enabled ? "On" : "Off").font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(t.enabled ? Color(hex: "#dff3e4") : EK.fill, in: .capsule)
                    .foregroundStyle(t.enabled ? Color(hex: "#14602b") : EK.muted)
            }
            Text(verbatim: [Duration.seconds(t.durationMin * 60).formatted(.units(allowed: [.minutes], width: .abbreviated)), macPlace(t)]
                .compactMap { $0 }.joined(separator: " · "))
                .foregroundStyle(EK.muted).lineLimit(1)
            HStack(spacing: 4) {
                MacInitial(name: t.ownerName, color: Color(hex: "#0066cc"))
                ForEach(hosts.prefix(3)) { h in MacInitial(name: h.name, color: Color(hex: "#7d35b0")) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Hosts: \(([t.ownerName] + hosts.map(\.name)).joined(separator: ", "))"))
            Group {
                if !t.mine { Text("You host for \(t.ownerName)").foregroundStyle(EK.muted) }
                if t.mine && waiting > 0 { Text("Hosts not agreed yet: \(waiting)").foregroundStyle(.orange) }
                if t.enabled && !t.usable { Text("Guests cannot book yet: check the calendar, hours and hosts.").foregroundStyle(.orange) }
            }
            .font(.system(size: 11))
            HStack(spacing: 6) {
                Text(verbatim: link.map { $0.absoluteString.replacingOccurrences(of: "https://", with: "") } ?? "")
                    .font(.system(size: 11.7, design: .monospaced)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let link { CopyLinkButton(url: link, title: "Copy").lineLimit(1).fixedSize() }
                if t.mine { Button("Edit") { editing = TypeEdit(type: t) }.fixedSize() }
                else { Button("Stop Hosting", role: .destructive) { answer(t, accept: false, calendar: nil) }.fixedSize() }
            }
            .buttonStyle(EKButtonStyle())
            .padding(.leading, 10).padding([.vertical, .trailing], 5)
            .background(EK.fill, in: .rect(cornerRadius: 9))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EK.cell, in: .rect(cornerRadius: 14))
        .overlay {
            let selected = editing?.type?.id == t.id
            RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? EK.accent : EK.line, lineWidth: selected ? 2 : 0.5)
        }
        .contextMenu {
            if let link, t.enabled { ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") } }
            if t.mine { Button("Edit…", systemImage: "pencil") { editing = TypeEdit(type: t) } }
        }
    }

    private func macList(_ list: [Booking]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, b in
                if i > 0 { Rectangle().fill(EK.line).frame(height: 0.5) }
                NavigationLink(value: b) {
                    HStack(spacing: 9) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: b.guestName).lineLimit(1)
                            Text(verbatim: [b.typeTitle, types.first { $0.id == b.typeId }.flatMap(macPlace)].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 11)).foregroundStyle(EK.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if b.status != "confirmed" { StatusTag(status: b.status) }
                        Text(verbatim: "\(macBookingDay(b.startAt)) · \(CalFormat.time(b.startAt))").foregroundStyle(EK.muted).lineLimit(1)
                    }
                    .padding(.horizontal, EK.pad).padding(.vertical, 4)
                    .frame(minHeight: EK.row)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if b.status == "confirmed", b.endAt > Date() { Button("Cancel Meeting", role: .destructive) { cancelling = b } }
                }
            }
        }
        .background(EK.cell, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(EK.line, lineWidth: 0.5) }
    }
}
#endif

extension View {
    /// The toolbar's main action is a filled blue button on the Mac (A2MacRezervace).
    @ViewBuilder func prominentOnMac() -> some View {
        #if os(macOS)
        buttonStyle(.borderedProminent).tint(Color(hex: "#0066cc"))
        #else
        self
        #endif
    }

    /// A card of a page (bookings, free time).
    func pageCard() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondaryGroupedBackground, in: .rect(cornerRadius: 12))
    }
}

/// A type to edit; nil makes a new one.
struct TypeEdit: Identifiable {
    let type: BookingType?
    var id: String { type?.id ?? "new" }
}

/// One booking: the guest, the type and the time.
struct BookingRow: View {
    let booking: Booking
    let waiting: Bool

    var body: some View {
        HStack(spacing: 10) {
            Avatar(name: booking.guestName, color: waiting ? .orange : .accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: booking.guestName).lineLimit(1)
                Text(verbatim: "\(booking.typeTitle) · \(bookingWhen(booking))").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            if booking.status != "confirmed" { StatusTag(status: booking.status) }
        }
        .frame(minHeight: touchTarget)
    }
}

/// "Mon 21 Dec · 10:00–10:30", with the year when it is not this one.
func bookingWhen(_ b: Booking) -> String {
    let s = b.startAt, e = b.endAt
    let day = Calendar.current.isDate(s, equalTo: Date(), toGranularity: .year)
        ? s.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        : s.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    return "\(day) · \(CalFormat.time(s))–\(CalFormat.time(e))"
}

/// The state of a booking as a small tag; never colour alone (D-103).
struct StatusTag: View {
    let status: String

    var body: some View {
        Text(text).font(.caption.weight(.medium))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(tint.opacity(0.15), in: .capsule)
            .foregroundStyle(tint)
    }

    private var text: LocalizedStringKey {
        switch status {
        case "pending": "waiting for you"
        case "proposed": "new time suggested"
        case "declined": "declined"
        case "cancelled": "cancelled"
        default: "confirmed"
        }
    }

    private var tint: Color {
        switch status {
        case "pending": .orange
        case "declined", "cancelled": .secondary
        default: .accentColor
        }
    }
}

/// The hosts of a type as initials, the owner first.
struct HostAvatars: View {
    let type: BookingType

    var body: some View {
        HStack(spacing: -6) {
            Avatar(name: type.ownerName, color: .accentColor)
            ForEach(type.hosts.filter { $0.status == "accepted" }.prefix(3)) { h in Avatar(name: h.name, color: .green) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Hosts: \(([type.ownerName] + type.hosts.filter { $0.status == "accepted" }.map(\.name)).joined(separator: ", "))"))
    }
}

/// Copies a link and says so for a moment.
struct CopyLinkButton: View {
    let url: URL
    var title: LocalizedStringKey = "Copy Link"
    @State private var copied = false

    var body: some View {
        Button {
            #if os(iOS)
            UIPasteboard.general.url = url
            #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            #endif
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
        } label: {
            Label(copied ? "Copied" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
    }
}

/// A request or a booked meeting (IphoneRezZadost): the guest, the time, the answers, and what the host can do.
struct BookingRequestView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let booking: Booking
    let type: BookingType?
    var openEvent: (String) -> Void
    var changed: () -> Void
    @State private var asking: BookingAction?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        page
        .navigationTitle(booking.status == "pending" ? Text("Booking Request") : Text("Booking"))
        .titleMode(.inline)
        .confirmationDialog(question, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible,
                            presenting: asking) { a in
            switch a {
            case .propose: Button("Send") { decide(.propose) }
            case .decline: Button("Decline", role: .destructive) { decide(.decline) }
            default: Button("Cancel Meeting", role: .destructive) { decide(.cancel) }
            }
            Button("Back", role: .cancel) {}
        } message: { a in
            switch a {
            case .propose: Text("The guest gets an email with a link to pick another time. The request stays held until then.")
            case .decline: Text("The guest gets an email and the time is free again.")
            default: Text("The guest gets an email and the event is removed from your calendar.")
            }
        }
    }

    #if os(macOS)
    // MARK: the Mac's page (A2MacZadost)

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    EKGroup { macFacts }
                    if booking.status == "pending" {
                        Text("\(booking.typeTitle) · the time is held until you decide and the guest sees “waiting for confirmation”.")
                            .font(.system(size: 11)).foregroundStyle(EK.muted)
                    }
                }
                if !booking.answers.isEmpty {
                    EKGroup(heading: "Answers") {
                        ForEach(Array(booking.answers.enumerated()), id: \.offset) { _, a in
                            EKRow {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: a.label).font(.system(size: 11)).foregroundStyle(EK.muted)
                                    Text(verbatim: a.answer.isEmpty ? "—" : a.answer).textSelection(.enabled)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 12)
                }
                if let error { Text(error).foregroundStyle(.red).padding(.top, 12) }
                VStack(spacing: 8) { macActions }.padding(.top, 16)
            }
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24).padding(.vertical, 24)
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .background(EK.ground)
    }

    @ViewBuilder private var macFacts: some View {
        EKRow {
            HStack(spacing: 9) {
                MacInitial(name: booking.guestName, color: Color(hex: booking.status == "pending" ? "#a85d00" : "#0066cc"))
                Text(verbatim: booking.guestName).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 8)
                if booking.status == "pending" {
                    Text("waiting for you").font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color(hex: "#e08a00").opacity(0.18), in: .capsule)
                } else {
                    StatusTag(status: booking.status)
                }
            }
        }
        macFact("calendar", Text(verbatim: "\(macBookingDay(booking.startAt)) · \(CalFormat.time(booking.startAt))–\(CalFormat.time(booking.endAt))"))
        if let type { macFact(locationSymbol(type.locationKind), Text(verbatim: locationText(type))) }
        if !booking.guestTz.isEmpty, booking.guestTz != TimeZone.current.identifier, let tz = TimeZone(identifier: booking.guestTz) {
            macFact("globe", Text("For the guest: \(booking.startAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: tz))) (\(booking.guestTz))"))
        }
        EKValueRow(label: "Email") { Text(verbatim: booking.guestEmail).foregroundStyle(EK.muted).textSelection(.enabled) }
    }

    private func macFact(_ symbol: String, _ text: Text) -> some View {
        EKRow {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(EK.muted).frame(width: 16).accessibilityHidden(true)
                text
            }
        }
    }

    @ViewBuilder private var macActions: some View {
        let red = Color.adaptive(light: "#b3261e", dark: "#ff7b72")
        if booking.status == "pending" {
            Group {
                Button { decide(.approve) } label: { Text("Approve").frame(maxWidth: .infinity) }
                    .buttonStyle(EKButtonStyle(primary: true, height: 36))
                Button { asking = .propose } label: { Text("Suggest Another Time").frame(maxWidth: .infinity) }
                    .buttonStyle(EKButtonStyle(height: 36))
                Button(role: .destructive) { asking = .decline } label: { Text("Decline").foregroundStyle(red).frame(maxWidth: .infinity) }
                    .buttonStyle(EKButtonStyle(height: 36))
            }
            .disabled(busy)
        } else if booking.status == "confirmed" {
            if let id = booking.eventId {
                Button { openEvent(id) } label: { Text("Show in Calendar").frame(maxWidth: .infinity) }
                    .buttonStyle(EKButtonStyle(height: 36))
            }
            if booking.endAt > Date() {
                Button(role: .destructive) { asking = .cancel } label: { Text("Cancel Meeting").foregroundStyle(red).frame(maxWidth: .infinity) }
                    .buttonStyle(EKButtonStyle(height: 36))
                    .disabled(busy)
            }
        }
    }
    #else
    private var page: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Avatar(name: booking.guestName, color: booking.status == "pending" ? .orange : .accentColor)
                    Text(verbatim: booking.guestName).font(.title3.weight(.semibold)).lineLimit(2)
                    Spacer(minLength: 8)
                    StatusTag(status: booking.status)
                }
                .frame(minHeight: touchTarget)
                Label(bookingWhen(booking), systemImage: "calendar")
                if let type { Label(locationText(type), systemImage: locationSymbol(type.locationKind)) }
                if !booking.guestTz.isEmpty, booking.guestTz != TimeZone.current.identifier,
                   let tz = TimeZone(identifier: booking.guestTz) {
                    Label("For the guest: \(booking.startAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: tz))) (\(booking.guestTz))",
                          systemImage: "globe")
                }
                LabeledContent("Email") { Text(verbatim: booking.guestEmail).textSelection(.enabled) }
            } footer: {
                if booking.status == "pending" {
                    Text("\(booking.typeTitle) · the time is held until you decide and the guest sees “waiting for confirmation”.")
                }
            }
            if !booking.answers.isEmpty {
                Section("Answers") {
                    ForEach(Array(booking.answers.enumerated()), id: \.offset) { _, a in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: a.label).font(.footnote).foregroundStyle(.secondary)
                            Text(verbatim: a.answer.isEmpty ? "—" : a.answer).textSelection(.enabled)
                        }
                    }
                }
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
            if booking.status == "pending" {
                Section {
                    Button { decide(.approve) } label: { Text("Approve").frame(maxWidth: .infinity, minHeight: 36) }
                        .buttonStyle(.borderedProminent)
                    Button { asking = .propose } label: { Text("Suggest Another Time").frame(maxWidth: .infinity, minHeight: 36) }
                        .buttonStyle(.bordered)
                    Button(role: .destructive) { asking = .decline } label: { Text("Decline").frame(maxWidth: .infinity, minHeight: 36) }
                }
                .disabled(busy)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else if booking.status == "confirmed" {
                Section {
                    if let id = booking.eventId {
                        Button("Show in Calendar", systemImage: "calendar") { openEvent(id) }
                    }
                    if booking.endAt > Date() {
                        Button("Cancel Meeting", systemImage: "xmark.circle", role: .destructive) { asking = .cancel }.disabled(busy)
                    }
                }
            }
        }
        .groupedList()
    }
    #endif

    private var question: Text {
        switch asking {
        case .propose: Text("Ask \(booking.guestName) to pick another time?")
        case .decline: Text("Decline the request from \(booking.guestName)?")
        default: Text("Cancel the meeting with \(booking.guestName)?")
        }
    }

    private func decide(_ a: BookingAction) {
        busy = true
        Task {
            do throws(APIError) {
                try await model.decideBooking(booking.id, a)
                changed()
                dismiss()
            } catch { self.error = bookingError(error) }
            busy = false
        }
    }
}

func locationSymbol(_ kind: String) -> String {
    switch kind {
    case "video": "video"
    case "place": "mappin.and.ellipse"
    case "phone": "phone"
    default: "questionmark.circle"
    }
}

func locationText(_ t: BookingType) -> String {
    let place = t.location?.trimmingCharacters(in: .whitespaces).nilIfEmpty
    switch t.locationKind {
    case "video": return place ?? String(localized: "Video call")
    case "place": return place ?? String(localized: "In person")
    case "phone": return place ?? String(localized: "Phone call")
    default: return String(localized: "To be agreed")
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
