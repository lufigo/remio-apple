import RemioCore
import SwiftUI

/// A new event or a change of one (IphoneKalNova, IpadKalNova): title, place, time, repeat, calendar, alerts, travel
/// time, link and notes. A series asks which occurrences the change is for (D-101, D-103).
struct EventEditView: View {
    enum Mode {
        case new(day: String, minute: Int?, calendarId: String?)
        /// Drawn by dragging, with what the quick popover already has.
        case draft(CalDraft, title: String, calendarId: String?)
        case edit(Occ)
    }

    struct Form: Equatable {
        var title = ""
        var location = ""
        var video = ""
        var allDay = false
        var start = Date()
        var end = Date()
        var preset = EventRepeat.none
        var ruleEnd = RuleEnd.never
        var calendarId = ""
        var alarms: Set<Int> = []
        var travel = 0
        var url = ""
        var notes = ""
        /// Attendees added, and those of the event removed; saved with the event (the Mac's editor).
        var invites: [Invitee] = []
        var uninvited: Set<String> = []
        var removedGuests: Set<String> = []
    }

    struct Invitee: Identifiable, Equatable {
        /// The user's id, or the address of a guest invited by e-mail.
        let id: String
        let name: String
        let email: Bool
    }

    @Environment(AppModel.self) var model
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    /// Set in the Mac's inspector: Cancel and Done stand in a bar of the panel and close it (A2MacUprava).
    var onClose: (() -> Void)?
    @State var form = Form()
    @State var original = Form()
    @State private var loaded = false
    @State var alarmsTouched = false
    /// The alerts of the other kind (timed or all-day), so switching back loses nothing.
    @State private var otherAlarms: Set<Int>?
    @State private var confirmDiscard = false
    @State private var askScope = false
    @FocusState var titleFocused: Bool
    #if os(macOS)
    /// The panel's row "Invite People" turned into its search field.
    @State var inviting = false
    @State var query = ""
    @State var found: [Person] = []
    @State var attendees: EventAttendees?
    @State var mail: Invitations?
    @FocusState var inviteFocused: Bool
    #endif

    var occ: Occ? { if case .edit(let o) = mode { o } else { nil } }
    private var isNew: Bool { occ == nil }
    private var dirty: Bool { form != original }
    var writable: [CalendarT] { model.cal.writable }
    private var originalRule: String? { occ?.master.rrule }

    var body: some View {
        editor
        .interactiveDismissDisabled(dirty)
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { close() }
            Button("Keep Editing", role: .cancel) {}
        }
        .confirmationDialog("This is a repeating event.", isPresented: $askScope, titleVisibility: .visible) {
            // D-103: the narrowest first; a new repeat rule is for the series, not one occurrence
            if form.preset == original.preset && form.ruleEnd == original.ruleEnd {
                Button("Save for This Event Only") { apply(.this) }
            }
            Button("Save for Future Events") { apply(.following) }
            Button("Save for All Events") { apply(.all) }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: form.calendarId) { _, id in
            if isNew, !alarmsTouched, let c = model.cal.calMap[id] { form.alarms = Set(form.allDay ? c.defaultAlarms.allDay : c.defaultAlarms.timed); otherAlarms = nil }
        }
        .onAppear(perform: load)
    }

    @ViewBuilder private var editor: some View {
        #if os(macOS)
        if isNew {
            macWindow
                .task(id: query) { await find() }
                .task { mail = await model.invitations() }
        } else {
            macPanel
                .task(id: query) { await find() }
                .task { mail = await model.invitations() }
                .task { await loadAttendees() }
        }
        #else
        NavigationStack {
            SwiftUI.Form {
                Section {
                    TextField("Title", text: $form.title).focused($titleFocused).font(.title3.weight(.semibold))
                    TextField("Location", text: $form.location)
                    TextField("Video Call", text: $form.video).keyboard(.url).capitalization(.never).autocorrectionDisabled()
                }
                Section {
                    Toggle("All-day", isOn: allDayBinding)
                    DatePicker("Starts", selection: startBinding, displayedComponents: form.allDay ? .date : [.date, .hourAndMinute])
                    DatePicker("Ends", selection: $form.end, in: form.start..., displayedComponents: form.allDay ? .date : [.date, .hourAndMinute])
                    if let tz = occ?.startTz, tz != TimeZone.current.identifier, !form.allDay {
                        Text("Times are shown in your time zone; the event keeps \(tz).").font(.footnote).foregroundStyle(.secondary)
                    }
                    Picker("Repeat", selection: $form.preset) {
                        ForEach(EventRepeat.allCases.filter { $0 != .custom || original.preset == .custom }, id: \.self) { p in
                            if p == .custom, let o = occ, let label = CalFormat.repeatLabel(o.master) { Text(label).tag(p) } else { Text(CalFormat.preset(p)).tag(p) }
                        }
                    }
                    if form.preset != .none {
                        Picker("End Repeat", selection: endKind) {
                            Text("Never").tag(0)
                            Text("On Date").tag(1)
                            Text("After").tag(2)
                        }
                        if case .until(let d) = form.ruleEnd {
                            DatePicker("End Date", selection: Binding(get: { CalDay.date(d) }, set: { form.ruleEnd = .until(localDate($0)) }),
                                       in: form.start..., displayedComponents: .date)
                        }
                        if case .count(let n) = form.ruleEnd {
                            Stepper(value: Binding(get: { n }, set: { form.ruleEnd = .count(max(1, $0)) }), in: 1...999) {
                                Text("\(n) times")
                            }
                        }
                    }
                }
                Section {
                    // an invited guest edits the organizer's event in place: it cannot move to a calendar of theirs
                    if occ.map(model.cal.isMember) ?? true {
                        Picker("Calendar", selection: $form.calendarId) {
                            ForEach(writable) { c in
                                HStack { CalDot(color: c.tint); Text(c.name) }.tag(c.id)
                            }
                        }
                    }
                    NavigationLink {
                        AlertPicker(selected: Binding(get: { form.alarms }, set: { form.alarms = $0; alarmsTouched = true }), allDay: form.allDay)
                    } label: {
                        LabeledContent {
                            Text(alertSummary).lineLimit(1)
                        } label: { Text("Alerts") }
                    }
                    if !form.allDay {
                        Picker("Travel Time", selection: $form.travel) {
                            Text("None").tag(0)
                            ForEach(travelTimes, id: \.self) { t in Text(CalFormat.duration(t)).tag(t) }
                        }
                    }
                }
                Section {
                    TextField("URL", text: $form.url).keyboard(.url).capitalization(.never).autocorrectionDisabled()
                    TextField("Notes", text: $form.notes, axis: .vertical).lineLimit(3...10)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? Text("New Event") : Text("Edit Event"))
            .titleMode(.inline)
            .toolbar {
                if onClose == nil {
                    ToolbarItem(placement: .cancellationAction) { cancelButton }
                    ToolbarItem(placement: .confirmationAction) { saveButton }
                }
            }
        }
        #endif
    }

    /// Who may invite: Owner and Can edit in a calendar of remio's own kind (D-091).
    var canInvite: Bool {
        guard let c = model.cal.calMap[form.calendarId], c.kind == "local", model.cal.canEdit(c.id) else { return false }
        return occ.map { model.cal.isMember($0) && model.cal.canEditOcc($0) } ?? true
    }

    #if os(macOS)
    private func loadAttendees() async {
        guard let o = occ, !o.ev.busy, model.cal.isMember(o) else { return }
        do throws(APIError) { attendees = try await model.attendees(of: o) } catch { attendees = nil }
    }

    private func find() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { found = []; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let taken = Set(form.invites.map(\.id) + (attendees?.attendees.map(\.userId) ?? []).filter { !form.uninvited.contains($0) })
        found = await model.searchPeople(q).filter { $0.id != model.userId && !taken.contains($0.id) }
    }
    #endif

    func cancel() { if dirty { confirmDiscard = true } else { close() } }

    var canSave: Bool { !form.title.trimmingCharacters(in: .whitespaces).isEmpty && !form.calendarId.isEmpty }

    private var cancelButton: some View {
        Button("Cancel") { cancel() }.keyboardShortcut(.cancelAction)
    }

    private var saveButton: some View {
        Button(isNew ? "Add" : "Done") { save() }
            .disabled(!canSave)
    }

    private func close() { if let onClose { onClose() } else { dismiss() } }

    /// The end moves with the start, keeping the length.
    var startBinding: Binding<Date> {
        Binding { form.start } set: { new in
            form.end = form.end.addingTimeInterval(new.timeIntervalSince(form.start))
            form.start = new
        }
    }

    /// Offsets of a timed event mean nothing on an all-day one (and back), so the calendar's defaults of the new kind
    /// replace them; alerts that were removed stay removed. A binding, not onChange: loading an event must not do this.
    var allDayBinding: Binding<Bool> {
        Binding { form.allDay } set: { allDay in
            guard allDay != form.allDay else { return }
            let d = model.cal.calMap[form.calendarId]?.defaultAlarms
            let timed = Set(d?.timed ?? []), days = Set(d?.allDay ?? [])
            let removed = form.alarms.isEmpty && !(allDay ? timed : days).isEmpty
            let next = otherAlarms ?? (removed ? [] : (allDay ? days : timed))
            otherAlarms = form.alarms
            form.alarms = next
            form.allDay = allDay
            if !allDay, form.end <= form.start { form.end = form.start.addingTimeInterval(3600) }
        }
    }

    var endKind: Binding<Int> {
        Binding {
            switch form.ruleEnd { case .never: 0; case .until: 1; case .count: 2 }
        } set: { k in
            switch k {
            case 1: form.ruleEnd = .until(localDate(form.start.addingTimeInterval(30 * 86_400)))
            case 2: form.ruleEnd = .count(10)
            default: form.ruleEnd = .never
            }
        }
    }

    private var alertSummary: String {
        let list = form.alarms.sorted(by: >)
        if list.isEmpty { return String(localized: "None") }
        return list.map { CalFormat.alarm($0, allDay: form.allDay) }.joined(separator: ", ")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        var f = Form()
        switch mode {
        case .new(let day, let minute, let calendarId):
            let cal = calendarId.flatMap { model.cal.calMap[$0] }.flatMap { model.cal.canEdit($0.id) ? $0 : nil } ?? model.cal.defaultCalendar
            f.calendarId = cal?.id ?? ""
            let base = CalDay.date(day)
            let m = minute ?? nextHalfHour(day)
            f.start = base.addingTimeInterval(TimeInterval(m * 60))
            f.end = f.start.addingTimeInterval(3600)
            f.alarms = Set(cal?.defaultAlarms.timed ?? [])
            original = f
            form = f
            titleFocused = true
        case .draft(let d, let title, let calendarId):
            let cal = model.cal.calendar(preferred: calendarId ?? model.me?.prefs?.defaultCalendarId)
            f.calendarId = cal?.id ?? ""
            f.title = title
            f.location = d.location
            f.video = d.video
            f.allDay = d.allDay
            f.start = instantOf(d.walls.start, nil)
            f.end = d.allDay ? CalDay.date(d.last) : instantOf(d.walls.end, nil)
            f.alarms = Set((d.allDay ? cal?.defaultAlarms.allDay : cal?.defaultAlarms.timed) ?? [])
            original = f
            form = f
            titleFocused = true
        case .edit(let o):
            f.title = o.ev.title
            f.location = o.ev.location ?? ""
            f.video = shownLink(o.ev.conferenceUrl ?? "")
            f.allDay = o.allDay
            if o.allDay {
                f.start = CalDay.date(o.start)
                f.end = CalDay.date(max(o.start, addDays(o.end, -1)))
            } else {
                f.start = o.startAt
                f.end = o.endAt
            }
            f.preset = rulePreset(o.master.rrule)
            f.ruleEnd = ruleEnd(o.master.rrule)
            f.calendarId = o.master.calendarId
            f.alarms = Set(model.cal.alarmsOf(o.master.id).compactMap(\.offsetMin))
            f.travel = o.ev.travelMin ?? 0
            f.url = o.ev.url ?? ""
            f.notes = o.ev.notes
            original = f
            form = f
        }
    }

    /// The Mac shows an https link without its scheme (A2MacUprava) and puts it back on saving.
    private func shownLink(_ s: String) -> String {
        platformMac && s.hasPrefix("https://") ? String(s.dropFirst(8)) : s
    }

    private func typedLink(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return platformMac && !t.isEmpty && !t.contains("://") ? "https://" + t : t
    }

    /// A new event on today starts at the next half hour, on another day at 9:00.
    private func nextHalfHour(_ day: String) -> Int {
        guard day == CalDay.today() else { return 9 * 60 }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return min(23 * 60, ((c.hour ?? 9) * 60 + (c.minute ?? 0) + 29) / 30 * 30)
    }

    // MARK: saving

    private var tz: String? {
        if let o = occ { return o.allDay ? TimeZone.current.identifier : o.startTz }
        return TimeZone.current.identifier
    }

    private func walls() -> (start: String, end: String) {
        if form.allDay {
            let s = localDate(form.start), e = localDate(max(form.start, form.end))
            return (s, addDays(e, 1))
        }
        let end = form.end > form.start ? form.end : form.start.addingTimeInterval(1800)
        return (wallIn(form.start, tz), wallIn(end, tz))
    }

    private func rule(start: String) -> String? {
        let base: String?
        switch form.preset {
        case .none: return nil
        case .custom: base = originalRule
        default: base = presetRule(form.preset, start: start, old: originalRule)
        }
        guard let base else { return nil }
        return withEnd(base, form.ruleEnd, start: start, startTz: form.allDay ? nil : tz)
    }

    private func text(_ s: String) -> JSONValue {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? .null : .string(t)
    }

    func save() {
        guard let o = occ else { return create() }
        if o.recurring && !patch(o).isEmpty { askScope = true } else { apply(.this) }
    }

    private func create() {
        let (s, e) = walls()
        var f = newEventFields(title: form.title.trimmingCharacters(in: .whitespacesAndNewlines), start: s, end: e, allDay: form.allDay)
        f["location"] = text(form.location)
        f["conference_url"] = text(typedLink(form.video))
        f["url"] = text(form.url)
        f["notes"] = .string(form.notes)
        if let r = rule(start: s) { f["rrule"] = .string(r) }
        if form.travel > 0, !form.allDay { f["travel_min"] = .number(Double(form.travel)) }
        let id = model.createEvent(calendarId: form.calendarId, fields: f, alarms: form.alarms.sorted(by: >))
        if canInvite { invite(to: id, in: form.calendarId) }
        close()
    }

    /// Only what changed, so a series override keeps inheriting the rest (D-101).
    private func patch(_ o: Occ) -> Patch {
        var p: Patch = [:]
        let t = form.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != original.title { p["title"] = .string(t) }
        if form.location != original.location { p["location"] = text(form.location) }
        if form.video != original.video { p["conference_url"] = text(typedLink(form.video)) }
        if form.url != original.url { p["url"] = text(form.url) }
        if form.notes != original.notes { p["notes"] = .string(form.notes) }
        if form.travel != original.travel { p["travel_min"] = form.travel > 0 ? .number(Double(form.travel)) : .null }
        if form.allDay != original.allDay || form.start != original.start || form.end != original.end {
            let (s, e) = walls()
            p["start"] = .string(s); p["end"] = .string(e)
            if form.allDay != original.allDay {
                let zone: JSONValue = form.allDay ? .null : .string(TimeZone.current.identifier)
                p["start_tz"] = zone; p["end_tz"] = zone
                p["transparency"] = .string(form.allDay ? "free" : "busy")
            }
        }
        if form.preset != original.preset || form.ruleEnd != original.ruleEnd || p["start"] != nil && form.preset != .none && form.preset != .custom {
            let start = p["start"]?.string ?? o.master.start
            let r = rule(start: start)
            if r != o.master.rrule { p["rrule"] = r.map(JSONValue.string) ?? .null }
        }
        return p
    }

    private func invite(to event: String, in calendar: String) {
        for i in form.invites {
            if i.email {
                let model = model
                Task {
                    if let code = await model.inviteByEmail(i.id, event: event, calendar: calendar) { model.calendarNotice = guestErrorText(code) }
                }
            } else {
                model.invite(i.id, event: event, calendar: calendar)
            }
        }
    }

    private func apply(_ scope: SeriesScope) {
        guard let o = occ else { return }
        let p = patch(o)
        let alarmsChanged = form.alarms != original.alarms
        let moveTo = form.calendarId != original.calendarId ? form.calendarId : nil
        let alarms = form.alarms.sorted(by: >)
        let finish: @MainActor ([Edit], SeriesScope) -> Void = { edits, s in
            let target = followEdit(o, patch: p, edits: edits, scope: s).id
            if alarmsChanged { model.setAlarms(eventId: target, calendarId: o.master.calendarId, offsets: alarms) }
            var event = target, calendar = o.master.calendarId
            if let moveTo, let moved = model.moveEvent(o, to: moveTo, pending: edits) { event = moved; calendar = moveTo }
            for user in form.uninvited { model.uninvite(user, from: o) }
            for g in model.cal.guests(of: o.master.id) where form.removedGuests.contains(g.id) { model.removeGuest(g) }
            invite(to: event, in: calendar)
        }
        if p.isEmpty { finish([], scope) } else { model.editOcc(o, p, scope: scope, then: finish) }
        close()
    }
}

/// Alerts as a list of checkmarks: several at once (D-092).
private struct AlertPicker: View {
    @Binding var selected: Set<Int>
    let allDay: Bool

    var body: some View {
        List {
            Button { selected = [] } label: { row(Text("None"), on: selected.isEmpty) }
            ForEach(allDay ? allDayAlarms : timedAlarms, id: \.self) { a in
                Button {
                    if selected.contains(a) { selected.remove(a) } else { selected.insert(a) }
                } label: { row(Text(CalFormat.alarm(a, allDay: allDay)), on: selected.contains(a)) }
            }
            // an alert set elsewhere (the web, another app) stays listed so it can be removed
            ForEach(selected.filter { !(allDay ? allDayAlarms : timedAlarms).contains($0) }.sorted(by: >), id: \.self) { a in
                Button { selected.remove(a) } label: { row(Text(CalFormat.alarm(a, allDay: allDay)), on: true) }
            }
        }
        .navigationTitle(Text("Alerts"))
        .titleMode(.inline)
    }

    private func row(_ label: Text, on: Bool) -> some View {
        HStack {
            label.foregroundStyle(.primary)
            Spacer()
            if on { Image(systemName: "checkmark").foregroundStyle(calendarColor).fontWeight(.semibold) }
        }
        .contentShape(.rect)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
